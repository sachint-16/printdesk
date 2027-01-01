#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
PORT=${PRINTDESK_SMOKE_PORT:-4173}
TMP_LOG=$(mktemp)
SERVER_PID=""

cleanup() {
  if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -f "$TMP_LOG"
}
trap cleanup EXIT HUP INT TERM

cd "$REPO_ROOT"
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory site >"$TMP_LOG" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 30); do
  if curl --fail --silent --show-error --max-time 2 "http://127.0.0.1:$PORT/health.json" >/dev/null; then
    break
  fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    cat "$TMP_LOG" >&2
    exit 1
  fi
  sleep 0.2
done

for path in index.html styles.css logic.js app.js health.json version.json; do
  code=$(curl --output /dev/null --silent --show-error --max-time 5 --write-out '%{http_code}' "http://127.0.0.1:$PORT/$path")
  [[ "$code" == "200" ]] || { echo "Smoke test failed: $path returned HTTP $code" >&2; exit 1; }
done

curl --fail --silent --show-error --max-time 5 "http://127.0.0.1:$PORT/health.json" | python3 -m json.tool >/dev/null
curl --fail --silent --show-error --max-time 5 "http://127.0.0.1:$PORT/version.json" | python3 -c 'import json,sys; v=json.load(sys.stdin); assert isinstance(v.get("version"),str); assert __import__("re").fullmatch(r"[12]\.[0-9]+\.[0-9]+", v["version"])'

echo "PrintDesk HTTP smoke tests passed on port $PORT"
