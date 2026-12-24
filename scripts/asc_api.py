#!/usr/bin/env python3
"""App Store Connect helpers for the TestFlight workflow.

The .p8 private key is read from the ASC_API_KEY_P8 environment variable,
never from the command line. If GitHub stored it as one line, the line
breaks are repaired before the key is written to AuthKey_<id>.p8.
This program does not print the key.
"""

from __future__ import annotations

import base64
import json
import os
import plistlib
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import NoReturn

BUNDLE_ID = "com.erdahl.familyhub"
WIDGET_BUNDLE_ID = "com.erdahl.familyhub.widgets"
WIDGET_BUNDLE_NAME = "BrightDoor Widgets"
SHARE_BUNDLE_ID = "com.erdahl.familyhub.ShareExtension"
SHARE_BUNDLE_NAME = "BrightDoor Share Extension"
WATCH_BUNDLE_ID = "com.erdahl.familyhub.watchkitapp"
WATCH_BUNDLE_NAME = "BrightDoor Watch"
APP_GROUP_ID = "group.com.erdahl.familyhub"
APP_STORE_NAME = "Erdahl Family Hub"
SKU = "erdahl-family-hub"
TEAM_ID = "R6WDL985SY"
API_ROOT = "https://api.appstoreconnect.apple.com"
DISTRIBUTION_TYPES = {"DISTRIBUTION", "IOS_DISTRIBUTION"}

KEY_ID_RE = re.compile(r"^[A-Za-z0-9]{10}$")
ISSUER_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)
PEM_RE = re.compile(
    r"-----BEGIN ([A-Za-z0-9 ]+)-----\s*(.*?)\s*-----END \1-----\s*",
    re.S,
)


class ApiError(Exception):
    def __init__(self, status: int, payload: object):
        self.status = status
        self.payload = payload
        super().__init__(error_summary(status, payload))


def repo_root() -> Path:
    return Path(__file__).resolve().parent.parent


def die(message: str) -> NoReturn:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def normalize_pem(raw: str) -> str:
    """Turn a .p8 secret into a PEM block openssl can read.

    GitHub's secret box sometimes stores a multi-line key as one line,
    with spaces or the two characters \\n where the line breaks were.
    """
    text = raw.lstrip("\ufeff").strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in {'"', "'"}:
        text = text[1:-1].strip()
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    if "\\n" in text:
        text = text.replace("\\n", "\n")
    text = text.strip()
    match = PEM_RE.fullmatch(text)
    if not match:
        die(
            "ASC_API_KEY_P8 is not a PEM private key. "
            "Paste the .p8 file, including the BEGIN PRIVATE KEY and END PRIVATE KEY lines."
        )
    kind, body = match.group(1).strip(), re.sub(r"\s+", "", match.group(2))
    if not body or not re.fullmatch(r"[A-Za-z0-9+/=]+", body):
        die("ASC_API_KEY_P8 is not a PEM private key. The key body is not valid base64.")
    wrapped = "\n".join(body[i : i + 64] for i in range(0, len(body), 64))
    return f"-----BEGIN {kind}-----\n{wrapped}\n-----END {kind}-----\n"


def account_env(*, need_pem: bool) -> dict[str, str]:
    key_id = os.environ.get("ASC_KEY_ID", "").strip()
    issuer = os.environ.get("ASC_ISSUER_ID", "").strip()
    team = os.environ.get("ASC_TEAM_ID", "").strip()
    if not KEY_ID_RE.fullmatch(key_id):
        die("ASC_KEY_ID is missing or is not a 10-character App Store Connect key id.")
    if not ISSUER_RE.fullmatch(issuer):
        die("ASC_ISSUER_ID is missing or is not an issuer UUID.")
    if team != TEAM_ID:
        die(f"ASC_TEAM_ID does not match the team in the Xcode project ({TEAM_ID}).")
    pem = os.environ.get("ASC_API_KEY_P8", "")
    if need_pem and not pem.strip():
        die("ASC_API_KEY_P8 is empty.")
    return {"key_id": key_id, "issuer": issuer, "team": team, "pem": pem}


def openssl_accepts(path: Path) -> bool:
    result = subprocess.run(
        ["openssl", "pkey", "-in", str(path), "-noout"],
        capture_output=True,
    )
    return result.returncode == 0


def write_secret_file(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        os.write(fd, text.encode("utf-8"))
    finally:
        os.close(fd)
    os.chmod(path, 0o600)


def write_key() -> None:
    env = account_env(need_pem=True)
    key_dir = Path(os.environ.get("ASC_KEY_DIR", "")).expanduser()
    if not key_dir.is_dir():
        die("ASC_KEY_DIR is not a directory.")
    pem = normalize_pem(env["pem"])
    path = key_dir / f"AuthKey_{env['key_id']}.p8"
    write_secret_file(path, pem)
    if not openssl_accepts(path):
        path.unlink(missing_ok=True)
        die(
            "ASC_API_KEY_P8 is not a usable private key after repairing line breaks. "
            "Generate a new Admin API key and update the secret."
        )

    home_dir = Path.home() / ".appstoreconnect" / "private_keys"
    home_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(home_dir, 0o700)
    home_path = home_dir / path.name
    shutil.copyfile(path, home_path)
    os.chmod(home_path, 0o600)

    # One line, no key material. The workflow stores this in GITHUB_ENV.
    print(f"ASC_KEY_PATH={path}")


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw(der: bytes) -> bytes:
    if not der or der[0] != 0x30:
        die("Could not sign the App Store Connect request.")
    index = 2
    if der[1] & 0x80:
        count = der[1] & 0x7F
        index = 2 + count

    def read_int(pos: int) -> tuple[bytes, int]:
        if der[pos] != 0x02:
            die("Could not sign the App Store Connect request.")
        length = der[pos + 1]
        start = pos + 2
        value = der[start : start + length]
        if value[:1] == b"\x00":
            value = value[1:]
        if len(value) > 32:
            die("Could not sign the App Store Connect request.")
        return value.rjust(32, b"\x00"), start + length

    r, index = read_int(index)
    s, _ = read_int(index)
    return r + s


def raw_to_der(raw: bytes) -> bytes:
    def encode_int(part: bytes) -> bytes:
        part = part.lstrip(b"\x00") or b"\x00"
        if part[0] & 0x80:
            part = b"\x00" + part
        return bytes([0x02, len(part)]) + part

    body = encode_int(raw[:32]) + encode_int(raw[32:])
    return bytes([0x30, len(body)]) + body


def make_jwt(key_path: Path, key_id: str, issuer: str) -> str:
    header = b64url(
        json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}, separators=(",", ":")).encode()
    )
    now = int(time.time())
    payload = b64url(
        json.dumps(
            {
                "iss": issuer,
                "iat": now - 30,
                "exp": now + 15 * 60,
                "aud": "appstoreconnect-v1",
            },
            separators=(",", ":"),
        ).encode()
    )
    signing_input = f"{header}.{payload}".encode()
    result = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", str(key_path)],
        input=signing_input,
        capture_output=True,
    )
    if result.returncode != 0 or not result.stdout:
        die("Could not sign the App Store Connect request with the API key.")
    signature = b64url(der_to_raw(result.stdout))
    return f"{header}.{payload}.{signature}"


def key_path_from_env() -> tuple[Path, dict[str, str]]:
    env = account_env(need_pem=False)
    raw = os.environ.get("ASC_KEY_PATH", "")
    path = Path(raw)
    expected = f"AuthKey_{env['key_id']}.p8"
    if path.name != expected or not path.is_file():
        die("The API key file is missing. The write-key step has to run first.")
    mode = stat.S_IMODE(path.stat().st_mode)
    if mode & 0o077:
        die("The API key file is readable by other users on this machine.")
    return path, env


def error_summary(status: int, payload: object) -> str:
    if isinstance(payload, dict):
        parts = []
        for err in payload.get("errors") or []:
            if not isinstance(err, dict):
                continue
            code = str(err.get("code") or "")
            detail = str(err.get("detail") or err.get("title") or "")
            parts.append(f"{code}: {detail}".strip(": "))
        if parts:
            return f"HTTP {status}: " + " | ".join(parts)
    return f"HTTP {status}"


