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
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

API_ROOT = "https://api.appstoreconnect.apple.com"
APP_ID = "6828502011"
BUNDLE_ID = "com.erdahl.familyhub"
DEFAULT_KEY_ID = "86FXRM8Y3L"
DEFAULT_ISSUER_ID = "189a1194-4441-46cc-96c2-e95964a8e329"

GROUP_REFERENCE_NAME = "BrightDoor"
YEARLY_ID = "com.erdahl.familyhub.premium.yearly"
MONTHLY_ID = "com.erdahl.familyhub.premium.monthly"
LIFETIME_ID = "com.erdahl.familyhub.premium.lifetime"
BASE_TERRITORY = "USA"
PLAN_TYPE = "UPFRONT"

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


def money(value: object) -> Decimal:
    try:
        return Decimal(str(value).replace(",", "").strip())
    except (InvalidOperation, AttributeError) as err:
        raise ValueError(f"Not a price: {value!r}") from err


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


def request(
    method: str,
    path: str,
    token: str,
    body: dict | None = None,
    retries: int = 6,
) -> tuple[int, object]:
    import urllib.error
    import urllib.request

    url = path if path.startswith("https://") else API_ROOT + path
    data = None if body is None else json.dumps(body).encode()
    last_error: str | None = None
    for attempt in range(retries):
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", f"Bearer {token}")
        req.add_header("Accept", "application/json")
        if body is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=60) as response:
                raw = response.read()
                status = response.status
                break
        except urllib.error.HTTPError as err:
            raw = err.read()
            status = err.code
            if status == 429 and attempt < retries - 1:
                wait = err.headers.get("Retry-After") if err.headers else None
                try:
                    delay = int(wait) if wait else 2 ** attempt
                except ValueError:
                    delay = 2 ** attempt
                time.sleep(min(max(delay, 1), 30))
                continue
            break
        except urllib.error.URLError as err:
            last_error = str(err.reason)
            if attempt < retries - 1:
                time.sleep(min(2 ** attempt, 15))
                continue
            die(f"Could not reach App Store Connect ({err.reason}).")
    else:
        die(f"Could not reach App Store Connect ({last_error or 'unknown error'}).")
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


def error_is_agreement_block(status: int, payload: object) -> bool:
    if status not in (403, 409):
        return False
    text = json.dumps(payload).lower() if isinstance(payload, dict) else str(payload).lower()
    needles = (
        "required_agreements",
        "required agreements",
        "agreement is missing",
        "agreement has expired",
        "paid applications agreement",
        "paid apps agreement",
        "contract_not_valid",
        "contracts to perform",
    )
    return any(needle in text for needle in needles)


def created_id(payload: object) -> str:
    if isinstance(payload, dict) and isinstance(payload.get("data"), dict):
        return str(payload["data"].get("id") or "")
    return ""


def attrs(record: object) -> dict[str, Any]:
    if isinstance(record, dict) and isinstance(record.get("attributes"), dict):
        return record["attributes"]
    return {}


def relationship_id(record: object, name: str) -> str:
    if not isinstance(record, dict):
        return ""
    rels = record.get("relationships") or {}
    if not isinstance(rels, dict):
        return ""
    rel = rels.get(name) or {}
    if not isinstance(rel, dict):
        return ""
    data = rel.get("data")
    if isinstance(data, dict):
        return str(data.get("id") or "")
    return ""


def included_by_type(payload: object, typ: str) -> list[dict]:
    if not isinstance(payload, dict):
        return []
    items = payload.get("included") or []
    return [item for item in items if isinstance(item, dict) and item.get("type") == typ]


def get_all(path: str, token: str) -> tuple[int, list[dict], dict]:
    records: list[dict] = []
    last_payload: dict = {}
    next_path: str | None = path
    last_status = 0
    while next_path:
        last_status, payload = request("GET", next_path, token)
        if not isinstance(payload, dict):
            return last_status, records, {}
        last_payload = payload
        if last_status != 200:
            return last_status, records, last_payload
        data = payload.get("data")
        if isinstance(data, list):
            records.extend(item for item in data if isinstance(item, dict))
        elif isinstance(data, dict):
            records.append(data)
        nxt = (payload.get("links") or {}).get("next") if isinstance(payload.get("links"), dict) else None
        if not nxt or nxt == next_path:
            next_path = None
        elif str(nxt).startswith("https://"):
            parsed = urlparse(str(nxt))
            next_path = parsed.path + (f"?{parsed.query}" if parsed.query else "")
        else:
            next_path = str(nxt)
    return last_status, records, last_payload


