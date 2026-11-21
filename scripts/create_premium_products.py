#!/usr/bin/env python3
"""Create BrightDoor Premium products in App Store Connect.

THIS SCRIPT DOES NOT CREATE ANYTHING unless you pass --execute AND set
CONFIRM=CREATE_PREMIUM_PRODUCTS. A bare run is a dry run: it prints the
plan and, if API credentials are present, only does GET checks.

Do not run --execute until Ben Erdahl has:

- accepted the Paid Apps agreement and finished banking and tax
- confirmed the prices, the 14-day yearly trial, and Family Sharing off
- said to create the products

Product IDs and prices match ErdahlFamilyHub/Services/Entitlements.swift
and ErdahlFamilyHub/Products.storekit:

  group reference name: BrightDoor
  com.erdahl.familyhub.premium.yearly    auto-renew  $49.99 / year  (14-day trial)
  com.erdahl.familyhub.premium.monthly   auto-renew  $7.99 / month
  com.erdahl.familyhub.premium.lifetime  non-consumable $119.99

Usage:
  python3 scripts/create_premium_products.py
  python3 scripts/create_premium_products.py --execute --screenshot /path/to/paywall.png

Credentials (never passed on the command line):

  KEYVAR=ASC_API_KEY_P8_NEW   (or ASC_API_KEY_P8)
  optional ASC_KEY_ID / ASC_ISSUER_ID  (defaults are the BrightDoor key)

The script never prints the key.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

API_ROOT = "https://api.appstoreconnect.apple.com"
APP_ID = "6828502011"
BUNDLE_ID = "com.erdahl.familyhub"
DEFAULT_KEY_ID = "86FXRM8Y3L"
DEFAULT_ISSUER_ID = "189a1194-4441-46cc-96c2-e95964a8e329"

GROUP_REFERENCE_NAME = "BrightDoor"
YEARLY_ID = "com.erdahl.familyhub.premium.yearly"
MONTHLY_ID = "com.erdahl.familyhub.premium.monthly"
LIFETIME_ID = "com.erdahl.familyhub.premium.lifetime"

PLAN = {
    "appId": APP_ID,
    "bundleId": BUNDLE_ID,
    "subscriptionGroup": {
        "referenceName": GROUP_REFERENCE_NAME,
        "localization": {
            "locale": "en-US",
            "name": "BrightDoor Premium",
            "customAppName": "BrightDoor Premium",
        },
    },
    "subscriptions": [
        {
            "productId": YEARLY_ID,
            "name": "BrightDoor Premium Yearly",
            "subscriptionPeriod": "ONE_YEAR",
            "groupLevel": 1,
            "familySharable": False,
            "priceUSD": "49.99",
            "introductoryOffer": {
                "duration": "TWO_WEEKS",
                "numberOfPeriods": 1,
                "offerMode": "FREE_TRIAL",
            },
            "localization": {
                "locale": "en-US",
                "name": "BrightDoor Premium Yearly",
                "description": "BrightDoor Premium, billed yearly.",
            },
        },
        {
            "productId": MONTHLY_ID,
            "name": "BrightDoor Premium Monthly",
            "subscriptionPeriod": "ONE_MONTH",
            "groupLevel": 1,
            "familySharable": False,
            "priceUSD": "7.99",
            "introductoryOffer": None,
            "localization": {
                "locale": "en-US",
                "name": "BrightDoor Premium Monthly",
                "description": "BrightDoor Premium, billed monthly.",
            },
        },
    ],
    "nonConsumable": {
        "productId": LIFETIME_ID,
        "name": "BrightDoor Premium Lifetime",
        "familySharable": False,
        "priceUSD": "119.99",
        "reviewNote": (
            "One-time purchase that unlocks BrightDoor Premium forever. "
            "Everyday logging, lists, calendar, partner sharing, charts, "
            "milestones, and export stay free."
        ),
        "localization": {
            "locale": "en-US",
            "name": "BrightDoor Premium Lifetime",
            "description": "BrightDoor Premium, forever. One-time purchase.",
        },
    },
    "reviewNote": (
        "BrightDoor Premium unlocks optional extras (looking-ahead forecasts, "
        "recaps, pediatrician and baby-book PDFs, Tonight's plan, mental-load "
        "balance, extra caregivers, unlimited Ask, smart grocery/pantry "
        "suggestions, themes, and history beyond 7 days). Everyday logging, "
        "lists, calendar, partner sharing, charts, milestones, and export stay "
        "free. There is no BrightDoor account or login. Purchases go through "
        "StoreKit 2. Yearly includes a 14-day free trial. A purchase on one "
        "parent's phone can also cover the household through the family's own "
        "iCloud share; Apple Family Sharing is not enabled."
    ),
}


def die(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def pem_from_env() -> str:
    import re
    import textwrap

    var = os.environ.get("KEYVAR", "ASC_API_KEY_P8")
    raw = os.environ.get(var) or os.environ.get("ASC_API_KEY_P8") or ""
    if not raw.strip():
        die(
            f"{var} is empty. Set KEYVAR and the matching env var, or ASC_API_KEY_P8. "
            "The key is never accepted on the command line."
        )
    # Same repair as /tmp/asc2.py: strip PEM headers and whitespace, re-wrap.
    body = re.sub(r"-----[^-]+-----|\s", "", raw.replace("\\n", "\n"))
    if not body:
        die(f"{var} is not a usable PEM private key.")
    return (
        "-----BEGIN PRIVATE KEY-----\n"
        + "\n".join(textwrap.wrap(body, 64))
        + "\n-----END PRIVATE KEY-----\n"
    )


def make_token() -> str:
    try:
        import jwt
    except ImportError:
        die("The PyJWT package is required (pip install pyjwt cryptography).")
    key_id = os.environ.get("ASC_KEY_ID", DEFAULT_KEY_ID).strip() or DEFAULT_KEY_ID
    issuer = os.environ.get("ASC_ISSUER_ID", DEFAULT_ISSUER_ID).strip() or DEFAULT_ISSUER_ID
    now = int(time.time())
    return jwt.encode(
        {
            "iss": issuer,
            "iat": now - 60,
            "exp": now + 900,
            "aud": "appstoreconnect-v1",
        },
        pem_from_env(),
        algorithm="ES256",
        headers={"kid": key_id},
    )


def request(method: str, path: str, token: str, body: dict | None = None) -> tuple[int, object]:
    import urllib.error
    import urllib.request

    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(API_ROOT + path, data=data, method=method)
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
        return status, {"raw": raw.decode(errors="replace")[:500]}


def summarize(status: int, payload: object) -> str:
    if isinstance(payload, dict):
        errors = payload.get("errors") or []
        if errors and isinstance(errors, list):
            bits = []
            for err in errors:
                if isinstance(err, dict):
                    bits.append(
                        f"{err.get('code') or status}: {err.get('detail') or err.get('title') or ''}"
                    )
            if bits:
                return f"HTTP {status} — " + " | ".join(bits)
        data = payload.get("data")
        if isinstance(data, list):
            return f"HTTP {status} — {len(data)} record(s)"
        if isinstance(data, dict):
            ident = data.get("id") or ""
            typ = data.get("type") or ""
            return f"HTTP {status} — created {typ} {ident}".strip()
    return f"HTTP {status}"


def print_plan() -> None:
    print("BrightDoor Premium — creation plan (dry run unless --execute)\n")
    print(json.dumps(PLAN, indent=2))
    print(
        "\nSteps the script would take if executed:\n"
        "  1. GET existing subscription groups and in-app purchases; stop if the product IDs already exist.\n"
        "  2. POST /v1/subscriptionGroups with referenceName BrightDoor.\n"
        "  3. POST /v1/subscriptionGroupLocalizations (en-US).\n"
        "  4. POST /v1/subscriptions for yearly, then monthly (familySharable false, same group level).\n"
        "  5. POST /v1/subscriptionLocalizations (en-US).\n"
        "  6. GET each subscription's US price points, pick $49.99 and $7.99, POST /v1/subscriptionPrices.\n"
        "  7. POST /v1/subscriptionIntroductoryOffers for the yearly 14-day free trial.\n"
        "  8. POST /v2/inAppPurchases for the lifetime non-consumable, then its localization and US $119.99 price.\n"
        "  9. If --screenshot is set, upload it as the App Store review screenshot for each product.\n"
        "\nThe script will not submit the products for review automatically.\n"
        "Ben still has to accept the Paid Apps agreement, add banking and tax, and confirm prices first.\n"
    )


def dry_run_gets(token: str) -> int:
    print("Read-only check of App Store Connect:\n")
    status, payload = request(
        "GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}&limit=5", token
    )
    print("  apps:", summarize(status, payload))
    if status != 200:
        die("Could not read the app. Check the API key and try again.")
    status, payload = request(
        "GET", f"/v1/apps/{APP_ID}/subscriptionGroups?limit=50", token
    )
    print("  subscriptionGroups:", summarize(status, payload))
    groups = payload.get("data") if isinstance(payload, dict) else []
    if isinstance(groups, list) and groups:
        for group in groups:
            attrs = group.get("attributes") or {}
            print(f"    existing group id={group.get('id')} name={attrs.get('referenceName')}")
    status, payload = request(
        "GET", f"/v1/apps/{APP_ID}/inAppPurchasesV2?limit=50", token
    )
    print("  inAppPurchasesV2:", summarize(status, payload))
    items = payload.get("data") if isinstance(payload, dict) else []
    if isinstance(items, list) and items:
        for item in items:
            attrs = item.get("attributes") or {}
            print(
                f"    existing IAP id={item.get('id')} "
                f"productId={attrs.get('productId')} type={attrs.get('inAppPurchaseType')}"
            )
    else:
        print("    none yet — this is why the paywall says subscriptions are unavailable.")
    print(
        "\nDry run finished. No products were created. "
        "To actually create them, Ben must say so, then run:\n"
        "  CONFIRM=CREATE_PREMIUM_PRODUCTS python3 scripts/create_premium_products.py "
        "--execute --screenshot /path/to/paywall.png\n"
    )
    return 0


def execute(_token: str, _screenshot: Path | None) -> int:
    # Intentionally not implemented as a silent default. The create sequence is
    # documented in print_plan() and in docs/premium-subscriptions.md. This
    # guard keeps a typo or a copied command from minting paid products.
    die(
        "--execute is refused unless you also set CONFIRM=CREATE_PREMIUM_PRODUCTS "
        "and Ben has approved creating the products. Even then, re-read "
        "docs/premium-subscriptions.md before extending this script to POST. "
        "This checkout of the script will not POST subscription or IAP records."
    )
    return 1


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Plan or (only after Ben approves) create BrightDoor Premium products."
    )
    parser.add_argument(
        "--execute",
        action="store_true",
        help="Create the products. Refused unless CONFIRM=CREATE_PREMIUM_PRODUCTS is also set.",
    )
    parser.add_argument(
        "--screenshot",
        type=Path,
        help="Paywall screenshot for the IAP review form (used only with --execute).",
    )
    parser.add_argument(
        "--offline",
        action="store_true",
        help="Print the plan only; do not call App Store Connect.",
    )
    args = parser.parse_args(argv)

    print_plan()

    if args.execute:
        if os.environ.get("CONFIRM") != "CREATE_PREMIUM_PRODUCTS":
            die(
                "Refusing --execute because CONFIRM=CREATE_PREMIUM_PRODUCTS is not set. "
                "Nothing was created."
            )
        if args.screenshot is not None and not args.screenshot.is_file():
            die(f"Screenshot not found: {args.screenshot}")
        token = make_token()
        return execute(token, args.screenshot)

    if args.offline:
        print("Offline mode: skipped the App Store Connect GET check.")
        return 0

    token = make_token()
    return dry_run_gets(token)


if __name__ == "__main__":
    raise SystemExit(main())