def request(method: str, url: str, token: str, body: dict | None = None) -> tuple[int, object]:
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Accept", "application/json")
    if body is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as response:
            raw = response.read()
            status = response.status
    except urllib.error.HTTPError as err:
        raw = err.read()
        status = err.code
    except urllib.error.URLError as err:
        die(f"Could not reach App Store Connect ({err.reason}).")
    if not raw:
        return status, {}
    try:
        return status, json.loads(raw.decode())
    except json.JSONDecodeError:
        return status, {}


def explain_auth_failure(status: int, payload: object) -> None:
    summary = error_summary(status, payload)
    if status == 401:
        die(
            "App Store Connect rejected the API key (HTTP 401). "
            "Check ASC_ISSUER_ID, ASC_KEY_ID, and ASC_API_KEY_P8, and confirm the key was not revoked. "
            f"{summary}"
        )
    if status == 403:
        die(
            "App Store Connect refused this request (HTTP 403). "
            "The API key has to be an Admin team key. An App Manager key can upload a build, "
            "but it cannot register the bundle ID or create the distribution certificate this workflow needs. "
            "In App Store Connect, open Users and Access → Integrations → Team Keys, "
            "generate a key with Access set to Admin, and update ASC_KEY_ID and ASC_API_KEY_P8. "
            f"{summary}"
        )
    die(f"App Store Connect request failed. {summary}")


def is_duplicate(payload: object) -> bool:
    if not isinstance(payload, dict):
        return False
    blob = json.dumps(payload).lower()
    return "duplicate" in blob or "already exists" in blob or "already been taken" in blob


def ensure_bundle_id(token: str, identifier: str, name: str) -> None:
    query = urllib.parse.urlencode({"filter[identifier]": identifier, "limit": "5"})
    status, payload = request("GET", f"{API_ROOT}/v1/bundleIds?{query}", token)
    if status != 200:
        explain_auth_failure(status, payload)
    matches = []
    if isinstance(payload, dict):
        matches = [
            item
            for item in payload.get("data") or []
            if isinstance(item, dict)
            and (item.get("attributes") or {}).get("identifier") == identifier
        ]
    if matches:
        print(f"Bundle ID {identifier} is already registered.")
    else:
        body = {
            "data": {
                "type": "bundleIds",
                "attributes": {
                    "identifier": identifier,
                    "name": name,
                    "platform": "IOS",
                    "seedId": TEAM_ID,
                },
            }
        }
        status, payload = request("POST", f"{API_ROOT}/v1/bundleIds", token, body)
        if status == 201:
            print(f"Registered bundle ID {identifier} ({name}).")
            print("Waiting 20 seconds for the new bundle ID to be ready for signing.")
            time.sleep(20)
        elif status == 409 and is_duplicate(payload):
            print(f"Bundle ID {identifier} is already registered.")
        elif status in (401, 403):
            explain_auth_failure(status, payload)
        else:
            taken = ""
            if isinstance(payload, dict) and "not available" in json.dumps(payload).lower():
                taken = (
                    f" {identifier} is registered to another Apple Developer team. "
                    "The Xcode project has to move to a different bundle ID before the app record is created."
                )
            die(f"Could not register bundle ID {identifier}. {error_summary(status, payload)}.{taken}")
def enable_app_groups(token: str, identifier: str) -> None:
    """Turn on the App Groups capability. Assigning the group itself is portal-only."""
    resource = bundle_resource_id(token, identifier)
    body = {
        "data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": "APP_GROUPS"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": resource}}},
        }
    }
    status, payload = request("POST", f"{API_ROOT}/v1/bundleIdCapabilities", token, body)
    if status in (200, 201):
        print(f"Enabled App Groups on {identifier}.")
    elif status == 409:
        print(f"App Groups is already enabled on {identifier}.")
    elif status in (401, 403):
        explain_auth_failure(status, payload)
    else:
        print(f"Could not enable App Groups on {identifier}: {error_summary(status, payload)}.")
    print(
        f"The App Store Connect API cannot assign {APP_GROUP_ID} to {identifier}. If signing fails, "
        "open developer.apple.com > Certificates, Identifiers & Profiles > Identifiers > "
        f"{identifier} > App Groups > Configure, tick {APP_GROUP_ID}, Continue, Save."
    )


def register_bundle_id() -> None:
    path, env = key_path_from_env()
    token = make_jwt(path, env["key_id"], env["issuer"])
    ensure_bundle_id(token, BUNDLE_ID, APP_STORE_NAME)
    ensure_bundle_id(token, WIDGET_BUNDLE_ID, WIDGET_BUNDLE_NAME)
    ensure_bundle_id(token, SHARE_BUNDLE_ID, SHARE_BUNDLE_NAME)
    # Watch app IDs are registered as platform IOS, the same way as the
    # widget — that is how the App Store Connect API stores watchOS app IDs.
    ensure_bundle_id(token, WATCH_BUNDLE_ID, WATCH_BUNDLE_NAME)
    # App Groups stay on the iOS app and the widget only. The watch app
    # talks over WatchConnectivity and has no App Groups entitlement.
    for identifier in (BUNDLE_ID, WIDGET_BUNDLE_ID, SHARE_BUNDLE_ID):
        enable_app_groups(token, identifier)
    print(
        "App Store Connect app record to create under Apps → Add Apps: "
        f"name {APP_STORE_NAME}, bundle ID {BUNDLE_ID}, SKU {SKU}, platform iOS."
    )


def list_certificates(token: str) -> list[dict]:
    url: str | None = f"{API_ROOT}/v1/certificates?limit=200"
    found: list[dict] = []
    for _ in range(10):
        if not url:
            break
        status, payload = request("GET", url, token)
        if status != 200 or not isinstance(payload, dict):
            explain_auth_failure(status, payload)
        for item in payload.get("data") or []:
            if isinstance(item, dict):
                found.append(item)
        nxt = (payload.get("links") or {}).get("next")
        url = nxt if isinstance(nxt, str) and nxt.startswith(API_ROOT) else None
    return found


def revoke_distribution_certs() -> None:
    path, env = key_path_from_env()
    token = make_jwt(path, env["key_id"], env["issuer"])
    certificates = list_certificates(token)
    targets = []
    for item in certificates:
        attributes = item.get("attributes") or {}
        cert_type = attributes.get("certificateType")
        cert_id = item.get("id")
        if cert_type in DISTRIBUTION_TYPES and isinstance(cert_id, str) and re.fullmatch(r"[A-Za-z0-9]+", cert_id):
            targets.append(
                (
                    cert_id,
                    cert_type,
                    str(attributes.get("expirationDate") or "unknown expiry"),
                    str(attributes.get("name") or "Apple Distribution"),
                )
            )
    if not targets:
        print("No Apple Distribution certificates to revoke.")
        return
    print(
        f"Revoking {len(targets)} Apple Distribution certificate(s). "
        "Each previous runner threw its private key away, and Apple only allows a few of these certificates."
    )
    for cert_id, cert_type, expiry, name in targets:
        print(f"Revoking {name} ({cert_type}, expires {expiry}, id {cert_id}).")
        status, payload = request("DELETE", f"{API_ROOT}/v1/certificates/{cert_id}", token)
        if status not in (204, 200):
            explain_auth_failure(status, payload)
    print(f"Revoked {len(targets)} distribution certificate(s).")
    print("Waiting 10 seconds for the certificate list to settle before signing.")
    time.sleep(10)


PROFILE_NAME = "Erdahl Family Hub App Store"
PROFILE_TYPE = "IOS_APP_STORE"
WIDGET_PROFILE_NAME = "Erdahl Family Hub Widgets App Store"
SHARE_PROFILE_NAME = "Erdahl Family Hub Share Extension App Store"
WATCH_PROFILE_NAME = "Erdahl Family Hub Watch App Store"
PROFILES = {
    BUNDLE_ID: PROFILE_NAME,
    WIDGET_BUNDLE_ID: WIDGET_PROFILE_NAME,
    SHARE_BUNDLE_ID: SHARE_PROFILE_NAME,
    WATCH_BUNDLE_ID: WATCH_PROFILE_NAME,
}
WWDR_URLS = (
    "https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer",
    "https://www.apple.com/certificateauthority/AppleWWDRCAG4.cer",
    "https://www.apple.com/certificateauthority/AppleWWDRCAG6.cer",
)


