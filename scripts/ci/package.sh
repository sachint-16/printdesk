#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
OUTPUT_DIR=${1:-$REPO_ROOT/dist}
COMMIT_SHA=${GITHUB_SHA:-$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo local)}
BUILD_ID=${GITHUB_RUN_ID:-local}
BUILD_TIMESTAMP=${BUILD_TIMESTAMP:-$(date -u +'%Y-%m-%dT%H:%M:%SZ')}
SOURCE_VERSION=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$REPO_ROOT/site/version.json")
RELEASE_VERSION=${RELEASE_VERSION:-$SOURCE_VERSION}

[[ "$RELEASE_VERSION" =~ ^[12]\.[0-9]+\.[0-9]+$ ]] || {
  echo "Unsupported release version: $RELEASE_VERSION" >&2
  exit 1
}

mkdir -p "$OUTPUT_DIR"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT HUP INT TERM

cp -a "$REPO_ROOT/site/." "$TMP_DIR/"
python3 - "$TMP_DIR/version.json" "$RELEASE_VERSION" "$COMMIT_SHA" "$BUILD_ID" "$BUILD_TIMESTAMP" <<'PY'
import json
import sys

path, version, commit, build_id, timestamp = sys.argv[1:]
with open(path, "r", encoding="utf-8") as handle:
    data = json.load(handle)

if set(data) != {"version", "commit"}:
    raise SystemExit("Unsupported version.json schema")

data["version"] = version
data["commit"] = commit
data["buildId"] = build_id
data["buildTimestamp"] = timestamp

with open(path, "w", encoding="utf-8") as handle:
    json.dump(data, handle, indent=2)
    handle.write("\n")
PY

ARTIFACT_SHA=${COMMIT_SHA:0:12}
ZIP_NAME="printdesk-${RELEASE_VERSION}-${ARTIFACT_SHA}-${BUILD_ID}.zip"
ZIP_PATH="$OUTPUT_DIR/$ZIP_NAME"
rm -f "$ZIP_PATH" "$ZIP_PATH.sha256"
python3 - "$TMP_DIR" "$ZIP_PATH" <<'PY'
import os
import sys
import zipfile

source, archive = sys.argv[1:]
with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as handle:
    for root, dirs, files in os.walk(source):
        dirs.sort()
        files.sort()
        for name in files:
            path = os.path.join(root, name)
            handle.write(path, os.path.relpath(path, source))
PY
(cd "$OUTPUT_DIR" && sha256sum "$ZIP_NAME" > "$ZIP_NAME.sha256")

printf '%s\n' "$ZIP_PATH"
printf '%s\n' "$ZIP_PATH.sha256"
