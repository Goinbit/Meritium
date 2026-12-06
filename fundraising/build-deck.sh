#!/bin/bash
# Build Meritium vision deck — PDF + PPTX + HTML
#
# ARCHIVED 2026-12-06: the fundraising plan this deck belongs to was abandoned,
# and the generated deck/ exports were deleted with it. This script is kept only
# as a record of how they were produced. Do not send its output to anyone.
# Run from anywhere: bash ~/Desktop/Claude/Meritium/fundraising/build-deck.sh

set -euo pipefail

DECK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DECK_DIR"

echo "==> Building deck from: $DECK_DIR"
mkdir -p deck

# Clean stale outputs
rm -f deck/06-vision-deck.{pdf,pptx,html}

echo ""
echo "==> [1/3] PDF..."
npx --yes @marp-team/marp-cli@latest \
    --pdf --allow-local-files \
    -o deck/06-vision-deck.pdf \
    06-vision-deck.md

echo ""
echo "==> [2/3] PPTX..."
npx --yes @marp-team/marp-cli@latest \
    --pptx --allow-local-files \
    -o deck/06-vision-deck.pptx \
    06-vision-deck.md

echo ""
echo "==> [3/3] HTML (self-contained)..."
npx --yes @marp-team/marp-cli@latest \
    --html --allow-local-files \
    -o deck/06-vision-deck.html \
    06-vision-deck.md

echo ""
echo "==> Done. Outputs:"
ls -lh deck/06-vision-deck.*

echo ""
echo "==> Open folder:"
echo "  open '$DECK_DIR/deck/'"