def log(message: str) -> None:
    print(message, file=sys.stderr)


def run_checked(args: list[str], *, label: str, secret: str = "") -> subprocess.CompletedProcess[bytes]:
    result = subprocess.run(args, capture_output=True)
    if result.returncode != 0:
        detail = result.stderr.decode(errors="replace")
        if secret:
            detail = detail.replace(secret, "[redacted]")
        die(f"{label} failed.\n{detail[:800]}")
    return result


def generate_distribution_csr(directory: Path) -> tuple[Path, Path]:
    """Create an RSA key and CSR. Apple ignores the subject and stamps the team name."""
    directory.mkdir(parents=True, exist_ok=True)
    key_path = directory / "distribution.key"
    csr_path = directory / "distribution.csr"
    run_checked(
        [
            "openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes",
            "-keyout", str(key_path),
            "-out", str(csr_path),
            "-subj", "/CN=Apple Distribution/O=Erdahl Family Hub/C=US",
        ],
        label="Creating a certificate signing request",
    )
    os.chmod(key_path, 0o600)
    os.chmod(csr_path, 0o600)
    return key_path, csr_path


def write_export_options(path: Path, profiles: dict[str, str]) -> None:
    with path.open("wb") as handle:
        plistlib.dump(
            {
                "method": "app-store-connect",
                "destination": "export",
                "signingStyle": "manual",
                "signingCertificate": "Apple Distribution",
                "teamID": TEAM_ID,
                "stripSwiftSymbols": True,
                "uploadSymbols": True,
                "manageAppVersionAndBuildNumber": False,
                "provisioningProfiles": dict(profiles),
            },
            handle,
            fmt=plistlib.FMT_XML,
        )
    os.chmod(path, 0o600)


def bundle_resource_id(token: str, identifier: str = BUNDLE_ID) -> str:
    query = urllib.parse.urlencode({"filter[identifier]": identifier, "limit": "5"})
    status, payload = request("GET", f"{API_ROOT}/v1/bundleIds?{query}", token)
    if status != 200:
        explain_auth_failure(status, payload)
    if isinstance(payload, dict):
        for item in payload.get("data") or []:
            if not isinstance(item, dict):
                continue
            if (item.get("attributes") or {}).get("identifier") == identifier and isinstance(item.get("id"), str):
                return item["id"]
    die(f"Bundle ID {identifier} is not registered yet.")


def delete_app_store_profiles(token: str, bundle_id_resource: str) -> None:
    status, payload = request(
        "GET",
        f"{API_ROOT}/v1/bundleIds/{bundle_id_resource}/profiles?limit=200",
        token,
    )
    if status == 404:
        log("No profiles are attached to this bundle ID yet.")
        return
    if status != 200 or not isinstance(payload, dict):
        explain_auth_failure(status, payload)
    removed = 0
    for item in payload.get("data") or []:
        if not isinstance(item, dict):
            continue
        attributes = item.get("attributes") or {}
        profile_id = item.get("id")
        if attributes.get("profileType") != PROFILE_TYPE or not isinstance(profile_id, str):
            continue
        if not re.fullmatch(r"[A-Za-z0-9]+", profile_id):
            continue
        log(f"Removing old App Store profile {attributes.get('name') or profile_id}.")
        delete_status, delete_payload = request("DELETE", f"{API_ROOT}/v1/profiles/{profile_id}", token)
        if delete_status not in (204, 200):
            explain_auth_failure(delete_status, delete_payload)
        removed += 1
    if removed == 0:
        log("No previous App Store profile for this bundle ID.")


def create_distribution_certificate(token: str, csr_pem: str) -> tuple[str, bytes]:
    status, payload = request(
        "POST",
        f"{API_ROOT}/v1/certificates",
        token,
        {
            "data": {
                "type": "certificates",
                "attributes": {
                    "certificateType": "DISTRIBUTION",
                    "csrContent": csr_pem,
                },
            }
        },
    )
    if status != 201 or not isinstance(payload, dict):
        explain_auth_failure(status, payload)
    data = payload.get("data") or {}
    cert_id = data.get("id")
    content = (data.get("attributes") or {}).get("certificateContent")
    if not isinstance(cert_id, str) or not re.fullmatch(r"[A-Za-z0-9]+", cert_id) or not isinstance(content, str):
        die("App Store Connect did not return a distribution certificate.")
    try:
        der = base64.b64decode(content)
    except ValueError:
        die("App Store Connect returned a certificate that could not be decoded.")
    name = (data.get("attributes") or {}).get("name") or "Apple Distribution"
    log(f"Created distribution certificate {name} ({cert_id}).")
    return cert_id, der


def create_app_store_profile(
    token: str, bundle_id_resource: str, cert_id: str, profile_name: str = PROFILE_NAME
) -> tuple[str, bytes]:
    status, payload = request(
        "POST",
        f"{API_ROOT}/v1/profiles",
        token,
        {
            "data": {
                "type": "profiles",
                "attributes": {
                    "name": profile_name,
                    "profileType": PROFILE_TYPE,
                },
                "relationships": {
                    "bundleId": {"data": {"type": "bundleIds", "id": bundle_id_resource}},
                    "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
                },
            }
        },
    )
    if status != 201 or not isinstance(payload, dict):
        explain_auth_failure(status, payload)
    data = payload.get("data") or {}
    content = (data.get("attributes") or {}).get("profileContent")
    uuid = (data.get("attributes") or {}).get("uuid")
    if (
        not isinstance(content, str)
        or not isinstance(uuid, str)
        or not re.fullmatch(r"[0-9A-Fa-f-]{36}", uuid)
    ):
        die("App Store Connect did not return an App Store provisioning profile.")
    try:
        raw = base64.b64decode(content)
    except ValueError:
        die("App Store Connect returned a profile that could not be decoded.")
    log(f"Created App Store profile {profile_name} ({uuid}). This profile has no device list.")
    return uuid, raw


def public_keys_match(key_path: Path, cert_pem: Path) -> bool:
    key_pub = subprocess.run(["openssl", "pkey", "-in", str(key_path), "-pubout"], capture_output=True)
    cert_pub = subprocess.run(["openssl", "x509", "-in", str(cert_pem), "-pubkey", "-noout"], capture_output=True)
    return key_pub.returncode == 0 and cert_pub.returncode == 0 and key_pub.stdout == cert_pub.stdout


def install_keychain(p12_path: Path, password: str, keychain: Path) -> str:
    if shutil.which("security") is None:
        die("The signing keychain step has to run on the macOS build machine.")
    run_checked(
        ["security", "create-keychain", "-p", password, str(keychain)],
        secret=password,
        label="Creating the signing keychain",
    )
    run_checked(
        ["security", "set-keychain-settings", "-lut", "21600", str(keychain)],
        secret=password,
        label="Configuring the signing keychain",
    )
    run_checked(
        ["security", "unlock-keychain", "-p", password, str(keychain)],
        secret=password,
        label="Unlocking the signing keychain",
    )
    run_checked(
        [
            "security", "import", str(p12_path),
            "-k", str(keychain),
            "-P", password,
            "-f", "pkcs12",
            "-A",
            "-T", "/usr/bin/codesign",
            "-T", "/usr/bin/security",
        ],
        secret=password,
        label="Importing the distribution certificate",
    )
    for url in WWDR_URLS:
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                cer = response.read()
        except (urllib.error.URLError, TimeoutError):
            log(f"Could not download {url}. The system keychain may already have it.")
            continue
        cer_path = keychain.parent / Path(url).name
        cer_path.write_bytes(cer)
        imported = subprocess.run(
            ["security", "import", str(cer_path), "-k", str(keychain), "-T", "/usr/bin/codesign"],
            capture_output=True,
        )
        cer_path.unlink(missing_ok=True)
        if imported.returncode != 0:
            log(f"Could not import {Path(url).name}. Continuing.")
    run_checked(
        [
            "security", "set-key-partition-list",
            "-S", "apple-tool:,apple:,codesign:",
            "-s", "-k", password, str(keychain),
        ],
        secret=password,
        label="Allowing codesign to use the distribution key",
    )
    listed = subprocess.run(["security", "list-keychains", "-d", "user"], capture_output=True, text=True)
    others = [line.strip().strip('"') for line in listed.stdout.splitlines() if line.strip()]
    run_checked(
        ["security", "list-keychains", "-d", "user", "-s", str(keychain), *others],
        secret=password,
        label="Adding the signing keychain to the search list",
    )
    run_checked(
        ["security", "default-keychain", "-s", str(keychain)],
        secret=password,
        label="Selecting the signing keychain",
    )
    identities = subprocess.run(
        ["security", "find-identity", "-v", "-p", "codesigning", str(keychain)],
        capture_output=True,
        text=True,
    )
    match = re.search(r'"([^"]*Apple Distribution[^"]*)"', identities.stdout)
    if identities.returncode != 0 or not match:
        die(
            "The distribution certificate is not available for signing.\n"
            + identities.stdout
            + identities.stderr
        )
    return match.group(1)


