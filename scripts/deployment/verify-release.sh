#!/usr/bin/env bash
set -Eeuo pipefail

DIRECTORY=""
RELEASE_VERSION=""
COMMIT_SHA=""
LIVE=false
BASE_URL=""
EXPECTED_FILES=(index.html styles.css logic.js app.js health.json version.json)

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
  if [[ -n "$RELEASE_VERSION" || -n "$COMMIT_SHA" ]]; then
    [[ -n "$RELEASE_VERSION" && -n "$COMMIT_SHA" ]] || {
      echo "Live version verification requires both release version and commit SHA" >&2
      exit 64
    }
    curl --fail --silent --show-error --max-time 5 "$BASE_URL/health.json" |
      python3 -c 'import json,sys; value=json.load(sys.stdin); assert value.get("status") == "ok", "health status mismatch"'
    curl --fail --silent --show-error --max-time 5 "$BASE_URL/version.json" |
      python3 -c 'import json,sys; value=json.load(sys.stdin); expected_version,expected_commit=sys.argv[1:]; assert value.get("version") == expected_version, "release version mismatch"; assert value.get("commit") == expected_commit, "release commit mismatch"' "$RELEASE_VERSION" "$COMMIT_SHA"
  fi
  exit 0
fi

[[ -d "$DIRECTORY" ]] || exit 66
for file in "${EXPECTED_FILES[@]}"; do
  [[ -f "$DIRECTORY/$file" ]] || { echo "Missing required application file: $file" >&2; exit 65; }
done
mapfile -t actual_files < <(find "$DIRECTORY" -mindepth 1 -type f -printf '%P\n' | LC_ALL=C sort)
mapfile -t expected_files < <(printf '%s\n' "${EXPECTED_FILES[@]}" | LC_ALL=C sort)
[[ "${actual_files[*]}" == "${expected_files[*]}" ]] || {
  echo "Release contains unexpected or nested files" >&2
  exit 65
}
if find "$DIRECTORY" -mindepth 1 -type l -print -quit | grep -q .; then
  echo "Release contains a symbolic link" >&2
  exit 65
fi
if find "$DIRECTORY" -mindepth 1 -type d -print -quit | grep -q .; then
  echo "Release contains an unexpected directory" >&2
  exit 65
fi

python3 - "$DIRECTORY/version.json" "$RELEASE_VERSION" "$COMMIT_SHA" <<'PY'
import json
import sys

path, expected_version, expected_commit = sys.argv[1:]
with open(path, "r", encoding="utf-8") as handle:
    value = json.load(handle)

if value.get("version") != expected_version:
    raise SystemExit("Release version metadata mismatch")
if value.get("commit") != expected_commit:
    raise SystemExit("Release commit metadata mismatch")
PY
