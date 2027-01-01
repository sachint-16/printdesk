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
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$TMP_DIR/www/printdesk" >"$TMP_DIR/server.log" 2>&1 &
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

# Incorrect commit metadata must reject a staged release.
mkdir -p "$TMP_DIR/wrongcommit"
cp -a "$REPO_ROOT/site/." "$TMP_DIR/wrongcommit/"
printf '{"version":"1.0.0","commit":"2222222222222222222222222222222222222222","buildId":"wrong","buildTimestamp":"local"}' > "$TMP_DIR/wrongcommit/version.json"
python3 - "$TMP_DIR/wrongcommit" "$TMP_DIR/wrongcommit.zip" <<'PY'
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
printf '%s  %s\n' "$(sha256sum "$TMP_DIR/wrongcommit.zip" | awk '{print $1}')" "wrongcommit.zip" > "$TMP_DIR/wrongcommit.zip.sha256"
if bash "$TMP_DIR/deployment/deploy.sh" --zip "$TMP_DIR/wrongcommit.zip" --checksum "$TMP_DIR/wrongcommit.zip.sha256" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id wrong-commit >/dev/null 2>&1; then
  echo 'Incorrect commit metadata was accepted' >&2
  exit 1
fi

# Unexpected archive contents must reject a release before extraction.
cp "$ZIP_FILE" "$TMP_DIR/unexpected.zip"
python3 - "$TMP_DIR/unexpected.zip" <<'PY'
import sys
import zipfile
with zipfile.ZipFile(sys.argv[1], "a", compression=zipfile.ZIP_DEFLATED) as handle:
    handle.writestr("unexpected.txt", "not part of the site")
PY
printf '%s  %s\n' "$(sha256sum "$TMP_DIR/unexpected.zip" | awk '{print $1}')" "unexpected.zip" > "$TMP_DIR/unexpected.zip.sha256"
if bash "$TMP_DIR/deployment/deploy.sh" --zip "$TMP_DIR/unexpected.zip" --checksum "$TMP_DIR/unexpected.zip.sha256" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id unexpected >/dev/null 2>&1; then
  echo 'Unexpected ZIP content was accepted' >&2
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

# A bad health payload must fail verification and restore the healthy release.
kill "$SERVER_PID" 2>/dev/null || true
wait "$SERVER_PID" 2>/dev/null || true
SERVER_PID=""
mkdir -p "$TMP_DIR/badhealth"
cp -a "$REPO_ROOT/site/." "$TMP_DIR/badhealth/"
printf '{"version":"1.0.0","commit":"%s","buildId":"bad-health","buildTimestamp":"local"}\n' "$COMMIT_SHA" > "$TMP_DIR/badhealth/version.json"
printf '{"status":"degraded","service":"printdesk"}\n' > "$TMP_DIR/badhealth/health.json"
python3 - "$TMP_DIR/badhealth" "$TMP_DIR/badhealth.zip" <<'PY'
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
printf '%s  %s\n' "$(sha256sum "$TMP_DIR/badhealth.zip" | awk '{print $1}')" "badhealth.zip" > "$TMP_DIR/badhealth.zip.sha256"
BAD_ZIP="$TMP_DIR/badhealth.zip"
BAD_CHECKSUM="$TMP_DIR/badhealth.zip.sha256"

python3 -m http.server 41875 --bind 127.0.0.1 --directory "$TMP_DIR/www/printdesk" >"$TMP_DIR/rollback-server.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 30); do
  if curl --fail --silent --show-error --max-time 2 http://127.0.0.1:41875/health.json >/dev/null; then
    break
  fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    cat "$TMP_DIR/rollback-server.log" >&2
    exit 1
  fi
  sleep 0.2
done

