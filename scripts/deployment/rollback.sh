#!/usr/bin/env bash
set -Eeuo pipefail

DOCUMENT_ROOT=${1:-/var/www/printdesk}
PREVIOUS_RELEASE=${2:-}

[[ -n "$PREVIOUS_RELEASE" ]] || { echo "Previous release is required" >&2; exit 64; }
[[ -d "$PREVIOUS_RELEASE" ]] || { echo "Previous release directory not found" >&2; exit 66; }

BASE_DIR=$(dirname "$DOCUMENT_ROOT")
RELEASES_DIR="$BASE_DIR/printdesk-releases"
[[ -L "$DOCUMENT_ROOT" ]] || { echo "Document root is not an active release symlink" >&2; exit 65; }

CURRENT_RELEASE=$(readlink -f "$DOCUMENT_ROOT")
PREVIOUS_RELEASE=$(readlink -f "$PREVIOUS_RELEASE")
[[ "$PREVIOUS_RELEASE" == "$RELEASES_DIR/"* ]] || {
  echo "Previous release must be inside $RELEASES_DIR" >&2
  exit 65
}
[[ "$PREVIOUS_RELEASE" != "$CURRENT_RELEASE" ]] || {
  echo "Previous release is already active" >&2
  exit 65
}

ROLLBACK_LINK="$BASE_DIR/.printdesk-rollback.next"
RESTORE_LINK="$BASE_DIR/.printdesk-rollback-restore.next"
trap 'rm -f "$ROLLBACK_LINK" "$RESTORE_LINK"' EXIT HUP INT TERM

ln -s "$PREVIOUS_RELEASE" "$ROLLBACK_LINK"
mv -Tf "$ROLLBACK_LINK" "$DOCUMENT_ROOT"

LIVE_BASE_URL=${PRINTDESK_LIVE_BASE_URL:-http://127.0.0.1}
for path in / /health.json /version.json; do
  code=$(curl --fail --silent --show-error --max-time 5 --output /dev/null --write-out '%{http_code}' "$LIVE_BASE_URL$path" || true)
  if [[ "$code" != "200" ]]; then
    ln -s "$CURRENT_RELEASE" "$RESTORE_LINK"
    mv -Tf "$RESTORE_LINK" "$DOCUMENT_ROOT"
    echo "Rollback verification failed: $path returned $code; restored the active release" >&2
    exit 1
  fi
done

echo "Rolled back to $PREVIOUS_RELEASE"
