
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

# Parse deployment arguments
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

# Validate deployment arguments
[[ -f "$ZIP_PATH" ]] || {
  echo "ZIP artifact not found: $ZIP_PATH" >&2
  exit 66
}

[[ -f "$CHECKSUM_PATH" ]] || {
  echo "Checksum file not found: $CHECKSUM_PATH" >&2
  exit 66
}

[[ "$RELEASE_VERSION" =~ ^[12]\.[0-9]+\.[0-9]+$ ]] || {
  echo "Unsupported release version: $RELEASE_VERSION" >&2
  exit 65
}

[[ "$COMMIT_SHA" =~ ^[0-9a-fA-F]{40}$ ]] || {
  echo "Commit SHA must contain 40 hexadecimal characters" >&2
  exit 65
}

[[ "$BUILD_ID" =~ ^[0-9A-Za-z._-]+$ ]] || {
  echo "Invalid build ID" >&2
  exit 65
}

# Initialize deployment paths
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

trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

echo "[INFO] Starting PrintDesk deployment"

# Prepare deployment directories
mkdir -p "$RELEASES_DIR" "$METADATA_DIR"

# Prevent concurrent deployments
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  echo "Another deployment is in progress" >&2
  exit 75
fi

trap 'cleanup; rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

# Verify artifact checksum
echo "[INFO] Verifying SHA-256 checksum"

EXPECTED_CHECKSUM=$(awk '{print $1; exit}' "$CHECKSUM_PATH")
ACTUAL_CHECKSUM=$(sha256sum "$ZIP_PATH" | awk '{print $1}')

[[ -n "$EXPECTED_CHECKSUM" && "$EXPECTED_CHECKSUM" =~ ^[0-9a-fA-F]{64}$ ]] || {
  echo "Invalid checksum file" >&2
  exit 65
}

[[ "$ACTUAL_CHECKSUM" == "${EXPECTED_CHECKSUM,,}" ]] || {
  echo "SHA-256 checksum mismatch" >&2
  exit 65
}

echo "[SUCCESS] SHA-256 checksum verified"

# Validate ZIP contents and reject unsafe entries
echo "[INFO] Validating ZIP archive"

python3 - "$ZIP_PATH" <<'PY'
import stat
import sys
import zipfile

expected = {
    "index.html",
    "styles.css",
    "logic.js",
    "app.js",
    "health.json",
    "version.json"
}

with zipfile.ZipFile(sys.argv[1]) as archive:
    entries = archive.infolist()
    names = [entry.filename for entry in entries]

    if len(names) != len(set(names)) or set(names) != expected:
        raise SystemExit(
            "ZIP must contain exactly the six expected site files"
        )

    for entry in entries:
        mode = entry.external_attr >> 16

        if entry.is_dir() or (mode and not stat.S_ISREG(mode)):
            raise SystemExit("ZIP contains a non-regular file")

        if entry.filename.startswith(("/", "\\")) or "\\" in entry.filename:
            raise SystemExit("Unsafe ZIP archive path detected")

        if any(
            part in {"", ".", ".."}
            for part in entry.filename.split("/")
        ):
            raise SystemExit("Unsafe ZIP archive path detected")
PY

echo "[SUCCESS] ZIP archive validation passed"

# Extract release into a secure temporary directory
echo "[INFO] Extracting release ZIP"

unzip -q "$ZIP_PATH" -d "$TMP_DIR"

# Verify extracted files and release metadata
echo "[INFO] Verifying extracted release"

bash "$SCRIPT_DIR/verify-release.sh" \
  --directory "$TMP_DIR" \
  --release-version "$RELEASE_VERSION" \
  --commit-sha "$COMMIT_SHA"

echo "[SUCCESS] Extracted release verification passed"

# Create version-specific release directory
STAMP=$(date -u +'%Y%m%d%H%M%S')

NEW_RELEASE_DIR="$RELEASES_DIR/${RELEASE_VERSION}-${COMMIT_SHA:0:12}-${BUILD_ID}-${STAMP}"

mkdir -p "$NEW_RELEASE_DIR"

cp -a "$TMP_DIR/." "$NEW_RELEASE_DIR/"

# ==========================================================
# FIX: Ensure Nginx can access the newly deployed release.
#
# mktemp creates directories with permission 700.
# cp -a preserves these permissions.
# Nginx runs as www-data and requires directory traversal
# and read access to the static website files.
# ==========================================================

echo "[INFO] Configuring release directory permissions"

find "$NEW_RELEASE_DIR" -type d -exec chmod 755 {} +
find "$NEW_RELEASE_DIR" -type f -exec chmod 644 {} +

echo "[SUCCESS] Release directory and file permissions configured"

# Identify previous release for rollback
FIRST_DEPLOYMENT=false

