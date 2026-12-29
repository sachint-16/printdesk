#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
TMP_DIR=$(mktemp -d)
SERVER_PID=""
PORT=41873

cleanup() {
  if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT HUP INT TERM

cd "$REPO_ROOT"
COMMIT_SHA=1111111111111111111111111111111111111111

# Valid package, ZIP structure, and checksum.
GITHUB_SHA=$COMMIT_SHA GITHUB_RUN_ID=4242 RELEASE_VERSION=1.0.0 bash scripts/ci/package.sh "$TMP_DIR/package" >/dev/null
ZIP_FILE=$(find "$TMP_DIR/package" -name '*.zip' -print -quit)
CHECKSUM_FILE="$ZIP_FILE.sha256"
[[ -f "$ZIP_FILE" && -f "$CHECKSUM_FILE" ]] || exit 1
(cd "$TMP_DIR/package" && sha256sum -c "$(basename "$CHECKSUM_FILE")") >/dev/null
unzip -tq "$ZIP_FILE" >/dev/null

# Create an isolated document root and start a loopback HTTP fixture.
mkdir -p "$TMP_DIR/www/printdesk"
printf '<title>old</title>' > "$TMP_DIR/www/printdesk/index.html"
printf '{"status":"ok"}' > "$TMP_DIR/www/printdesk/health.json"
printf '{"version":"1.0.0","commit":"old"}' > "$TMP_DIR/www/printdesk/version.json"
cp -a scripts/deployment "$TMP_DIR/deployment"
python3 -m http.server "$PORT" --directory "$TMP_DIR/www/printdesk" >"$TMP_DIR/server.log" 2>&1 &
SERVER_PID=$!
sleep 0.3

PRINTDESK_LIVE_BASE_URL="http://127.0.0.1:$PORT" bash "$TMP_DIR/deployment/deploy.sh" \
  --zip "$ZIP_FILE" \
  --checksum "$CHECKSUM_FILE" \
  --document-root "$TMP_DIR/www/printdesk" \
  --release-version 1.0.0 \
  --commit-sha "$COMMIT_SHA" \
  --build-id 4242 >/dev/null

[[ -L "$TMP_DIR/www/printdesk" ]] || { echo 'Document root is not symlinked after deployment' >&2; exit 1; }
PREVIOUS=$(readlink -f "$TMP_DIR/www/printdesk")

# Invalid checksum must reject the release before switching.
printf '0000000000000000000000000000000000000000000000000000000000000000  bad.zip\n' > "$TMP_DIR/bad.sha256"
if bash "$TMP_DIR/deployment/deploy.sh" --zip "$ZIP_FILE" --checksum "$TMP_DIR/bad.sha256" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id bad >/dev/null 2>&1; then
  echo 'Invalid checksum was accepted' >&2
  exit 1
fi

# Missing application file must reject a staged release.
mkdir -p "$TMP_DIR/missing"
printf 'ok' > "$TMP_DIR/missing/health.json"
python3 - "$TMP_DIR/missing" "$TMP_DIR/missing.zip" <<'PY'
import os
import sys
import zipfile
source, archive = sys.argv[1:]
with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as handle:
    for root, dirs, files in os.walk(source):
        for name in files:
            path = os.path.join(root, name)
            handle.write(path, os.path.relpath(path, source))
PY
printf '%s  %s\n' "$(sha256sum "$TMP_DIR/missing.zip" | awk '{print $1}')" "missing.zip" > "$TMP_DIR/missing.zip.sha256"
if bash "$TMP_DIR/deployment/deploy.sh" --zip "$TMP_DIR/missing.zip" --checksum "$TMP_DIR/missing.zip.sha256" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id missing >/dev/null 2>&1; then
  echo 'Missing application file was accepted' >&2
  exit 1
fi

# Incorrect version metadata must reject a staged release.
mkdir -p "$TMP_DIR/wrongversion"
for file in index.html styles.css logic.js app.js health.json; do cp "$REPO_ROOT/site/$file" "$TMP_DIR/wrongversion/$file"; done
printf '{"version":"2.0.0","commit":"%s","buildId":"wrong","buildTimestamp":"local"}' "$COMMIT_SHA" > "$TMP_DIR/wrongversion/version.json"
python3 - "$TMP_DIR/wrongversion" "$TMP_DIR/wrongversion.zip" <<'PY'
import os
import sys
import zipfile
source, archive = sys.argv[1:]
with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as handle:
    for root, dirs, files in os.walk(source):
        for name in files:
            path = os.path.join(root, name)
            handle.write(path, os.path.relpath(path, source))
PY
printf '%s  %s\n' "$(sha256sum "$TMP_DIR/wrongversion.zip" | awk '{print $1}')" "wrongversion.zip" > "$TMP_DIR/wrongversion.zip.sha256"
if bash "$TMP_DIR/deployment/deploy.sh" --zip "$TMP_DIR/wrongversion.zip" --checksum "$TMP_DIR/wrongversion.zip.sha256" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id wrong >/dev/null 2>&1; then
  echo 'Incorrect version metadata was accepted' >&2
  exit 1
fi

# Unsafe archive paths must be rejected.
mkdir -p "$TMP_DIR/unsafe"
printf 'unsafe' > "$TMP_DIR/unsafe/payload"
python3 - "$TMP_DIR/unsafe.zip" <<'PY'
import sys
import zipfile
archive = sys.argv[1]
with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as handle:
    handle.writestr("../unsafe/payload", "unsafe")
PY
printf '%s  %s\n' "$(sha256sum "$TMP_DIR/unsafe.zip" | awk '{print $1}')" "unsafe.zip" > "$TMP_DIR/unsafe.zip.sha256"
if bash "$TMP_DIR/deployment/deploy.sh" --zip "$TMP_DIR/unsafe.zip" --checksum "$TMP_DIR/unsafe.zip.sha256" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id unsafe >/dev/null 2>&1; then
  echo 'Unsafe ZIP path was accepted' >&2
  exit 1
fi

# Stop the fixture to force post-switch verification failure and restoration.
kill "$SERVER_PID" 2>/dev/null || true
wait "$SERVER_PID" 2>/dev/null || true
SERVER_PID=""
GITHUB_SHA=$COMMIT_SHA GITHUB_RUN_ID=4243 RELEASE_VERSION=1.0.0 bash scripts/ci/package.sh "$TMP_DIR/package2" >/dev/null
BAD_ZIP=$(find "$TMP_DIR/package2" -name '*.zip' -print -quit)
BAD_CHECKSUM="$BAD_ZIP.sha256"
if PRINTDESK_LIVE_BASE_URL="http://127.0.0.1:$PORT" bash "$TMP_DIR/deployment/deploy.sh" --zip "$BAD_ZIP" --checksum "$BAD_CHECKSUM" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id 4243 >/dev/null 2>&1; then
  echo 'Failed post-switch verification was not rejected' >&2
  exit 1
fi

RESTORED=$(readlink -f "$TMP_DIR/www/printdesk")
[[ "$RESTORED" == "$PREVIOUS" ]] || { echo 'Previous release was not restored after failed verification' >&2; exit 1; }

bash "$TMP_DIR/deployment/rollback.sh" "$TMP_DIR/www/printdesk" "$RESTORED" >/dev/null 2>&1 || true

echo 'Deployment fixture tests passed: valid package, checksum rejection, missing file rejection, version rejection, unsafe ZIP rejection, atomic switch, and rollback restoration'
