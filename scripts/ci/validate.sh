#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$REPO_ROOT"

node --test tests/logic.test.js

while IFS= read -r -d '' file; do
  node --check "$file"
done < <(find site -type f -name '*.js' -print0)

node -e '
const fs = require("fs");
for (const file of ["site/health.json", "site/version.json"]) {
  const value = JSON.parse(fs.readFileSync(file, "utf8"));
  if (!value || typeof value !== "object") throw new Error(`${file} must contain a JSON object`);
}
const health = JSON.parse(fs.readFileSync("site/health.json", "utf8"));
const version = JSON.parse(fs.readFileSync("site/version.json", "utf8"));
if (health.status !== "ok") throw new Error("health.json status must be ok");
if (typeof version.version !== "string" || !/^[12]\.[0-9]+\.[0-9]+$/.test(version.version)) throw new Error("unsupported release version");
'

bash scripts/ci/smoke-test.sh
