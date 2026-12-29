#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  echo "Usage: deploy.sh --zip PATH --checksum PATH --document-root PATH --release-version VERSION --commit-sha SHA --build-id ID" >&2
}

ZIP_PATH=""
CHECKSUM_PATH=""
DOCUMENT_ROOT="/var/www/printdesk"
RELEASE_VERSION=""
COMMIT_SHA=""
BUILD_ID=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --zip) ZIP_PATH=${2:?}; shift 2 ;;
    --checksum) CHECKSUM_PATH=${2:?}; shift 2 ;;
    --document-root) DOCUMENT_ROOT=${2:?}; shift 2 ;;
    --release-version) RELEASE_VERSION=${2:?}; shift 2 ;;
    --commit-sha) COMMIT_SHA=${2:?}; shift 2 ;;
    --build-id) BUILD_ID=${2:?}; shift 2 ;;
    *) usage; exit 64 ;;
  esac
done

[[ -f "$ZIP_PATH" ]] || { echo "ZIP artifact not found: $ZIP_PATH" >&2; exit 66; }
[[ -f "$CHECKSUM_PATH" ]] || { echo "Checksum file not found: $CHECKSUM_PATH" >&2; exit 66; }
[[ "$RELEASE_VERSION" =~ ^1\.[0-9]+\.[0-9]+$ ]] || { echo "Unsupported release version: $RELEASE_VERSION" >&2; exit 65; }
[[ "$COMMIT_SHA" =~ ^[0-9a-fA-F]{40}$ ]] || { echo "Commit SHA must contain 40 hexadecimal characters" >&2; exit 65; }
[[ "$BUILD_ID" =~ ^[0-9A-Za-z._-]+$ ]] || { echo "Invalid build ID" >&2; exit 65; }

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TMP_DIR=$(mktemp -d)
STARTED_AT=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
BASE_DIR=$(dirname "$DOCUMENT_ROOT")
RELEASES_DIR="$BASE_DIR/printdesk-releases"
METADATA_DIR="$BASE_DIR/printdesk-metadata"
LOCK_DIR="$BASE_DIR/.printdesk-deploy.lock"
DEPLOY_LOG="$METADATA_DIR/deployments.log"
PREVIOUS_RELEASE=""
NEW_RELEASE_DIR=""

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT HUP INT TERM

mkdir -p "$RELEASES_DIR" "$METADATA_DIR"
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  echo "Another deployment is in progress" >&2
  exit 75
fi
trap 'cleanup; rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT HUP INT TERM

EXPECTED_CHECKSUM=$(awk '{print $1; exit}' "$CHECKSUM_PATH")
ACTUAL_CHECKSUM=$(sha256sum "$ZIP_PATH" | awk '{print $1}')
[[ -n "$EXPECTED_CHECKSUM" && "$EXPECTED_CHECKSUM" =~ ^[0-9a-fA-F]{64}$ ]] || { echo "Invalid checksum file" >&2; exit 65; }
[[ "$ACTUAL_CHECKSUM" == "${EXPECTED_CHECKSUM,,}" ]] || { echo "SHA-256 checksum mismatch" >&2; exit 65; }

python3 - "$ZIP_PATH" <<'PY'
import stat
import sys
import zipfile

expected = {"index.html", "styles.css", "logic.js", "app.js", "health.json", "version.json"}
with zipfile.ZipFile(sys.argv[1]) as archive:
    entries = archive.infolist()
    names = [entry.filename for entry in entries]
    if len(names) != len(set(names)) or set(names) != expected:
        raise SystemExit("ZIP must contain exactly the six expected site files")
    for entry in entries:
        mode = entry.external_attr >> 16
        if entry.is_dir() or (mode and not stat.S_ISREG(mode)):
            raise SystemExit("ZIP contains a non-regular file")
        if entry.filename.startswith(("/", "\\")) or "\\" in entry.filename:
            raise SystemExit("Unsafe ZIP archive path detected")
        if any(part in {"", ".", ".."} for part in entry.filename.split("/")):
            raise SystemExit("Unsafe ZIP archive path detected")