def require(status: int, payload: object, expected: set[int], action: str) -> object:
    if error_is_agreement_block(status, payload):
        die(
            f"{action} was blocked because a required Apple agreement is missing or "
            f"not yet active ({summarize(status, payload)}). Check Business → Agreements "
            "in App Store Connect. Nothing further was attempted."
        )
    if status not in expected:
        die(f"{action} failed: {summarize(status, payload)}")
    return payload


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


def check_paid_apps_access(token: str) -> None:
    """Best-effort check. The public API has no Paid Apps agreement resource."""
    print("Checking whether paid-app creation appears to be unblocked:\n")
    status, payload = request("GET", "/v1/agreements", token)
    print("  GET /v1/agreements:", summarize(status, payload))
    if error_is_agreement_block(status, payload):
        die(
            "App Store Connect reports a required agreement is missing or expired. "
            "Open Business → Agreements and make sure Paid Apps is Active before creating products."
        )
    if status == 200 and isinstance(payload, dict):
        records = payload.get("data") if isinstance(payload.get("data"), list) else []
        for record in records:
            info = attrs(record)
            typ = info.get("agreementType") or info.get("type") or record.get("type")
            state = info.get("status") or info.get("state") or info.get("agreementState")
            print(f"    agreement type={typ} status={state}")

    # Finance/sales endpoints require Paid Apps to be in effect. A dummy vendor
    # number should produce a parameter error, not an agreement 403, if access is OK.
    sales_path = (
        "/v1/salesReports?filter[frequency]=DAILY&filter[reportDate]=2026-11-18"
        "&filter[reportSubType]=SUMMARY&filter[reportType]=SALES&filter[vendorNumber]=1234567"
    )
    # This endpoint wants application/a-gzip; use a raw call for the status only.
    import urllib.error
    import urllib.request

    req = urllib.request.Request(API_ROOT + sales_path, method="GET")
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Accept", "application/a-gzip")
    try:
        with urllib.request.urlopen(req, timeout=60) as response:
            sales_status = response.status
            sales_raw = response.read()[:500]
    except urllib.error.HTTPError as err:
        sales_status = err.code
        sales_raw = err.read()[:800]
    except urllib.error.URLError as err:
        die(f"Could not reach App Store Connect ({err.reason}).")
    sales_text = sales_raw.decode(errors="replace") if isinstance(sales_raw, (bytes, bytearray)) else str(sales_raw)
    try:
        sales_payload = json.loads(sales_text)
    except json.JSONDecodeError:
        sales_payload = {"raw": sales_text[:300]}
    print("  GET /v1/salesReports (dummy vendor):", summarize(sales_status, sales_payload))
    if error_is_agreement_block(sales_status, sales_payload):
        die(
            "Sales reports are blocked by a missing or inactive agreement. "
            "Paid Apps may not be Active yet. Nothing was created."
        )
    if sales_status == 400:
        print(
            "  Paid Apps does not appear to be blocking API access "
            "(sales reports rejected the dummy vendor number rather than an agreement)."
        )
    elif sales_status not in (200, 400, 404, 406):
        print(
            "  Could not conclusively read Paid Apps status from the public API. "
            "Creation will stop if Apple blocks the first POST."
        )
    print()


