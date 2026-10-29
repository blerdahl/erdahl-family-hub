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


def register_bundle_id() -> None:
    path, env = key_path_from_env()
    token = make_jwt(path, env["key_id"], env["issuer"])
    query = urllib.parse.urlencode({"filter[identifier]": BUNDLE_ID, "limit": "5"})
    status, payload = request("GET", f"{API_ROOT}/v1/bundleIds?{query}", token)
    if status != 200:
        explain_auth_failure(status, payload)
    matches = []
    if isinstance(payload, dict):
        matches = [
            item
            for item in payload.get("data") or []
            if isinstance(item, dict)
            and (item.get("attributes") or {}).get("identifier") == BUNDLE_ID
        ]
    if matches:
        print(f"Bundle ID {BUNDLE_ID} is already registered.")
    else:
        body = {
            "data": {
                "type": "bundleIds",
                "attributes": {
                    "identifier": BUNDLE_ID,
                    "name": APP_STORE_NAME,
                    "platform": "IOS",
                    "seedId": TEAM_ID,
                },
            }
        }
        status, payload = request("POST", f"{API_ROOT}/v1/bundleIds", token, body)
        if status == 201:
            print(f"Registered bundle ID {BUNDLE_ID} ({APP_STORE_NAME}).")
            print("Waiting 20 seconds for the new bundle ID to be ready for signing.")
            time.sleep(20)
        elif status == 409 and is_duplicate(payload):
            print(f"Bundle ID {BUNDLE_ID} is already registered.")
        elif status in (401, 403):
            explain_auth_failure(status, payload)
        else:
            taken = ""
            if isinstance(payload, dict) and "not available" in json.dumps(payload).lower():
                taken = (
                    f" {BUNDLE_ID} is registered to another Apple Developer team. "
                    "The Xcode project has to move to a different bundle ID before the app record is created."
                )
            die(f"Could not register bundle ID {BUNDLE_ID}. {error_summary(status, payload)}.{taken}")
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
        print("No Apple Distribution certificates to revoke. Xcode will create one while it signs.")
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

    with (root / "ci" / "ExportOptions.plist").open("rb") as handle:
        export = plistlib.load(handle)
    if export.get("teamID") != TEAM_ID or export.get("signingStyle") != "automatic":
        die("ci/ExportOptions.plist should use automatic signing and the project team.")
    if export.get("method") != "app-store-connect":
        die("ci/ExportOptions.plist should export for App Store Connect.")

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
    for needle in (
        "macos-latest",
        "workflow_dispatch",
        "1,3,5,7,9,11",
        "ASC_API_KEY_P8",
        "ASC_ISSUER_ID",
        "ASC_KEY_ID",
        "ASC_TEAM_ID",
        "-allowProvisioningUpdates",
        "-authenticationKeyPath",
        "-authenticationKeyID",
        "-authenticationKeyIssuerID",
        "XCRemoteSwiftPackageReference",
    ):
        if needle not in workflow:
            die(f"The TestFlight workflow is missing {needle}.")
    if "echo \"$ASC_API_KEY_P8\"" in workflow or "echo $ASC_API_KEY_P8" in workflow:
        die("The workflow must not print ASC_API_KEY_P8.")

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


def main() -> None:
    if any("BEGIN" in arg or "PRIVATE" in arg for arg in sys.argv):
        die("Refusing to read key material from the command line.")
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    commands = {
        "self-test": self_test,
        "write-key": write_key,
        "register-bundle-id": register_bundle_id,
        "revoke-distribution-certs": revoke_distribution_certs,
    }
    if command not in commands:
        die(
            "Usage: asc_api.py self-test | write-key | register-bundle-id | revoke-distribution-certs"
        )
    commands[command]()


if __name__ == "__main__":
    main()
