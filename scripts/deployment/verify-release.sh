#!/usr/bin/env bash
set -Eeuo pipefail

DIRECTORY=""
RELEASE_VERSION=""
COMMIT_SHA=""
LIVE=false
BASE_URL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --directory) DIRECTORY=${2:?}; shift 2 ;;
    --release-version) RELEASE_VERSION=${2:?}; shift 2 ;;
    --commit-sha) COMMIT_SHA=${2:?}; shift 2 ;;
    --live) LIVE=true; shift ;;
    --base-url) BASE_URL=${2:?}; shift 2 ;;
    *) exit 64 ;;
  esac
done

if [[ "$LIVE" == true ]]; then
  [[ -n "$BASE_URL" ]] || exit 64
  for path in / /health.json /version.json /styles.css /logic.js /app.js; do
    code=$(curl --fail --silent --show-error --max-time 5 --output /dev/null --write-out '%{http_code}' "$BASE_URL$path" || true)
    [[ "$code" == "200" ]] || { echo "Live verification failed: $path returned $code" >&2; exit 1; }
  done
  exit 0
fi

[[ -d "$DIRECTORY" ]] || exit 66
for file in index.html styles.css logic.js app.js health.json version.json; do
  [[ -f "$DIRECTORY/$file" ]] || { echo "Missing required application file: $file" >&2; exit 65; }
done

python3 - "$DIRECTORY/version.json" "$RELEASE_VERSION" "$COMMIT_SHA" <<'PY'
import json
import sys

path, expected_version, expected_commit = sys.argv[1:]
with open(path, "r", encoding="utf-8") as handle:
    value = json.load(handle)

if value.get("version") != expected_version:
    raise SystemExit("Release version metadata mismatch")
commit = value.get("commit", "")
if not commit.startswith(expected_commit[:7]):
    raise SystemExit("Release commit metadata mismatch")
PY