def install_profile(profile: bytes, uuid: str) -> None:
    destinations = [
        Path.home() / "Library/MobileDevice/Provisioning Profiles",
        Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles",
    ]
    for directory in destinations:
        directory.mkdir(parents=True, exist_ok=True)
        target = directory / f"{uuid}.mobileprovision"
        target.write_bytes(profile)
        os.chmod(target, 0o644)


def assert_profile_has_no_devices(
    profile_path: Path, bundle_id: str = BUNDLE_ID, profile_name: str = PROFILE_NAME
) -> None:
    decoded = subprocess.run(
        ["security", "cms", "-D", "-i", str(profile_path)],
        capture_output=True,
    )
    if decoded.returncode != 0:
        die("Could not read the App Store provisioning profile.")
    payload = plistlib.loads(decoded.stdout)
    if "ProvisionedDevices" in payload:
        die("The provisioning profile lists devices. App Store distribution must not.")
    internal_uuid = str(payload.get("UUID") or "")
    if internal_uuid.lower() != profile_path.stem.lower():
        die("The installed profile does not match the id App Store Connect returned.")
    entitlements = payload.get("Entitlements") or {}
    application_id = str(entitlements.get("application-identifier") or "")
    if not application_id.endswith(f".{bundle_id}"):
        die(f"The profile is for {application_id or 'an unknown app'}, not {bundle_id}.")
    groups = entitlements.get("com.apple.security.application-groups") or []
    # The watch app talks over WatchConnectivity and has no App Groups
    # entitlement. Only the iOS app and the widget must carry the group.
    if bundle_id in (BUNDLE_ID, WIDGET_BUNDLE_ID, SHARE_BUNDLE_ID) and APP_GROUP_ID not in groups:
        die(
            f"The {bundle_id} profile does not include {APP_GROUP_ID}, so signing would fail. "
            "Open developer.apple.com > Certificates, Identifiers & Profiles > Identifiers > "
            f"{bundle_id} > App Groups > Configure, tick {APP_GROUP_ID}, Continue, Save, then rerun."
        )
    if payload.get("Name") != profile_name:
        die("The profile name does not match the name the build will request.")


def pin_manual_signing(
    project_path: Path,
    *,
    identity: str,
    profiles: dict[str, str],
    keychain: Path,
) -> None:
    """Point the app, widget, and watch targets at their own App Store profiles.

    Build settings passed on the xcodebuild command line apply to every target,
    including Swift packages. Those packages must keep their own signing.
    Each matching build configuration gets the profile for the
    PRODUCT_BUNDLE_IDENTIFIER in the same configuration block.
    """
    if any(char in f"{identity}{''.join(profiles.values())}{keychain}" for char in '"\n'):
        die("The signing identity or profile name cannot be written into the project.")
    text = project_path.read_text()
    if "ProvisioningStyle = Automatic;" not in text:
        die("Could not find automatic provisioning on the app target.")
    text = text.replace("ProvisioningStyle = Automatic;", "ProvisioningStyle = Manual;")

    seen: list[str] = []

    def replacer(match: re.Match[str]) -> str:
        indent = match.group(1)
        block_end = text.find("};", match.end())
        block = text[match.end(): block_end if block_end != -1 else len(text)]
        found = re.search(r"PRODUCT_BUNDLE_IDENTIFIER = ([A-Za-z0-9.\-]+);", block)
        bundle = found.group(1) if found else ""
        profile_name = profiles.get(bundle)
        if profile_name is None:
            die(f"No App Store profile is set up for bundle ID {bundle or 'unknown'}.")
        seen.append(bundle)
        return (
            f"{indent}CODE_SIGN_STYLE = Manual;\n"
            f'{indent}CODE_SIGN_IDENTITY = "{identity}";\n'
            f'{indent}PROVISIONING_PROFILE_SPECIFIER = "{profile_name}";\n'
            f'{indent}OTHER_CODE_SIGN_FLAGS = "--keychain {keychain}";\n'
            f"{indent}DEVELOPMENT_TEAM = {TEAM_ID};"
        )

    updated = re.sub(
        rf"^(\t+)CODE_SIGN_STYLE = Automatic;\n\1DEVELOPMENT_TEAM = {TEAM_ID};",
        replacer,
        text,
        flags=re.M,
    )
    for bundle in profiles:
        if seen.count(bundle) < 2:
            die(f"Could not switch {bundle} to manual signing for this build.")
    project_path.write_text(updated)


def prepare_app_store_signing() -> None:
    path, env = key_path_from_env()
    work = Path(os.environ.get("ASC_KEY_DIR", "")).expanduser()
    if not work.is_dir():
        die("ASC_KEY_DIR is not a directory.")
    token = make_jwt(path, env["key_id"], env["issuer"])
    resources = {bundle: bundle_resource_id(token, bundle) for bundle in PROFILES}
    for resource in resources.values():
        delete_app_store_profiles(token, resource)

    key_path, csr_path = generate_distribution_csr(work)
    csr_pem = csr_path.read_text()
    if "PRIVATE KEY" in csr_pem:
        die("The certificate request contains a private key. Refusing to upload it.")
    cert_id, cert_der = create_distribution_certificate(token, csr_pem)
    cert_der_path = work / "distribution.cer"
    cert_pem_path = work / "distribution.pem"
    cert_der_path.write_bytes(cert_der)
    os.chmod(cert_der_path, 0o600)
    run_checked(
        ["openssl", "x509", "-inform", "DER", "-in", str(cert_der_path), "-out", str(cert_pem_path)],
        label="Reading the distribution certificate",
    )
    os.chmod(cert_pem_path, 0o600)
    if not public_keys_match(key_path, cert_pem_path):
        die("The certificate Apple returned does not match the key created on this runner.")

    password = base64.b64encode(os.urandom(24)).decode().rstrip("=")
    password_path = work / "keychain.pass"
    write_secret_file(password_path, password + "\n")
    p12_path = work / "distribution.p12"
    run_checked(
        [
            "openssl", "pkcs12", "-export",
            "-inkey", str(key_path),
            "-in", str(cert_pem_path),
            "-out", str(p12_path),
            "-passout", f"pass:{password}",
        ],
        secret=password,
        label="Packaging the distribution certificate",
    )
    os.chmod(p12_path, 0o600)

    log("Waiting 10 seconds for the new certificate to be ready for a profile.")
    time.sleep(10)
    uuid = ""
    for bundle, profile_name in PROFILES.items():
        bundle_uuid, profile = create_app_store_profile(token, resources[bundle], cert_id, profile_name)
        install_profile(profile, bundle_uuid)
        profile_path = (
            Path.home() / "Library/MobileDevice/Provisioning Profiles" / f"{bundle_uuid}.mobileprovision"
        )
        assert_profile_has_no_devices(profile_path, bundle, profile_name)
        if bundle == BUNDLE_ID:
            uuid = bundle_uuid

    keychain = work / "signing.keychain-db"
    identity = install_keychain(p12_path, password, keychain)
    log(f"Signing identity: {identity}")

    export_path = work / "ExportOptions.plist"
    write_export_options(export_path, PROFILES)
    pin_manual_signing(
        repo_root() / "ErdahlFamilyHub.xcodeproj" / "project.pbxproj",
        identity=identity,
        profiles=PROFILES,
        keychain=keychain,
    )

    # These lines are the only stdout. The workflow stores them for later steps.
    print(f"EXPORT_OPTIONS_PATH={export_path}")
    print(f"PROFILE_NAME={PROFILE_NAME}")
    print(f"PROFILE_UUID={uuid}")
    print(f"KEYCHAIN_PATH={keychain}")
    print(f"SIGNING_IDENTITY={identity}")