PY
unzip -q "$ZIP_PATH" -d "$TMP_DIR"

bash "$SCRIPT_DIR/verify-release.sh" --directory "$TMP_DIR" --release-version "$RELEASE_VERSION" --commit-sha "$COMMIT_SHA"

STAMP=$(date -u +'%Y%m%d%H%M%S')
NEW_RELEASE_DIR="$RELEASES_DIR/${RELEASE_VERSION}-${COMMIT_SHA:0:12}-${BUILD_ID}-${STAMP}"
mkdir -p "$NEW_RELEASE_DIR"
cp -a "$TMP_DIR/." "$NEW_RELEASE_DIR/"

FIRST_DEPLOYMENT=false
if [[ -L "$DOCUMENT_ROOT" ]]; then
  PREVIOUS_RELEASE=$(readlink -f "$DOCUMENT_ROOT")
elif [[ -d "$DOCUMENT_ROOT" ]]; then
  PREVIOUS_RELEASE=$(mktemp -d "$BASE_DIR/printdesk-first-deployment.XXXXXX")
  cp -a "$DOCUMENT_ROOT/." "$PREVIOUS_RELEASE/"
  FIRST_DEPLOYMENT=true
else
  PREVIOUS_RELEASE=""
fi

SWITCH_LINK="$BASE_DIR/.printdesk-current.next"
ln -s "$NEW_RELEASE_DIR" "$SWITCH_LINK"
if [[ "$FIRST_DEPLOYMENT" == true && -d "$DOCUMENT_ROOT" && ! -L "$DOCUMENT_ROOT" ]]; then
  rm -rf "$DOCUMENT_ROOT"
fi
mv -Tf "$SWITCH_LINK" "$DOCUMENT_ROOT"

SWITCH_STATUS=succeeded
ROLLBACK_STATUS=not-required
ROLLBACK_REASON=none
LIVE_BASE_URL=${PRINTDESK_LIVE_BASE_URL:-http://127.0.0.1}
if ! bash "$SCRIPT_DIR/verify-release.sh" --live --base-url "$LIVE_BASE_URL" \
  --release-version "$RELEASE_VERSION" --commit-sha "$COMMIT_SHA"; then
  SWITCH_STATUS=failed
  ROLLBACK_STATUS=failed
  ROLLBACK_REASON=post-switch-verification-failed
  if [[ -n "$PREVIOUS_RELEASE" ]]; then
    RESTORE_LINK="$BASE_DIR/.printdesk-restore.next"
    ln -s "$PREVIOUS_RELEASE" "$RESTORE_LINK"
    mv -Tf "$RESTORE_LINK" "$DOCUMENT_ROOT"
    if bash "$SCRIPT_DIR/verify-release.sh" --live --base-url "$LIVE_BASE_URL"; then
      ROLLBACK_STATUS=restored-and-verified
    else
      ROLLBACK_REASON=previous-release-verification-failed
    fi
  else
    rm -f "$DOCUMENT_ROOT"
    ROLLBACK_STATUS=removed-unverified-first-release
  fi
fi

COMPLETED_AT=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
{
  echo "started_at=$STARTED_AT"
  echo "completed_at=$COMPLETED_AT"
  echo "build_id=$BUILD_ID"
  echo "commit_sha=$COMMIT_SHA"
  echo "release_version=$RELEASE_VERSION"
  echo "checksum=$ACTUAL_CHECKSUM"
  echo "previous_release=$PREVIOUS_RELEASE"
  echo "current_release=$NEW_RELEASE_DIR"
  echo "status=$SWITCH_STATUS"
  echo "rollback_status=$ROLLBACK_STATUS"
  echo "rollback_reason=$ROLLBACK_REASON"
} >> "$DEPLOY_LOG"

[[ "$SWITCH_STATUS" == succeeded ]] || exit 1
echo "PrintDesk $RELEASE_VERSION deployed as $NEW_RELEASE_DIR"
