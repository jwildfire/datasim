#!/bin/sh
# Renders tools/share.html to site/assets/share.png (1200x630) with headless Chrome.
# Set CHROME to a Chrome or Chromium binary if it is not in the default macOS place.
set -eu
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
"$CHROME" --headless --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1200,630 --screenshot="$HERE/site/assets/share.png" "file://$HERE/tools/share.html"