def dry_run_gets(token: str) -> int:
    check_paid_apps_access(token)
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
            info = attrs(group)
            print(f"    existing group id={group.get('id')} name={info.get('referenceName')}")
    status, payload = request(
        "GET", f"/v1/apps/{APP_ID}/inAppPurchasesV2?limit=50", token
    )
    print("  inAppPurchasesV2:", summarize(status, payload))
    items = payload.get("data") if isinstance(payload, dict) else []
    if isinstance(items, list) and items:
        for item in items:
            info = attrs(item)
            print(
                f"    existing IAP id={item.get('id')} "
                f"productId={info.get('productId')} type={info.get('inAppPurchaseType')} "
                f"state={info.get('state')}"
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


def list_groups(token: str) -> list[dict]:
    status, records, payload = get_all(
        f"/v1/apps/{APP_ID}/subscriptionGroups?limit=50", token
    )
    require(status, payload, {200}, "Listing subscription groups")
    return records


def list_group_subscriptions(group_id: str, token: str) -> list[dict]:
    status, records, payload = get_all(
        f"/v1/subscriptionGroups/{group_id}/subscriptions?limit=50", token
    )
    require(status, payload, {200}, f"Listing subscriptions in group {group_id}")
    return records


def list_iaps(token: str) -> list[dict]:
    status, records, payload = get_all(
        f"/v1/apps/{APP_ID}/inAppPurchasesV2?limit=50", token
    )
    require(status, payload, {200}, "Listing in-app purchases")
    return records


def list_territory_ids(token: str) -> list[str]:
    status, records, payload = get_all("/v1/territories?limit=200", token)
    require(status, payload, {200}, "Listing App Store territories")
    ids = [str(item.get("id")) for item in records if item.get("id")]
    if BASE_TERRITORY not in ids:
        die("Territory list from Apple did not include USA.")
    print(f"  {len(ids)} App Store territories.")
    return ids


def find_price_point(points: list[dict], usd: str, label: str) -> dict:
    target = money(usd)
    matches = [point for point in points if money(attrs(point).get("customerPrice", "0")) == target]
    if not matches:
        available = ", ".join(
            str(attrs(point).get("customerPrice")) for point in points[:30]
        )
        die(f"No US price point for {label} ${usd}. Sample customer prices: {available}")
    return matches[0]


def ensure_group(token: str, groups: list[dict]) -> str:
    for group in groups:
        if attrs(group).get("referenceName") == GROUP_REFERENCE_NAME and group.get("id"):
            print(f"  Reusing subscription group {GROUP_REFERENCE_NAME} id={group['id']}")
            return str(group["id"])
    body = {
        "data": {
            "type": "subscriptionGroups",
            "attributes": {"referenceName": GROUP_REFERENCE_NAME},
            "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}},
        }
    }
    status, payload = request("POST", "/v1/subscriptionGroups", token, body)
    require(status, payload, {201}, "Creating subscription group BrightDoor")
    group_id = created_id(payload)
    if not group_id:
        die("Apple created a subscription group but returned no id.")
    print(f"  Created subscription group {GROUP_REFERENCE_NAME} id={group_id}")
    return group_id


def ensure_group_localization(group_id: str, token: str) -> None:
    loc = PLAN["subscriptionGroup"]["localization"]
    status, records, payload = get_all(
        f"/v1/subscriptionGroups/{group_id}/subscriptionGroupLocalizations?limit=50",
        token,
    )
    require(status, payload, {200}, "Listing subscription group localizations")
    for record in records:
        if attrs(record).get("locale") == loc["locale"]:
            print(f"  Group localization {loc['locale']} already exists id={record.get('id')}")
            return
    body = {
        "data": {
            "type": "subscriptionGroupLocalizations",
            "attributes": {
                "locale": loc["locale"],
                "name": loc["name"],
                "customAppName": loc["customAppName"],
            },
            "relationships": {
                "subscriptionGroup": {
                    "data": {"type": "subscriptionGroups", "id": group_id}
                }
            },
        }
    }
    status, payload = request("POST", "/v1/subscriptionGroupLocalizations", token, body)
    require(status, payload, {201}, "Creating subscription group localization")
    print(f"  Created group localization {loc['locale']} id={created_id(payload)}")


def ensure_subscription(plan: dict, group_id: str, existing: list[dict], token: str) -> str:
    product_id = plan["productId"]
    for record in existing:
        if attrs(record).get("productId") == product_id and record.get("id"):
            print(f"  Reusing subscription {product_id} id={record['id']}")
            return str(record["id"])
    body = {
        "data": {
            "type": "subscriptions",
            "attributes": {
                "name": plan["name"],
                "productId": product_id,
                "subscriptionPeriod": plan["subscriptionPeriod"],
                "familySharable": bool(plan["familySharable"]),
                "groupLevel": plan["groupLevel"],
                "reviewNote": PLAN["reviewNote"],
            },
            "relationships": {
                "group": {"data": {"type": "subscriptionGroups", "id": group_id}}
            },
        }
    }
    status, payload = request("POST", "/v1/subscriptions", token, body)
    require(status, payload, {201}, f"Creating subscription {product_id}")
    sub_id = created_id(payload)
    if not sub_id:
        die(f"Apple created {product_id} but returned no id.")
    print(f"  Created subscription {product_id} id={sub_id}")
    return sub_id


def ensure_subscription_localization(sub_id: str, plan: dict, token: str) -> None:
    loc = plan["localization"]
    status, records, payload = get_all(
        f"/v1/subscriptions/{sub_id}/subscriptionLocalizations?limit=50", token
    )
    require(status, payload, {200}, f"Listing localizations for {plan['productId']}")
    for record in records:
        if attrs(record).get("locale") == loc["locale"]:
            print(f"  Localization {loc['locale']} already exists for {plan['productId']}")
            return
    body = {
        "data": {
            "type": "subscriptionLocalizations",
            "attributes": {
                "locale": loc["locale"],
                "name": loc["name"],
                "description": loc["description"],
            },
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": sub_id}}
            },
        }
    }
    status, payload = request("POST", "/v1/subscriptionLocalizations", token, body)
    require(status, payload, {201}, f"Creating localization for {plan['productId']}")
    print(f"  Created localization {loc['locale']} for {plan['productId']}")


