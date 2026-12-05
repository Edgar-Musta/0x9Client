#!/usr/bin/env bash
# Copies the canonical catalog from the server repository into the Flutter
# asset bundle. Default source assumes 0x9Server and 0x9Client are sibling
# checkouts; pass an explicit path to override:
#
#   bash scripts/sync_blueprints.sh /path/to/0x9Server/internal/blueprints/blueprints.json
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/../0x9Server/internal/blueprints/blueprints.json}"
DST="$ROOT/assets/blueprints.json"

if [[ ! -f "$SRC" ]]; then
  echo "error: canonical catalog not found at $SRC" >&2
  echo "clone 0x9Server next to 0x9Client, or pass the path explicitly" >&2
  exit 1
fi

if command -v node >/dev/null 2>&1; then
  node - "$SRC" <<'JS'
const fs = require("fs");
const data = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const cats = data.categories || [];
if (cats.length !== 16) throw new Error(`expected 16 categories, found ${cats.length}`);
if (new Set(cats.map((c) => c.key)).size !== 16) throw new Error("duplicate category keys");
for (const c of cats) {
  if (!data.bases || !data.bases[c.base]) throw new Error(`category ${c.key} references unknown base ${c.base}`);
}
console.log(`validated ${cats.length} categories, ${Object.keys(data.bases).length} bases`);
JS
elif command -v python3 >/dev/null 2>&1; then
  python3 - "$SRC" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
cats = data.get("categories", [])
if len(cats) != 16:
    raise SystemExit(f"expected 16 categories, found {len(cats)}")
keys = [c["key"] for c in cats]
if len(set(keys)) != 16:
    raise SystemExit("duplicate category keys")
for c in cats:
    if c.get("base") not in data.get("bases", {}):
        raise SystemExit(f"category {c['key']} references unknown base {c.get('base')}")
print(f"validated {len(cats)} categories, {len(data['bases'])} bases")
PY
else
  echo "warning: no node/python3 available, skipping JSON validation" >&2
fi

mkdir -p "$(dirname "$DST")"
cp "$SRC" "$DST"
echo "synced blueprints -> assets/blueprints.json"
