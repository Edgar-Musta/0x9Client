#!/usr/bin/env bash
# Fails when the client asset drifts from the server's canonical catalog.
# When only this repository is checked out there is no sibling to compare
# against, so the script instead validates the asset's shape.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASSET="$ROOT/assets/blueprints.json"
SERVER="${1:-$ROOT/../0x9Server/internal/blueprints/blueprints.json}"

if [[ ! -f "$ASSET" ]]; then
  echo "error: missing $ASSET" >&2
  exit 1
fi

if [[ -f "$SERVER" ]]; then
  if ! cmp -s "$SERVER" "$ASSET"; then
    echo "drift detected: assets/blueprints.json differs from $SERVER" >&2
    echo "run scripts/sync_blueprints.sh" >&2
    exit 1
  fi
  echo "blueprints match the server copy"
  exit 0
fi

if command -v node >/dev/null 2>&1; then
  node - "$ASSET" <<'JS'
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
else
  echo "warning: no sibling server checkout and no node available; asset presence only" >&2
fi

echo "blueprints asset present: assets/blueprints.json"