def png_size(path: Path) -> tuple[int, int, int]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        die(f"{path} is not a PNG.")
    length, kind = struct.unpack(">I4s", data[8:16])
    if kind != b"IHDR" or length < 13:
        die(f"{path} has no PNG header.")
    width, height, _bit, color, *_rest = struct.unpack(">IIBBBBB", data[16:29])
    return width, height, color


def self_test() -> None:
    root = repo_root()
    project = (root / "ErdahlFamilyHub.xcodeproj" / "project.pbxproj").read_text()
    if project.count(f"DEVELOPMENT_TEAM = {TEAM_ID};") < 2:
        die(f"The Xcode project should set DEVELOPMENT_TEAM to {TEAM_ID} on Debug and Release.")
    if "CODE_SIGN_STYLE = Automatic;" not in project:
        die("The Xcode project should use automatic signing.")
    if f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};" not in project:
        die(f"The Xcode project should use bundle ID {BUNDLE_ID}.")
    if f"PRODUCT_BUNDLE_IDENTIFIER = {WATCH_BUNDLE_ID};" not in project:
        die(f"The Xcode project should use watch bundle ID {WATCH_BUNDLE_ID}.")

    with (root / "ci" / "ExportOptions.plist").open("rb") as handle:
        export = plistlib.load(handle)
    if export.get("teamID") != TEAM_ID or export.get("signingStyle") != "manual":
        die("ci/ExportOptions.plist should use manual App Store signing and the project team.")
    if export.get("method") != "app-store-connect":
        die("ci/ExportOptions.plist should export for App Store Connect.")
    profiles = export.get("provisioningProfiles") or {}
    if profiles.get(BUNDLE_ID) != PROFILE_NAME:
        die("ci/ExportOptions.plist should name the App Store profile for the app bundle ID.")
    if profiles.get(WIDGET_BUNDLE_ID) != WIDGET_PROFILE_NAME:
        die("ci/ExportOptions.plist should name the App Store profile for the widget bundle ID.")
    if profiles.get(SHARE_BUNDLE_ID) != SHARE_PROFILE_NAME:
        die("ci/ExportOptions.plist should name the App Store profile for the share extension bundle ID.")
    if profiles.get(WATCH_BUNDLE_ID) != WATCH_PROFILE_NAME:
        die("ci/ExportOptions.plist should name the App Store profile for the watch bundle ID.")

    with (root / "ErdahlFamilyHub" / "Info.plist").open("rb") as handle:
        info = plistlib.load(handle)
    for key in (
        "NSCalendarsFullAccessUsageDescription",
        "NSCalendarsUsageDescription",
        "NSRemindersFullAccessUsageDescription",
        "NSRemindersUsageDescription",
        "NSContactsUsageDescription",
    ):
        value = info.get(key)
        if not isinstance(value, str) or len(value) < 20:
            die(f"Info.plist is missing a useful {key}.")
    if info.get("ITSAppUsesNonExemptEncryption") is not False:
        die("Info.plist should set ITSAppUsesNonExemptEncryption to false.")

    icon = root / "ErdahlFamilyHub" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
    width, height, color = png_size(icon)
    if (width, height, color) != (1024, 1024, 2):
        die("AppIcon.png should be a 1024x1024 PNG without transparency.")
    catalog = (icon.parent / "Contents.json").read_text()
    if "AppIcon.png" not in catalog:
        die("The app icon catalog should include AppIcon.png.")

    workflow = (root / ".github" / "workflows" / "testflight.yml").read_text()
    # The GitHub Actions workflow runs the same steps as Codemagic through
    # scripts/testflight_codemagic.sh. Those steps are checked further down.
    for needle in (
        "macos-26",
        "Xcode_26.6",
        "workflow_dispatch",
        "1,3,5,7,9,11",
        "ASC_API_KEY_P8",
        "ASC_ISSUER_ID",
        "ASC_KEY_ID",
        "ASC_TEAM_ID",
        "testflight_codemagic.sh",
        "CM_ENV=$GITHUB_ENV",
        "20000 + GITHUB_RUN_NUMBER * 100 + GITHUB_RUN_ATTEMPT",
        "BUILD_NUMBER_OVERRIDE",
        "prepare-signing",
        "export-ipa",
        "testflight_codemagic.sh upload",
        "testflight_codemagic.sh cleanup",
    ):
        if needle not in workflow:
            die(f"The TestFlight workflow is missing {needle}.")
    if re.search(r"(?m)^\s*(pull_request_target|pull_request|push)\s*:", workflow):
        die("The TestFlight workflow must start only by hand or on its schedule.")
    if "allowProvisioningUpdates" in workflow or "CODE_SIGN_STYLE=Automatic" in workflow:
        die("The workflow must not ask Xcode to create profiles. That path requires a registered device.")
    if "CODE_SIGN_STYLE = Manual" not in Path(__file__).read_text():
        die("The app target has to be switched to manual signing for the archive.")
    if PROFILE_TYPE != "IOS_APP_STORE":
        die("The workflow must create an App Store profile, which does not list devices.")
    if "echo \"$ASC_API_KEY_P8\"" in workflow or "echo $ASC_API_KEY_P8" in workflow:
        die("The workflow must not print ASC_API_KEY_P8.")
    if "iTMSTransporter" in workflow:
        die("Upload must use altool. The iTMSTransporter command on Xcode 26 is a stub.")
    if "-----BEGIN" in workflow:
        die("The workflow must not contain a private key.")

    codemagic = (root / "codemagic.yaml").read_text()
    codemagic_script = (root / "scripts" / "testflight_codemagic.sh").read_text()
    for needle in (
        "xcode: 26.6",
        "mac_mini_m2",
        "app_store_connect",
        "ASC_API_KEY_P8",
        "ASC_ISSUER_ID",
        "ASC_KEY_ID",
        "ASC_TEAM_ID",
        "testflight_codemagic.sh",
        "workflows:",
        "7000 + PROJECT_BUILD_NUMBER * 100 + 1",
    ):
        if needle not in codemagic:
            die(f"codemagic.yaml is missing {needle}.")
    if re.search(r"(?m)^\s*triggering\s*:", codemagic):
        die("codemagic.yaml must not start builds automatically. Omit triggering.")
    if re.search(r"(?m)^\s*events\s*:", codemagic):
        die("codemagic.yaml must not list automatic trigger events.")
    for blob, label in (
        (codemagic, "codemagic.yaml"),
        (codemagic_script, "scripts/testflight_codemagic.sh"),
    ):
        if "allowProvisioningUpdates" in blob or "CODE_SIGN_STYLE=Automatic" in blob:
            die(f"{label} must not ask Xcode to create profiles. That path requires a registered device.")
        if 'echo "$ASC_API_KEY_P8"' in blob or "echo $ASC_API_KEY_P8" in blob:
            die(f"{label} must not print ASC_API_KEY_P8.")
        if "iTMSTransporter" in blob:
            die(f"{label} must use altool. The iTMSTransporter command on Xcode 26 is a stub.")
        if "-----BEGIN" in blob:
            die(f"{label} must not contain a private key.")
    for needle in (
        "prepare-app-store-signing",
        "xcrun altool --upload-app",
        'API_PRIVATE_KEYS_DIR="$ASC_KEY_DIR"',
        "No suitable application records",
        "7000 + PROJECT_BUILD_NUMBER * 100 + 1",
        "6701",
        "CM_ENV",
        "CM_BUILD_DIR",
        "generic/platform=iOS",
        "com.erdahl.familyhub",
        "1.0.0",
        "${HOME}/asc-private",
    ):
        if needle not in codemagic_script:
            die(f"scripts/testflight_codemagic.sh is missing {needle}.")

    script_path = root / "scripts" / "testflight_codemagic.sh"
    syntax = subprocess.run(["bash", "-n", str(script_path)], capture_output=True, text=True)
    if syntax.returncode != 0:
        die(f"scripts/testflight_codemagic.sh has a bash syntax error.\n{syntax.stderr}")

    def run_build_number(value: str) -> subprocess.CompletedProcess[str]:
        env = {"PATH": os.environ.get("PATH", ""), "PROJECT_BUILD_NUMBER": value}
        return subprocess.run(
            ["bash", str(script_path), "print-build-number"],
            env=env,
            capture_output=True,
            text=True,
        )

    first = run_build_number("1")
    if first.returncode != 0 or first.stdout.strip() != "7101":
        die(f"The first Codemagic build number should be 7101.\n{first.stdout}\n{first.stderr}")
    second = run_build_number("2")
    if second.returncode != 0 or second.stdout.strip() != "7201":
        die("The second Codemagic build number should be 7201.")
    def run_override(value: str) -> subprocess.CompletedProcess[str]:
        env = {"PATH": os.environ.get("PATH", ""), "BUILD_NUMBER_OVERRIDE": value}
        return subprocess.run(
            ["bash", str(script_path), "print-build-number"],
            env=env,
            capture_output=True,
            text=True,
        )

    github_first = run_override("20101")
    if github_first.returncode != 0 or github_first.stdout.strip() != "20101":
        die("A GitHub Actions build number override of 20101 should be used as is.")
    for bad in ("12301", "101", "abc"):
        if run_override(bad).returncode == 0:
            die(f"Build number override accepted {bad!r}.")
    for bad in ("", "0", "abc"):
        rejected = run_build_number(bad)
        if rejected.returncode == 0:
            die(f"Build number calculation accepted {bad!r}.")

    secret_env = {
        "PATH": os.environ.get("PATH", ""),
        "ASC_ISSUER_ID": "issuer",
        "ASC_KEY_ID": "TESTKEY123",
        "ASC_TEAM_ID": TEAM_ID,
        "ASC_API_KEY_P8": "present-but-not-a-real-key",
    }
    checked = subprocess.run(
        ["bash", str(script_path), "check-secrets"],
        env=secret_env,
        capture_output=True,
        text=True,
    )
    if checked.returncode != 0:
        die(f"check-secrets rejected non-empty variables.\n{checked.stderr}")
    if "present-but-not-a-real-key" in checked.stdout or "present-but-not-a-real-key" in checked.stderr:
        die("check-secrets printed ASC_API_KEY_P8.")
    missing = subprocess.run(
        ["bash", str(script_path), "check-secrets"],
        env={"PATH": os.environ.get("PATH", ""), "ASC_KEY_ID": "TESTKEY123"},
        capture_output=True,
        text=True,
    )
    if missing.returncode == 0 or "ASC_API_KEY_P8" not in missing.stdout:
        die("check-secrets should name each missing variable and fail.")

    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp) / "home"
        key_dir = home / "asc-private"
        key_dir.mkdir(parents=True)
        (key_dir / "AuthKey_TEST.p8").write_text("secret-material")
        private_keys = home / ".appstoreconnect" / "private_keys"
        private_keys.mkdir(parents=True)
        (private_keys / "AuthKey_TEST.p8").write_text("secret-material")
        cleaned = subprocess.run(
            ["bash", str(script_path), "cleanup"],
            env={
                "PATH": os.environ.get("PATH", ""),
                "HOME": str(home),
                "ASC_KEY_DIR": str(key_dir),
                "KEYCHAIN_PATH": str(Path(tmp) / "not-our-keychain"),
            },
            capture_output=True,
            text=True,
        )
        if cleaned.returncode != 0:
            die(f"cleanup failed.\n{cleaned.stderr}")
        if key_dir.exists() or private_keys.exists():
            die("cleanup left the API key on disk.")
        if "secret-material" in cleaned.stdout or "secret-material" in cleaned.stderr:
            die("cleanup printed key material.")
        if (Path(tmp) / "not-our-keychain").exists():
            die("cleanup created a keychain outside the private directory.")

    generated = subprocess.run(
        ["openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256"],
        capture_output=True,
    )
    if generated.returncode != 0 or b"BEGIN" not in generated.stdout:
        die("openssl could not generate a test key.")
    original = generated.stdout.decode()
    body = re.sub(r"\s+", "", PEM_RE.fullmatch(original.strip()).group(2))
    cases = {
        "multiline": original,
        "spaces": re.sub(r"\s+", " ", original).strip(),
        "literal-newlines": original.replace("\n", "\\n"),
        "crlf": original.replace("\n", "\r\n"),
        "quoted-spaces": '"' + re.sub(r"\s+", " ", original).strip() + '"',
    }
    for name, raw in cases.items():
        normalized = normalize_pem(raw)
        if "BEGIN" not in normalized or body not in re.sub(r"\s+", "", normalized):
            die(f"PEM repair failed for the {name} form.")
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "key.pem"
            write_secret_file(path, normalized)
            if not openssl_accepts(path):
                die(f"openssl rejected the repaired {name} key.")

    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp) / "home"
        home.mkdir()
        cm_env = Path(tmp) / "cm.env"
        base_env = {
            "PATH": os.environ.get("PATH", ""),
            "HOME": str(home),
            "CM_ENV": str(cm_env),
            "ASC_API_KEY_P8": cases["spaces"],
            "ASC_KEY_ID": "TESTKEY123",
            "ASC_ISSUER_ID": "00000000-0000-4000-8000-000000000000",
            "ASC_TEAM_ID": TEAM_ID,
        }
        prepared = subprocess.run(
            ["bash", str(script_path), "prepare-key-dir"],
            env=base_env,
            capture_output=True,
            text=True,
        )
        if prepared.returncode != 0:
            die(f"prepare-key-dir failed.\n{prepared.stderr}")
        leaked = body[:24]
        if leaked in prepared.stdout or leaked in prepared.stderr:
            die("prepare-key-dir printed key material.")
        key_dir = home / "asc-private"
        env_text = cm_env.read_text()
        if f"ASC_KEY_DIR={key_dir}" not in env_text:
            die("prepare-key-dir did not record ASC_KEY_DIR for the next step.")
        if not key_dir.is_dir() or stat.S_IMODE(key_dir.stat().st_mode) != 0o700:
            die("prepare-key-dir did not create a private directory.")
        write_env = dict(base_env)
        write_env["ASC_KEY_DIR"] = str(key_dir)
        written = subprocess.run(
            ["bash", str(script_path), "write-key"],
            env=write_env,
            capture_output=True,
            text=True,
        )
        if written.returncode != 0:
            die(f"Codemagic write-key failed.\n{written.stderr}{written.stdout}")
        if leaked in written.stdout or leaked in written.stderr or "PRIVATE KEY" in written.stdout:
            die("Codemagic write-key printed private key material.")
        env_text = cm_env.read_text()
        auth_path = key_dir / "AuthKey_TESTKEY123.p8"
        if f"ASC_KEY_PATH={auth_path}" not in env_text:
            die("Codemagic write-key did not record ASC_KEY_PATH.")
        if "ASC_API_KEY_P8=" not in env_text:
            die("Codemagic write-key did not clear ASC_API_KEY_P8 for later steps.")
        if "BEGIN" in env_text or leaked in env_text:
            die("CM_ENV contains key material.")
        if not auth_path.is_file() or stat.S_IMODE(auth_path.stat().st_mode) != 0o600:
            die("Codemagic write-key did not leave a private AuthKey file.")

    token = _jwt_roundtrip(original)
    if token.count(".") != 2:
        die("JWT self-test did not produce a token.")

    with tempfile.TemporaryDirectory() as tmp:
        key_dir = Path(tmp) / "private"
        key_dir.mkdir()
        os.chmod(key_dir, 0o700)
        env = {
            "PATH": os.environ.get("PATH", ""),
            "HOME": tmp,
            "ASC_API_KEY_P8": cases["spaces"],
            "ASC_KEY_ID": "TESTKEY123",
            "ASC_ISSUER_ID": "00000000-0000-4000-8000-000000000000",
            "ASC_TEAM_ID": TEAM_ID,
            "ASC_KEY_DIR": str(key_dir),
        }
        proc = subprocess.run(
            [sys.executable, str(Path(__file__).resolve()), "write-key"],
            env=env,
            capture_output=True,
            text=True,
        )
        leaked = body[:24]
        if leaked in proc.stdout or leaked in proc.stderr or "PRIVATE KEY" in proc.stdout:
            die("write-key printed private key material.")
        if proc.returncode != 0:
            die("write-key failed on a repaired test key.")
        written = key_dir / "AuthKey_TESTKEY123.p8"
        if not written.is_file() or stat.S_IMODE(written.stat().st_mode) != 0o600:
            die("write-key did not leave a private AuthKey file.")
        if not proc.stdout.startswith(f"ASC_KEY_PATH={written}"):
            die("write-key did not report the key path.")

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        key_path, csr_path = generate_distribution_csr(tmp_path)
        csr_text = csr_path.read_text()
        if "PRIVATE KEY" in csr_text or "BEGIN CERTIFICATE REQUEST" not in csr_text:
            die("The certificate request was not a public CSR.")
        if stat.S_IMODE(key_path.stat().st_mode) != 0o600:
            die("The distribution key was not kept private.")
        export_path = tmp_path / "ExportOptions.plist"
        write_export_options(export_path, PROFILES)
        with export_path.open("rb") as handle:
            generated = plistlib.load(handle)
        if generated.get("signingStyle") != "manual" or "ProvisionedDevices" in generated:
            die("Generated export options are not a device-free App Store export.")
        if generated.get("provisioningProfiles") != PROFILES:
            die("Generated export options are missing the app, widget, or watch profile.")
        original = (root / "ErdahlFamilyHub.xcodeproj" / "project.pbxproj").read_text()
        sample = tmp_path / "project.pbxproj"
        sample.write_text(original)
        pin_manual_signing(
            sample,
            identity="Apple Distribution: Example (R6WDL985SY)",
            profiles=PROFILES,
            keychain=tmp_path / "signing.keychain-db",
        )
        pinned = sample.read_text()
        if "ProvisioningStyle = Automatic" in pinned or pinned.count("CODE_SIGN_STYLE = Manual") != 8:
            die("Manual signing was not applied to the app, widget, share extension, and watch targets.")
        if "CODE_SIGN_STYLE = Automatic" not in pinned:
            die("Manual signing should leave the test target on automatic signing.")
        if "Erdahl Family Hub App Store" not in pinned:
            die("The app target was not pointed at the App Store profile.")
        if pinned.count(f'PROVISIONING_PROFILE_SPECIFIER = "{SHARE_PROFILE_NAME}";') != 2:
            die("Manual signing did not write the share extension profile into both configurations.")
        if pinned.count(f'PROVISIONING_PROFILE_SPECIFIER = "{WIDGET_PROFILE_NAME}";') != 2:
            die("The widget target was not pointed at its App Store profile.")
        if pinned.count(f'PROVISIONING_PROFILE_SPECIFIER = "{WATCH_PROFILE_NAME}";') != 2:
            die("The watch target was not pointed at its App Store profile.")
        if pinned.count(f'PROVISIONING_PROFILE_SPECIFIER = "{PROFILE_NAME}";') != 2:
            die("The app target should keep its own App Store profile.")
        if (root / "ErdahlFamilyHub.xcodeproj" / "project.pbxproj").read_text() != original:
            die("The signing step must not change the committed Xcode project.")
    print("asc_api self-test passed.")