def ensure_subscription_availability(sub_id: str, product_id: str, territories: list[str], token: str) -> None:
    territory_data = [{"type": "territories", "id": tid} for tid in territories]
    body = {
        "data": {
            "type": "subscriptionPlanAvailabilities",
            "attributes": {
                "planType": PLAN_TYPE,
                "availableInNewTerritories": True,
            },
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": sub_id}},
                "availableTerritories": {"data": territory_data},
            },
        }
    }
    status, payload = request("POST", "/v1/subscriptionPlanAvailabilities", token, body)
    if status in (201, 409):
        print(
            f"  Plan availability {PLAN_TYPE} for {product_id}: {summarize(status, payload)}"
        )
        return
    if status in (404, 400, 422):
        print(
            f"  subscriptionPlanAvailabilities not accepted ({summarize(status, payload)}); "
            "falling back to subscriptionAvailabilities."
        )
        fallback = {
            "data": {
                "type": "subscriptionAvailabilities",
                "attributes": {"availableInNewTerritories": True},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": sub_id}},
                    "availableTerritories": {"data": territory_data},
                },
            }
        }
        status, payload = request("POST", "/v1/subscriptionAvailabilities", token, fallback)
        require(
            status,
            payload,
            {201, 409},
            f"Setting territory availability for {product_id}",
        )
        print(f"  Territory availability for {product_id}: {summarize(status, payload)}")
        return
    require(status, payload, {201, 409}, f"Setting plan availability for {product_id}")


def list_us_price_points(sub_id: str, token: str) -> list[dict]:
    status, records, payload = get_all(
        f"/v1/subscriptions/{sub_id}/pricePoints?filter[territory]={BASE_TERRITORY}&limit=200",
        token,
    )
    require(status, payload, {200}, "Listing US subscription price points")
    return records


def list_equalized_points(base_point_id: str, token: str) -> list[dict]:
    adjusted = (
        f"/v1/subscriptionPricePoints/{base_point_id}/adjustedEqualizations"
        f"?filter[upfrontPricePointId]={base_point_id}&filter[planType]={PLAN_TYPE}"
        f"&include=territory&limit=200"
    )
    status, records, payload = get_all(adjusted, token)
    if status == 200 and records:
        return records
    if status not in (200, 404):
        print(f"  adjustedEqualizations: {summarize(status, payload)}")
    classic = (
        f"/v1/subscriptionPricePoints/{base_point_id}/equalizations"
        f"?include=territory&limit=200"
    )
    status, records, payload = get_all(classic, token)
    require(status, payload, {200}, "Listing equalized subscription price points")
    return records


def existing_priced_territories(sub_id: str, token: str) -> set[str]:
    status, payload = request(
        "GET",
        f"/v1/subscriptions/{sub_id}/prices?include=territory,subscriptionPricePoint&limit=200",
        token,
    )
    if status != 200 or not isinstance(payload, dict):
        return set()
    territories: set[str] = set()
    included_territories = {
        item.get("id"): item for item in included_by_type(payload, "territories")
    }
    data = payload.get("data") if isinstance(payload.get("data"), list) else []
    nxt = payload
    records = list(data)
    # Follow pagination via get_all for the prices themselves, then map territory from relationship.
    status, all_prices, _ = get_all(
        f"/v1/subscriptions/{sub_id}/prices?include=territory,subscriptionPricePoint&limit=200",
        token,
    )
    if status != 200:
        return set()
    for price in all_prices:
        tid = relationship_id(price, "territory")
        if tid:
            territories.add(tid)
    return territories


