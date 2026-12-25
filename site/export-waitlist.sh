#!/usr/bin/env bash
# Export BrightDoor website waitlist emails from Cloudflare KV (free plan).
#
# Usage:
#   /workspace/brightdoor-marketing/export-waitlist.sh
#   /workspace/brightdoor-marketing/export-waitlist.sh /tmp/waitlist.csv
#
# Needs a Cloudflare API token with KV read access. By default this script
# reads /home/box/.secrets/cloudflare_api_token, or CLOUDFLARE_API_TOKEN if
# that variable is already set. It never prints the token.
set -euo pipefail

ACCOUNT_ID="5db12955eedfb68e141183bab271442a"
NAMESPACE_ID="32499e110c914d9688ab941110862901"
OUT="${1:-/workspace/brightdoor-marketing/waitlist.csv}"

if [[ -z "${CLOUDFLARE_API_TOKEN:-}" ]]; then
  TOKEN_FILE="${CLOUDFLARE_API_TOKEN_FILE:-/home/box/.secrets/cloudflare_api_token}"
  if [[ ! -f "$TOKEN_FILE" ]]; then
    echo "No Cloudflare API token found. Set CLOUDFLARE_API_TOKEN or place the token in $TOKEN_FILE." >&2
    exit 1
  fi
  CLOUDFLARE_API_TOKEN="$(cat "$TOKEN_FILE")"
  export CLOUDFLARE_API_TOKEN
fi

python3 - "$ACCOUNT_ID" "$NAMESPACE_ID" "$OUT" << 'PY'
import csv
import json
import os
import sys
import urllib.parse
import urllib.request

account_id, namespace_id, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
token = os.environ["CLOUDFLARE_API_TOKEN"]
base = f"https://api.cloudflare.com/client/v4/accounts/{account_id}/storage/kv/namespaces/{namespace_id}"

def api(url):
    req = urllib.request.Request(url, headers={"Authorization": f"Bearer {token}", "Accept": "application/json"})
    with urllib.request.urlopen(req) as resp:
        data = json.load(resp)
    if not data.get("success"):
        raise SystemExit(f"Cloudflare API error: {data}")
    return data

def get_value(key):
    quoted = urllib.parse.quote(key, safe="")
    req = urllib.request.Request(
        f"{base}/values/{quoted}",
        headers={"Authorization": f"Bearer {token}"},
    )
    with urllib.request.urlopen(req) as resp:
        return resp.read().decode("utf-8")

rows = []
cursor = None
while True:
    query = {"prefix": "email:", "limit": "1000"}
    if cursor:
        query["cursor"] = cursor
    data = api(base + "/keys?" + urllib.parse.urlencode(query))
    for item in data.get("result") or []:
        key = item["name"]
        raw = get_value(key)
        try:
            rec = json.loads(raw)
            email = rec.get("email") or key.split(":", 1)[-1]
            created = rec.get("createdAt") or ""
            source = rec.get("source") or ""
            if source == "brightdoorapp.com":
                source = "website"
            via = rec.get("sourceVia") or ""
            tag = rec.get("sourceTag") or ""
            referrer = rec.get("referrer") or ""
            beta = rec.get("betaEmail") or ""
        except json.JSONDecodeError:
            email = key.split(":", 1)[-1]
            created = raw
            source = "website"
            via = tag = referrer = beta = ""
        rows.append((email, created, source, via, tag, referrer, beta))
    cursor = (data.get("result_info") or {}).get("cursor")
    if not cursor:
        break

rows.sort(key=lambda r: (r[1], r[0]))
os.makedirs(os.path.dirname(os.path.abspath(out_path)) or ".", exist_ok=True)
with open(out_path, "w", newline="", encoding="utf-8") as fh:
    writer = csv.writer(fh)
    writer.writerow(["email", "created_at", "source", "source_via", "source_tag", "referrer", "beta_email"])
    writer.writerows(rows)

print(f"Wrote {len(rows)} sign-up(s) to {out_path}")
PY