def _jwt_roundtrip(pem_text: str) -> str:
    with tempfile.TemporaryDirectory() as tmp:
        key_path = Path(tmp) / "AuthKey_TESTKEY123.p8"
        write_secret_file(key_path, normalize_pem(pem_text))
        public = Path(tmp) / "public.pem"
        extracted = subprocess.run(
            ["openssl", "pkey", "-in", str(key_path), "-pubout", "-out", str(public)],
            capture_output=True,
        )
        if extracted.returncode != 0:
            die("openssl could not derive a public key for the JWT self-test.")
        token = make_jwt(key_path, "TESTKEY123", "00000000-0000-4000-8000-000000000000")
        header, payload, signature = token.split(".")
        signing_input = f"{header}.{payload}".encode()
        padded = signature + "=" * (-len(signature) % 4)
        raw = base64.urlsafe_b64decode(padded)
        if len(raw) != 64:
            die("JWT signature is not a P-256 signature.")
        (Path(tmp) / "sig.der").write_bytes(raw_to_der(raw))
        verified = subprocess.run(
            ["openssl", "dgst", "-sha256", "-verify", str(public), "-signature", str(Path(tmp) / "sig.der")],
            input=signing_input,
            capture_output=True,
        )
        if verified.returncode != 0:
            die("JWT signature did not verify.")
        return token