def territory_of_point(point: dict) -> str:
    tid = relationship_id(point, "territory")
    if tid:
        return tid
    # Some payloads embed the territory in the price point id JSON.
    return ""


def ensure_subscription_prices(sub_id: str, plan: dict, token: str) -> None:
    product_id = plan["productId"]
    points = list_us_price_points(sub_id, token)
    us_point = find_price_point(points, plan["priceUSD"], product_id)
    us_point_id = str(us_point.get("id") or "")
    if not us_point_id:
        die(f"US price point for {product_id} ${plan['priceUSD']} had no id.")
    print(
        f"  US price point for {product_id}: ${attrs(us_point).get('customerPrice')} "
        f"(proceeds ${attrs(us_point).get('proceeds')})"
    )

    already = existing_priced_territories(sub_id, token)
    targets: list[tuple[str, str]] = []
    if BASE_TERRITORY not in already:
        targets.append((BASE_TERRITORY, us_point_id))

    equalized = list_equalized_points(us_point_id, token)
    for point in equalized:
        point_id = str(point.get("id") or "")
        tid = territory_of_point(point)
        if not point_id or not tid or tid in already or tid == BASE_TERRITORY:
            continue
        targets.append((tid, point_id))

    if not targets:
        print(f"  Prices for {product_id} already set in {len(already)} territor(y/ies).")
        return

    created = 0
    for tid, point_id in targets:
        body = {
            "data": {
                "type": "subscriptionPrices",
                "attributes": {"startDate": None, "planType": PLAN_TYPE},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": sub_id}},
                    "subscriptionPricePoint": {
                        "data": {"type": "subscriptionPricePoints", "id": point_id}
                    },
                },
            }
        }
        status, payload = request("POST", "/v1/subscriptionPrices", token, body)
        if status in (201, 409):
            created += 1
            continue
        # Older API may reject planType.
        if status in (400, 409, 422) and "planType" in summarize(status, payload):
            body["data"]["attributes"] = {"startDate": None}
            status, payload = request("POST", "/v1/subscriptionPrices", token, body)
            if status in (201, 409):
                created += 1
                continue
        die(f"Setting {product_id} price in {tid} failed: {summarize(status, payload)}")
    print(
        f"  Set {created} subscription price(s) for {product_id} "
        f"(including equalized territories; already had {len(already)})."
    )


def ensure_introductory_offer(sub_id: str, plan: dict, territories: list[str], token: str) -> None:
    offer = plan.get("introductoryOffer")
    if not offer:
        return
    product_id = plan["productId"]
    status, records, payload = get_all(
        f"/v1/subscriptions/{sub_id}/introductoryOffers?limit=200", token
    )
    existing_territories: set[str] = set()
    have_global = False
    if status == 200:
        for record in records:
            info = attrs(record)
            if (
                info.get("offerMode") == offer["offerMode"]
                and info.get("duration") == offer["duration"]
                and info.get("numberOfPeriods") == offer["numberOfPeriods"]
            ):
                tid = relationship_id(record, "territory")
                if tid:
                    existing_territories.add(tid)
                else:
                    have_global = True
        if have_global or (territories and set(territories).issubset(existing_territories)):
            print(
                f"  Introductory offer already present for {product_id} "
                f"({len(existing_territories) or 'all'} territor(y/ies))"
            )
            return
    else:
        print(f"  Listing introductory offers: {summarize(status, payload)}")

    attributes = {
        "duration": offer["duration"],
        "offerMode": offer["offerMode"],
        "numberOfPeriods": offer["numberOfPeriods"],
        "startDate": None,
        "endDate": None,
    }
    body = {
        "data": {
            "type": "subscriptionIntroductoryOffers",
            "attributes": attributes,
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": sub_id}}
            },
        }
    }
    status, payload = request("POST", "/v1/subscriptionIntroductoryOffers", token, body)
    payload_text = json.dumps(payload).lower() if isinstance(payload, dict) else ""
    territory_required = status in (400, 409, 422) and "territory" in payload_text and "required" in payload_text
    if status == 201:
        print(f"  Created 14-day free trial for {product_id}: {summarize(status, payload)}")
        return
    if status == 409 and not territory_required:
        print(f"  Introductory offer already present for {product_id}: {summarize(status, payload)}")
        return
    print(
        f"  Global introductory offer was not accepted ({summarize(status, payload)}). "
        "Creating the free trial per territory."
    )
    missing = [tid for tid in territories if tid not in existing_territories]
    created = 0
    for tid in missing:
        per = {
            "data": {
                "type": "subscriptionIntroductoryOffers",
                "attributes": attributes,
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": sub_id}},
                    "territory": {"data": {"type": "territories", "id": tid}},
                },
            }
        }
        status, payload = request("POST", "/v1/subscriptionIntroductoryOffers", token, per)
        if status in (201, 409):
            created += 1
            continue
        die(
            f"Creating the 14-day trial for {product_id} in {tid} failed: "
            f"{summarize(status, payload)}"
        )
    print(f"  Created 14-day free trial for {product_id} in {created} territor(y/ies).")


