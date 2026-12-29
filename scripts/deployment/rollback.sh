#!/usr/bin/env bash
set -Eeuo pipefail

DOCUMENT_ROOT=${1:-/var/www/printdesk}
CURRENT_LINK="$DOCUMENT_ROOT/current"
PREVIOUS_RELEASE=${2:-}

[[ -n "$PREVIOUS_RELEASE" ]] || { echo "Previous release is required" >&2; exit 64; }
[[ -d "$PREVIOUS_RELEASE" ]] || { echo "Previous release directory not found" >&2; exit 66; }

ln -sfn "$PREVIOUS_RELEASE" "$CURRENT_LINK"
LIVE_BASE_URL=${PRINTDESK_LIVE_BASE_URL:-http://127.0.0.1}
for path in / /health.json /version.json; do
  code=$(curl --fail --silent --show-error --max-time 5 --output /dev/null --write-out '%{http_code}' "$LIVE_BASE_URL$path" || true)
  [[ "$code" == "200" ]] || { echo "Rollback verification failed: $path returned $code" >&2; exit 1; }
done

echo "Rolled back to $PREVIOUS_RELEASE"