def report_store_setup() -> None:
    """Read-only report of the App Store Connect setup Premium and push need.

    Only GET requests. It never creates, edits, or deletes anything, and a
    failure here only prints a note (the TestFlight step marks it
    ignore_failure).
    """
    path, env = key_path_from_env()
    token = make_jwt(path, env["key_id"], env["issuer"])
    query = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID, "limit": "5"})
    status, payload = request("GET", f"{API_ROOT}/v1/apps?{query}", token)
    apps = payload.get("data") if isinstance(payload, dict) else None
    if status != 200 or not apps:
        print(f"Could not read the app record. {error_summary(status, payload)}")
        return
    app_id = apps[0].get("id", "")
    print(f"App record: {APP_STORE_NAME} ({BUNDLE_ID}), id {app_id}")
    status, payload = request("GET", f"{API_ROOT}/v1/apps/{app_id}/subscriptionGroups?limit=50", token)
    groups = payload.get("data") if isinstance(payload, dict) else None
    if status != 200:
        print(f"Could not read subscription groups. {error_summary(status, payload)}")
        groups = []
    if not groups:
        print("Subscription groups: none yet.")
    for group in groups or []:
        name = (group.get("attributes") or {}).get("referenceName", "")
        print(f"Subscription group: {name} ({group.get('id', '')})")
        gid = group.get("id", "")
        status, subs_payload = request("GET", f"{API_ROOT}/v1/subscriptionGroups/{gid}/subscriptions?limit=50", token)
        subs = subs_payload.get("data") if isinstance(subs_payload, dict) else None
        for sub in subs or []:
            attrs = sub.get("attributes") or {}
            print(
                "  Product {pid}: state {state}, period {period}, name {name}".format(
                    pid=attrs.get("productId", ""),
                    state=attrs.get("state", ""),
                    period=attrs.get("subscriptionPeriod", ""),
                    name=attrs.get("name", ""),
                )
            )
            sid = sub.get("id", "")
            status, offers = request("GET", f"{API_ROOT}/v1/subscriptions/{sid}/introductoryOffers?limit=20", token)
            for offer in (offers.get("data") if isinstance(offers, dict) else None) or []:
                oattrs = offer.get("attributes") or {}
                print(f"    Intro offer: {oattrs.get('offerMode', '')} for {oattrs.get('duration', '')}")
    for identifier in (BUNDLE_ID, WIDGET_BUNDLE_ID, SHARE_BUNDLE_ID, WATCH_BUNDLE_ID):
        query = urllib.parse.urlencode({"filter[identifier]": identifier, "limit": "5"})
        status, payload = request("GET", f"{API_ROOT}/v1/bundleIds?{query}", token)
        data = payload.get("data") if isinstance(payload, dict) else None
        if status != 200 or not data:
            print(f"Bundle ID {identifier}: not found. {error_summary(status, payload)}")
            continue
        rid = data[0].get("id", "")
        status, caps = request("GET", f"{API_ROOT}/v1/bundleIds/{rid}/bundleIdCapabilities", token)
        names = sorted(
            str((c.get("attributes") or {}).get("capabilityType", ""))
            for c in ((caps.get("data") if isinstance(caps, dict) else None) or [])
        )
        print(f"Bundle ID {identifier} capabilities: {', '.join(names) or 'none'}")


