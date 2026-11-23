#!/usr/bin/env bash
set -euo pipefail

# Update "# protocol-manifest: sha256=<hash> version=<ver>" markers in deploy/config
# to match the current protocol manifest. Adds no new files; only replaces existing markers.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"

command -v jq >/dev/null 2>&1 || { echo "jq required" >&2; exit 1; }
[[ -f "$MANIFEST" ]] || { echo "manifest missing: $MANIFEST" >&2; exit 1; }

if command -v sha256sum >/dev/null 2>&1; then
  HASH=$(sha256sum "$MANIFEST" | awk '{print $1}')
elif command -v shasum >/dev/null 2>&1; then
  HASH=$(shasum -a 256 "$MANIFEST" | awk '{print $1}')
else
  echo "need sha256sum or shasum" >&2
  exit 1
fi
VER=$(jq -r '.manifest_version // "unknown"' "$MANIFEST")
MARKER="# protocol-manifest: sha256=${HASH} version=${VER}"

updated=0
while IFS= read -r -d '' f; do
  if grep -q '^# protocol-manifest: sha256=' "$f"; then
    tmp=$(mktemp)
    sed "s|^# protocol-manifest: sha256=.*$|${MARKER}|" "$f" > "$tmp"
    if ! cmp -s "$f" "$tmp"; then
      mv "$tmp" "$f"
      echo "updated: ${f#"$ROOT_DIR/"}"
      updated=$((updated+1))
    else
      rm -f "$tmp"
      echo "ok: ${f#"$ROOT_DIR/"}"
    fi
  fi
done < <(find "$ROOT_DIR/deploy/config" -type f \( -name '*.toml' -o -name '*.example.*' -o -name 'node.toml' \) -print0 2>/dev/null)

echo "marker=${MARKER}"
echo "files_updated=${updated}"