if [[ -L "$DOCUMENT_ROOT" ]]; then

  PREVIOUS_RELEASE=$(readlink -f "$DOCUMENT_ROOT")

elif [[ -d "$DOCUMENT_ROOT" ]]; then

  echo "[INFO] Backing up existing starter website"

  PREVIOUS_RELEASE=$(mktemp -d "$BASE_DIR/printdesk-first-deployment.XXXXXX")

  cp -a "$DOCUMENT_ROOT/." "$PREVIOUS_RELEASE/"

  # Ensure the original website remains accessible on rollback
  chmod 755 "$PREVIOUS_RELEASE"

  FIRST_DEPLOYMENT=true

else

  PREVIOUS_RELEASE=""

fi

echo "[INFO] Previous release: ${PREVIOUS_RELEASE:-none}"
echo "[INFO] New release: $NEW_RELEASE_DIR"

# Activate new release using symbolic link
echo "[INFO] Activating new release"

SWITCH_LINK="$BASE_DIR/.printdesk-current.next"

ln -s "$NEW_RELEASE_DIR" "$SWITCH_LINK"

if [[ "$FIRST_DEPLOYMENT" == true && -d "$DOCUMENT_ROOT" && ! -L "$DOCUMENT_ROOT" ]]; then
  rm -rf "$DOCUMENT_ROOT"
fi

mv -Tf "$SWITCH_LINK" "$DOCUMENT_ROOT"

echo "[SUCCESS] New release activated"

# Initialize deployment status
SWITCH_STATUS=succeeded
ROLLBACK_STATUS=not-required
ROLLBACK_REASON=none

LIVE_BASE_URL=${PRINTDESK_LIVE_BASE_URL:-http://127.0.0.1}

# Verify live website after activation
echo "[INFO] Performing live HTTP verification"

if ! bash "$SCRIPT_DIR/verify-release.sh" \
  --live \
  --base-url "$LIVE_BASE_URL" \
  --release-version "$RELEASE_VERSION" \
  --commit-sha "$COMMIT_SHA"; then

  echo "[ERROR] Live verification failed" >&2
  echo "[INFO] Starting automatic rollback"

  SWITCH_STATUS=failed
  ROLLBACK_STATUS=failed
  ROLLBACK_REASON=post-switch-verification-failed

  if [[ -n "$PREVIOUS_RELEASE" ]]; then

    RESTORE_LINK="$BASE_DIR/.printdesk-restore.next"

    ln -s "$PREVIOUS_RELEASE" "$RESTORE_LINK"

    mv -Tf "$RESTORE_LINK" "$DOCUMENT_ROOT"

    if bash "$SCRIPT_DIR/verify-release.sh" \
      --live \
      --base-url "$LIVE_BASE_URL"; then

      ROLLBACK_STATUS=restored-and-verified

      echo "[SUCCESS] Previous release restored and verified"

    else

      ROLLBACK_REASON=previous-release-verification-failed

      echo "[ERROR] Previous release verification failed" >&2

    fi

  else

    rm -f "$DOCUMENT_ROOT"

    ROLLBACK_STATUS=removed-unverified-first-release

    echo "[INFO] Unverified first release removed"

  fi

else

  echo "[SUCCESS] Live HTTP verification passed"

fi

# Identify the actual active release after deployment or rollback
ACTIVE_RELEASE=""

if [[ -L "$DOCUMENT_ROOT" ]]; then
  ACTIVE_RELEASE=$(readlink -f "$DOCUMENT_ROOT" || true)
elif [[ -d "$DOCUMENT_ROOT" ]]; then
  ACTIVE_RELEASE="$DOCUMENT_ROOT"
fi

# Record deployment history
COMPLETED_AT=$(date -u +'%Y-%m-%dT%H:%M:%SZ')

{
  echo "started_at=$STARTED_AT"
  echo "completed_at=$COMPLETED_AT"
  echo "build_id=$BUILD_ID"
  echo "commit_sha=$COMMIT_SHA"
  echo "release_version=$RELEASE_VERSION"
  echo "checksum=$ACTUAL_CHECKSUM"
  echo "previous_release=$PREVIOUS_RELEASE"
  echo "attempted_release=$NEW_RELEASE_DIR"
  echo "current_release=$ACTIVE_RELEASE"
  echo "status=$SWITCH_STATUS"
  echo "rollback_status=$ROLLBACK_STATUS"
  echo "rollback_reason=$ROLLBACK_REASON"
  echo "----------------------------------------"
} >> "$DEPLOY_LOG"

# Return failure if deployment verification failed
if [[ "$SWITCH_STATUS" != succeeded ]]; then
  echo "[ERROR] Deployment failed. Rollback status: $ROLLBACK_STATUS" >&2
  exit 1
fi

echo "[SUCCESS] PrintDesk deployment completed"
echo "PrintDesk $RELEASE_VERSION deployed as $NEW_RELEASE_DIR"