def ensure_lifetime(existing: list[dict], territories: list[str], token: str) -> str:
    plan = PLAN["nonConsumable"]
    product_id = plan["productId"]
    iap_id = ""
    for record in existing:
        if attrs(record).get("productId") == product_id and record.get("id"):
            iap_id = str(record["id"])
            print(f"  Reusing lifetime IAP {product_id} id={iap_id}")
            break
    if not iap_id:
        body = {
            "data": {
                "type": "inAppPurchases",
                "attributes": {
                    "name": plan["name"],
                    "productId": product_id,
                    "inAppPurchaseType": "NON_CONSUMABLE",
                    "familySharable": bool(plan["familySharable"]),
                    "reviewNote": plan["reviewNote"],
                },
                "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}},
            }
        }
        status, payload = request("POST", "/v2/inAppPurchases", token, body)
        require(status, payload, {201}, f"Creating lifetime product {product_id}")
        iap_id = created_id(payload)
        if not iap_id:
            die(f"Apple created {product_id} but returned no id.")
        print(f"  Created lifetime IAP {product_id} id={iap_id}")

    status, records, payload = get_all(
        f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations?limit=50", token
    )
    if status != 200:
        # Some accounts still expose localizations on the v1 resource path.
        status, records, payload = get_all(
            f"/v1/inAppPurchaseLocalizations?filter[inAppPurchaseV2]={iap_id}&limit=50",
            token,
        )
    have_loc = status == 200 and any(
        attrs(record).get("locale") == plan["localization"]["locale"] for record in records
    )
    if have_loc:
        print(f"  Lifetime localization already exists for {product_id}")
    else:
        loc_body = {
            "data": {
                "type": "inAppPurchaseLocalizations",
                "attributes": {
                    "locale": plan["localization"]["locale"],
                    "name": plan["localization"]["name"],
                    "description": plan["localization"]["description"],
                },
                "relationships": {
                    "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}
                },
            }
        }
        status, payload = request("POST", "/v1/inAppPurchaseLocalizations", token, loc_body)
        require(status, payload, {201}, "Creating lifetime localization")
        print(f"  Created lifetime localization {plan['localization']['locale']}")

    avail_body = {
        "data": {
            "type": "inAppPurchaseAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                "availableTerritories": {
                    "data": [{"type": "territories", "id": tid} for tid in territories]
                },
            },
        }
    }
    status, payload = request("POST", "/v1/inAppPurchaseAvailabilities", token, avail_body)
    if status not in (201, 409):
        print(f"  Lifetime availability: {summarize(status, payload)}")
        if status not in (400, 404, 422):
            require(status, payload, {201, 409}, "Setting lifetime territory availability")
    else:
        print(f"  Lifetime availability: {summarize(status, payload)}")

    status, payload = request(
        "GET",
        f"/v1/inAppPurchasePriceSchedules/{iap_id}/manualPrices"
        f"?filter[territory]={BASE_TERRITORY}&include=inAppPurchasePricePoint&limit=10",
        token,
    )
    if status == 200 and isinstance(payload, dict):
        current_points = included_by_type(payload, "inAppPurchasePricePoints")
        if any(
            money(attrs(point).get("customerPrice", "0")) == money(plan["priceUSD"])
            for point in current_points
        ):
            print(f"  Lifetime US ${plan['priceUSD']} price already set.")
            return iap_id

    status, points, payload = get_all(
        f"/v2/inAppPurchases/{iap_id}/pricePoints?filter[territory]={BASE_TERRITORY}&limit=200",
        token,
    )
    require(status, payload, {200}, "Listing US lifetime price points")
    us_point = find_price_point(points, plan["priceUSD"], product_id)
    us_point_id = str(us_point.get("id") or "")
    print(
        f"  US price point for {product_id}: ${attrs(us_point).get('customerPrice')} "
        f"(proceeds ${attrs(us_point).get('proceeds')})"
    )
    price_body = {
        "data": {
            "type": "inAppPurchasePriceSchedules",
            "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                "baseTerritory": {"data": {"type": "territories", "id": BASE_TERRITORY}},
                "manualPrices": {
                    "data": [{"type": "inAppPurchasePrices", "id": "${price-usa}"}]
                },
            },
        },
        "included": [
            {
                "type": "inAppPurchasePrices",
                "id": "${price-usa}",
                "attributes": {"startDate": None},
                "relationships": {
                    "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}},
                    "inAppPurchasePricePoint": {
                        "data": {"type": "inAppPurchasePricePoints", "id": us_point_id}
                    },
                },
            }
        ],
    }
    status, payload = request("POST", "/v1/inAppPurchasePriceSchedules", token, price_body)
    require(status, payload, {201, 409}, "Setting lifetime US $119.99 price (auto-equalized)")
    print(f"  Lifetime price schedule: {summarize(status, payload)}")
    return iap_id