if PRINTDESK_LIVE_BASE_URL="http://127.0.0.1:41875" bash "$TMP_DIR/deployment/deploy.sh" --zip "$BAD_ZIP" --checksum "$BAD_CHECKSUM" --document-root "$TMP_DIR/www/printdesk" --release-version 1.0.0 --commit-sha "$COMMIT_SHA" --build-id 4243 >/dev/null 2>&1; then
  echo 'Failed post-switch verification was not rejected' >&2
  exit 1
fi

RESTORED=$(readlink -f "$TMP_DIR/www/printdesk")
[[ "$RESTORED" == "$PREVIOUS" ]] || { echo 'Previous release was not restored after failed verification' >&2; exit 1; }
if ! grep -Fq 'status=failed' "$TMP_DIR/www/printdesk-metadata/deployments.log" ||
  ! grep -Fq 'rollback_status=restored-and-verified' "$TMP_DIR/www/printdesk-metadata/deployments.log" ||
  ! grep -Fq 'rollback_reason=post-switch-verification-failed' "$TMP_DIR/www/printdesk-metadata/deployments.log"; then
  cat "$TMP_DIR/www/printdesk-metadata/deployments.log" >&2
  echo 'Automatic rollback attempt was not logged with its reason' >&2
  exit 1
fi

# Verify manual rollback atomically switches the document-root symlink.
GITHUB_SHA=$COMMIT_SHA GITHUB_RUN_ID=4244 RELEASE_VERSION=2.0.0 bash scripts/ci/package.sh "$TMP_DIR/package2" >/dev/null
BAD_ZIP=$(find "$TMP_DIR/package2" -name '*.zip' -print -quit)
BAD_CHECKSUM="$BAD_ZIP.sha256"
PRINTDESK_LIVE_BASE_URL="http://127.0.0.1:41875" bash "$TMP_DIR/deployment/deploy.sh" \
  --zip "$BAD_ZIP" \
  --checksum "$BAD_CHECKSUM" \
  --document-root "$TMP_DIR/www/printdesk" \
  --release-version 2.0.0 \
  --commit-sha "$COMMIT_SHA" \
  --build-id 4244 >/dev/null
ACTIVE=$(readlink -f "$TMP_DIR/www/printdesk")
[[ "$ACTIVE" != "$PREVIOUS" ]] || { echo 'Fixture release did not become active' >&2; exit 1; }

PRINTDESK_LIVE_BASE_URL="http://127.0.0.1:41875" \
  bash "$TMP_DIR/deployment/rollback.sh" "$TMP_DIR/www/printdesk" "$PREVIOUS" >/dev/null
MANUAL_ROLLBACK=$(readlink -f "$TMP_DIR/www/printdesk")
[[ "$MANUAL_ROLLBACK" == "$PREVIOUS" ]] || { echo 'Manual rollback did not restore the requested release' >&2; exit 1; }

# A failed first deployment must remove the unverified document-root link.
FIRST_ROOT="$TMP_DIR/first/www/printdesk"
if PRINTDESK_LIVE_BASE_URL="http://127.0.0.1:41876" bash "$TMP_DIR/deployment/deploy.sh" \
  --zip "$ZIP_FILE" \
  --checksum "$CHECKSUM_FILE" \
  --document-root "$FIRST_ROOT" \
  --release-version 1.0.0 \
  --commit-sha "$COMMIT_SHA" \
  --build-id first-failure >/dev/null 2>&1; then
  echo 'Failed first deployment unexpectedly succeeded' >&2
  exit 1
fi
[[ ! -e "$FIRST_ROOT" && ! -L "$FIRST_ROOT" ]] || { echo 'Failed first deployment left an active unverified document root' >&2; exit 1; }
grep -Fq 'rollback_status=removed-unverified-first-release' "$TMP_DIR/first/www/printdesk-metadata/deployments.log"

echo 'Deployment fixture tests passed: valid deployment, checksum rejection, missing file rejection, version rejection, commit rejection, unexpected file rejection, unsafe ZIP rejection, atomic switch, automatic rollback restoration, first-deployment failure handling, and manual rollback'
