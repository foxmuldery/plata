#!/usr/bin/env bash
set -euo pipefail

# Pull recent anonymous PLATA diagnostic reports from Cloudflare Workers (plata-diagnostics).
# Usage:
#   bash scripts/pull_diagnostics.sh              # list latest 15 reports
#   bash scripts/pull_diagnostics.sh <reportId>   # print full 10-launch TXT report

TOKEN_FILE="$HOME/.plata_diagnostics_token"
if [ ! -f "$TOKEN_FILE" ]; then
  echo "Missing $TOKEN_FILE" >&2
  exit 1
fi
TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"
BASE="https://plata-diag.foxlaoy.com"

if [ $# -ge 1 ]; then
  curl --http1.1 -fsSL -H "Authorization: Bearer $TOKEN" "$BASE/v1/reports/$1"
else
  curl --http1.1 -fsSL -H "Authorization: Bearer $TOKEN" "$BASE/v1/reports?limit=15" | python3 -m json.tool
fi