def verify(token: str) -> None:
    print("\nVerification:\n")
    groups = list_groups(token)
    group = next(
        (item for item in groups if attrs(item).get("referenceName") == GROUP_REFERENCE_NAME),
        None,
    )
    if not group:
        die("Verification failed: subscription group BrightDoor was not found.")
    group_id = str(group.get("id"))
    print(f"  Group {GROUP_REFERENCE_NAME} id={group_id}")
    status, locs, _ = get_all(
        f"/v1/subscriptionGroups/{group_id}/subscriptionGroupLocalizations?limit=50",
        token,
    )
    if status == 200:
        for loc in locs:
            info = attrs(loc)
            print(
                f"    localization {info.get('locale')} name={info.get('name')!r} "
                f"customAppName={info.get('customAppName')!r} state={info.get('state')}"
            )

    subs = list_group_subscriptions(group_id, token)
    wanted = {item["productId"]: item for item in PLAN["subscriptions"]}
    for sub in subs:
        info = attrs(sub)
        product_id = info.get("productId")
        print(
            f"  Subscription {product_id} id={sub.get('id')} "
            f"period={info.get('subscriptionPeriod')} level={info.get('groupLevel')} "
            f"familySharable={info.get('familySharable')} state={info.get('state')}"
        )
        sub_id = str(sub.get("id"))
        status, loc_records, _ = get_all(
            f"/v1/subscriptions/{sub_id}/subscriptionLocalizations?limit=50", token
        )
        if status == 200:
            for loc in loc_records:
                loc_info = attrs(loc)
                print(
                    f"    localization {loc_info.get('locale')} name={loc_info.get('name')!r} "
                    f"description={loc_info.get('description')!r} state={loc_info.get('state')}"
                )
        status, payload = request(
            "GET",
            f"/v1/subscriptions/{sub_id}/prices?filter[territory]={BASE_TERRITORY}"
            f"&include=subscriptionPricePoint,territory&limit=10",
            token,
        )
        if status == 200 and isinstance(payload, dict):
            points = included_by_type(payload, "subscriptionPricePoints")
            if points:
                print(
                    f"    US price ${attrs(points[0]).get('customerPrice')} "
                    f"(proceeds ${attrs(points[0]).get('proceeds')})"
                )
            status_all, all_prices, _ = get_all(
                f"/v1/subscriptions/{sub_id}/prices?include=territory&limit=200", token
            )
            if status_all == 200:
                print(f"    prices in {len(all_prices)} territor(y/ies)")
        status, offers, _ = get_all(
            f"/v1/subscriptions/{sub_id}/introductoryOffers?include=territory&limit=200",
            token,
        )
        if status == 200:
            if not offers:
                if wanted.get(product_id, {}).get("introductoryOffer"):
                    print("    introductory offer: MISSING")
                else:
                    print("    introductory offer: none (expected)")
            else:
                for offer in offers[:5]:
                    offer_info = attrs(offer)
                    print(
                        f"    introductory offer mode={offer_info.get('offerMode')} "
                        f"duration={offer_info.get('duration')} "
                        f"periods={offer_info.get('numberOfPeriods')} "
                        f"territory={relationship_id(offer, 'territory') or 'all'} "
                        f"state={offer_info.get('state')}"
                    )
                if len(offers) > 5:
                    print(f"    … {len(offers)} introductory offer record(s) total")
        status, shots, _ = get_all(
            f"/v1/subscriptions/{sub_id}/appStoreReviewScreenshot", token
        )
        # This relationship may be a single resource, not a collection.
        status, shot_payload = request(
            "GET", f"/v1/subscriptions/{sub_id}/appStoreReviewScreenshot", token
        )
        if status == 200 and created_id(shot_payload):
            print(f"    review screenshot: present id={created_id(shot_payload)}")
        else:
            print("    review screenshot: missing")

    found_ids = {attrs(sub).get("productId") for sub in subs}
    for product_id in wanted:
        if product_id not in found_ids:
            print(f"  MISSING subscription {product_id}")

    iaps = list_iaps(token)
    lifetime = next(
        (item for item in iaps if attrs(item).get("productId") == LIFETIME_ID),
        None,
    )
    if not lifetime:
        print(f"  MISSING lifetime product {LIFETIME_ID}")
        return
    info = attrs(lifetime)
    iap_id = str(lifetime.get("id"))
    print(
        f"  Lifetime {LIFETIME_ID} id={iap_id} type={info.get('inAppPurchaseType')} "
        f"familySharable={info.get('familySharable')} state={info.get('state')}"
    )
    status, locs, _ = get_all(
        f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations?limit=50", token
    )
    if status != 200:
        status, locs, _ = get_all(
            f"/v1/inAppPurchases/{iap_id}/inAppPurchaseLocalizations?limit=50", token
        )
    if status == 200:
        for loc in locs:
            loc_info = attrs(loc)
            print(
                f"    localization {loc_info.get('locale')} name={loc_info.get('name')!r} "
                f"description={loc_info.get('description')!r} state={loc_info.get('state')}"
            )
    status, payload = request(
        "GET",
        f"/v1/inAppPurchasePriceSchedules/{iap_id}/manualPrices"
        f"?filter[territory]={BASE_TERRITORY}&include=inAppPurchasePricePoint&limit=10",
        token,
    )
    if status == 200 and isinstance(payload, dict):
        points = included_by_type(payload, "inAppPurchasePricePoints")
        if points:
            print(
                f"    US price ${attrs(points[0]).get('customerPrice')} "
                f"(proceeds ${attrs(points[0]).get('proceeds')})"
            )
        else:
            data = payload.get("data") if isinstance(payload.get("data"), list) else []
            print(f"    US manual prices: {len(data)} record(s)")
    else:
        print(f"    price schedule: {summarize(status, payload)}")
    status, shot_payload = request(
        "GET", f"/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot", token
    )
    if status == 200 and created_id(shot_payload):
        print(f"    review screenshot: present id={created_id(shot_payload)}")
    else:
        print("    review screenshot: missing")


