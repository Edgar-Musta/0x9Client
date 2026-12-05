#!/usr/bin/env bash
# Downloads the Drift web runtime next to web/index.html.
# Versions are read from pubspec.lock so the worker matches the resolved
# drift package exactly. Run from the 0x9Client repository root.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$ROOT/pubspec.lock"
WEB="$ROOT/web"

if [[ ! -f "$LOCK" ]]; then
  echo "error: $LOCK is missing. Run 'flutter pub get' first." >&2
  exit 1
fi

version_of() {
  awk -v pkg="$1" '
    $0 == "  " pkg ":" { found = 1; next }
    found && /^    version:/ {
      gsub(/"/, "", $2)
      print $2
      exit
    }
  ' "$LOCK"
}

DRIFT_VERSION="$(version_of drift)"
if [[ -z "$DRIFT_VERSION" ]]; then
  echo "error: drift is not resolved in pubspec.lock" >&2
  exit 1
fi

mkdir -p "$WEB"
BASE="https://github.com/simolus3/drift/releases/download/drift-$DRIFT_VERSION"

echo "fetching drift_worker.js for drift $DRIFT_VERSION"
curl -fL --retry 3 --retry-delay 2 -o "$WEB/drift_worker.js" "$BASE/drift_worker.js"
echo "fetching sqlite3.wasm for drift $DRIFT_VERSION"
curl -fL --retry 3 --retry-delay 2 -o "$WEB/sqlite3.wasm" "$BASE/sqlite3.wasm"

for file in "$WEB/drift_worker.js" "$WEB/sqlite3.wasm"; do
  if [[ ! -s "$file" ]]; then
    echo "error: $file is empty" >&2
    exit 1
  fi
done

echo "web runtime ready: web/sqlite3.wasm + web/drift_worker.js"