def report_crashes() -> None:
    """Read-only: print recent TestFlight crash submissions and their logs.

    Only GET requests. Crash logs are diagnostic text, not secrets.
    Lists app-wide betaFeedbackCrashSubmissions (with the related build)
    and also queries builds 8901 and 8801 directly so those reports are
    not missed if they fall outside the default page.
    """
    path, env = key_path_from_env()
    token = make_jwt(path, env["key_id"], env["issuer"])
    query = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID, "limit": "5"})
    status, payload = request("GET", f"{API_ROOT}/v1/apps?{query}", token)
    apps = payload.get("data") if isinstance(payload, dict) else None
    if status != 200 or not apps:
        print(f"Could not read the app record. {error_summary(status, payload)}")
        return
    app_id = apps[0].get("id", "")

    query = urllib.parse.urlencode({"filter[app]": app_id, "sort": "-uploadedDate", "limit": "15"})
    status, builds_payload = request("GET", f"{API_ROOT}/v1/builds?{query}", token)
    builds = (builds_payload.get("data") if isinstance(builds_payload, dict) else None) or []
    if status != 200:
        print(f"Could not list builds. {error_summary(status, builds_payload)}")
    build_by_id: dict[str, dict[str, str]] = {}
    print("Recent TestFlight builds:")
    for build in builds:
        bid = str(build.get("id") or "")
        attrs = build.get("attributes") or {}
        info = {
            "version": str(attrs.get("version") or ""),
            "uploadedDate": str(attrs.get("uploadedDate") or ""),
            "processingState": str(attrs.get("processingState") or ""),
        }
        build_by_id[bid] = info
        print(f"  {info['version'] or '?'} id={bid} uploaded={info['uploadedDate']} state={info['processingState']}")

    included_builds: dict[str, dict[str, str]] = dict(build_by_id)

    def build_info_from(payload_obj: object, sub: dict) -> dict[str, str]:
        rel = ((sub.get("relationships") or {}).get("build") or {}).get("data") or {}
        bid = str(rel.get("id") or "")
        if bid and bid in included_builds:
            return {"id": bid, **included_builds[bid]}
        included = payload_obj.get("included") if isinstance(payload_obj, dict) else None
        for item in included or []:
            if not isinstance(item, dict):
                continue
            if item.get("type") == "builds" and str(item.get("id") or "") == bid:
                attrs = item.get("attributes") or {}
                info = {
                    "version": str(attrs.get("version") or ""),
                    "uploadedDate": str(attrs.get("uploadedDate") or ""),
                    "processingState": str(attrs.get("processingState") or ""),
                }
                included_builds[bid] = info
                return {"id": bid, **info}
        return {"id": bid, "version": "", "uploadedDate": "", "processingState": ""}

    def print_submission(payload_obj: object, sub: dict) -> None:
        attrs = sub.get("attributes") or {}
        info = build_info_from(payload_obj, sub)
        print("=" * 70)
        print(f"Build {info.get('version') or 'unknown'} (build id {info.get('id') or 'unknown'})")
        print(json.dumps({
            "submissionId": sub.get("id"),
            "buildVersion": info.get("version"),
            "buildId": info.get("id"),
            "createdDate": attrs.get("createdDate"),
            "comment": attrs.get("comment"),
            "deviceModel": attrs.get("deviceModel"),
            "osVersion": attrs.get("osVersion"),
            "appUptimeInMilliseconds": attrs.get("appUptimeInMilliseconds"),
            "connectionType": attrs.get("connectionType"),
            "batteryPercentage": attrs.get("batteryPercentage"),
            "architecture": attrs.get("architecture"),
            "appPlatform": attrs.get("appPlatform"),
            "devicePlatform": attrs.get("devicePlatform"),
            "buildBundleId": attrs.get("buildBundleId"),
        }, indent=1))
        sid = sub.get("id", "")
        status, log = request("GET", f"{API_ROOT}/v1/betaFeedbackCrashSubmissions/{sid}/crashLog", token)
        data = log.get("data") if isinstance(log, dict) else None
        text = ((data or {}).get("attributes") or {}).get("logText") if isinstance(data, dict) else None
        if text:
            print(text[:60000])
        else:
            print(f"No crash log text yet. {error_summary(status, log)}")

    def list_submissions(label: str, extra: dict[str, str]) -> list[dict]:
        params = {
            "limit": "50",
            "sort": "-createdDate",
            "include": "build",
            "fields[builds]": "version,uploadedDate,processingState",
        }
        params.update(extra)
        url = f"{API_ROOT}/v1/apps/{app_id}/betaFeedbackCrashSubmissions?{urllib.parse.urlencode(params)}"
        status, payload = request("GET", url, token)
        subs = payload.get("data") if isinstance(payload, dict) else None
        if status != 200:
            print(f"{label}: could not read crash submissions. {error_summary(status, payload)}")
            return []
        print(f"{label}: {len(subs or [])} crash submission(s)")
        for sub in subs or []:
            if isinstance(sub, dict):
                print_submission(payload, sub)
        return [s for s in (subs or []) if isinstance(s, dict)]

    list_submissions("All recent crash submissions", {})

    wanted_versions = ("8901", "8801")
    wanted = [(bid, info) for bid, info in build_by_id.items() if info.get("version") in wanted_versions]
    if not wanted:
        print("Builds 8901 and 8801 were not in the last 15 uploaded builds.")
    else:
        found_versions = {info.get("version") for _, info in wanted}
        for version in wanted_versions:
            if version not in found_versions:
                print(f"Build {version} was not in the last 15 uploaded builds.")
        ids = ",".join(bid for bid, _ in wanted)
        label = "Crash submissions for builds " + ", ".join(
            f"{info.get('version')} ({bid})" for bid, info in wanted
        )
        list_submissions(label, {"filter[build]": ids})

    # Screenshot feedback can be sent from the same TestFlight sheet.
    shot_url = (
        f"{API_ROOT}/v1/apps/{app_id}/betaFeedbackScreenshotSubmissions?"
        + urllib.parse.urlencode({
            "limit": "20",
            "sort": "-createdDate",
            "include": "build",
            "fields[builds]": "version,uploadedDate,processingState",
        })
    )
    status, shots = request("GET", shot_url, token)
    shot_subs = shots.get("data") if isinstance(shots, dict) else None
    if status != 200:
        print(f"Could not read screenshot feedback. {error_summary(status, shots)}")
    else:
        print(f"Screenshot feedback submissions found: {len(shot_subs or [])}")
        for sub in shot_subs or []:
            if not isinstance(sub, dict):
                continue
            attrs = sub.get("attributes") or {}
            info = build_info_from(shots, sub)
            print(
                f"  screenshot build {info.get('version') or 'unknown'} "
                f"created={attrs.get('createdDate')} comment={attrs.get('comment')!r} "
                f"device={attrs.get('deviceModel')} os={attrs.get('osVersion')}"
            )

    for build in builds:
        version = (build.get("attributes") or {}).get("version", "")
        bid = build.get("id", "")
        status, sigs = request("GET", f"{API_ROOT}/v1/builds/{bid}/diagnosticSignatures?limit=20", token)
        items = (sigs.get("data") if isinstance(sigs, dict) else None) or []
        print(
            f"Build {version}: {len(items)} diagnostic signatures. "
            f"{'' if status == 200 else error_summary(status, sigs)}"
        )
        for sig in items:
            a = sig.get("attributes") or {}
            print(f"  {a.get('diagnosticType', '')} weight {a.get('weight', '')}: {a.get('signature', '')}")


def main() -> None:
    if any("BEGIN" in arg or "PRIVATE" in arg for arg in sys.argv):
        die("Refusing to read key material from the command line.")
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    commands = {
        "self-test": self_test,
        "write-key": write_key,
        "register-bundle-id": register_bundle_id,
        "revoke-distribution-certs": revoke_distribution_certs,
        "prepare-app-store-signing": prepare_app_store_signing,
        "report-store-setup": report_store_setup,
        "report-crashes": report_crashes,
    }
    if command not in commands:
        die(
            "Usage: asc_api.py self-test | write-key | register-bundle-id | "
            "revoke-distribution-certs | prepare-app-store-signing | report-store-setup | report-crashes"
        )
    commands[command]()


if __name__ == "__main__":
    main()