def execute(token: str, screenshot: Path | None) -> int:
    if screenshot is not None:
        print(
            f"Screenshot {screenshot} was provided, but this run will not upload review "
            "screenshots or submit products for review.\n"
        )
    check_paid_apps_access(token)
    print("Creating BrightDoor Premium products:\n")
    groups = list_groups(token)
    iaps = list_iaps(token)
    existing_subs: list[dict] = []
    for group in groups:
        existing_subs.extend(list_group_subscriptions(str(group.get("id")), token))
    existing_ids = {attrs(item).get("productId") for item in existing_subs} | {
        attrs(item).get("productId") for item in iaps
    }
    wanted = {YEARLY_ID, MONTHLY_ID, LIFETIME_ID}
    already = wanted & existing_ids
    if already:
        print(f"  Already present (will fill in any missing setup): {', '.join(sorted(already))}")

    territories = list_territory_ids(token)
    group_id = ensure_group(token, groups)
    ensure_group_localization(group_id, token)
    current_subs = list_group_subscriptions(group_id, token)

    for plan in PLAN["subscriptions"]:
        print(f"\n{plan['productId']}:")
        sub_id = ensure_subscription(plan, group_id, current_subs, token)
        ensure_subscription_localization(sub_id, plan, token)
        ensure_subscription_availability(sub_id, plan["productId"], territories, token)
        ensure_subscription_prices(sub_id, plan, token)
        ensure_introductory_offer(sub_id, plan, territories, token)

    print(f"\n{LIFETIME_ID}:")
    ensure_lifetime(iaps, territories, token)

    verify(token)
    print(
        "\nProducts were created or updated. They have not been submitted for review. "
        "A paywall screenshot is still required before Apple will review them."
    )
    return 0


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
