#!/bin/sh
# Re-creates site/vendor/duckdb-wasm/duckdb-browser.bundle.mjs.
# The published duckdb-browser.mjs imports "apache-arrow" by bare name, which a
# browser cannot resolve without an import map (inline script, blocked by our
# content security policy). This inlines apache-arrow, and with it flatbuffers
# and tslib, so one same-site file loads. Every package that ends up in the
# bundle is installed at an exact version, so the bundle is the same on any day.
#
# Usage: tools/bundle-duckdb-wasm.sh /path/to/empty/temp/dir
# Needs node and npm. Installs from the npm registry into that directory only.
set -eu
DUCKDB_WASM_VERSION=1.32.0
APACHE_ARROW_VERSION=17.0.0
FLATBUFFERS_VERSION=24.12.23
TSLIB_VERSION=2.9.1
ESBUILD_VERSION=0.28.2
WORK="${1:?give an empty temp directory outside the repository}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
cd "$WORK"
npm init -y >/dev/null
npm install --save-exact "@duckdb/duckdb-wasm@$DUCKDB_WASM_VERSION" \
  "apache-arrow@$APACHE_ARROW_VERSION" "flatbuffers@$FLATBUFFERS_VERSION" "tslib@$TSLIB_VERSION" \
  "esbuild@$ESBUILD_VERSION"
# The bundle leaves license comments out; the license files of the inlined
# packages are kept beside it in site/vendor/duckdb-wasm/.
cp node_modules/apache-arrow/LICENSE.txt "$HERE/site/vendor/duckdb-wasm/LICENSE-apache-arrow.txt"
cp node_modules/apache-arrow/NOTICE.txt "$HERE/site/vendor/duckdb-wasm/NOTICE-apache-arrow.txt"
cp node_modules/flatbuffers/LICENSE "$HERE/site/vendor/duckdb-wasm/LICENSE-flatbuffers.txt"
cp node_modules/tslib/LICENSE.txt "$HERE/site/vendor/duckdb-wasm/LICENSE-tslib.txt"
npx esbuild node_modules/@duckdb/duckdb-wasm/dist/duckdb-browser.mjs \
  --bundle --format=esm --minify --legal-comments=none \
  --outfile="$HERE/site/vendor/duckdb-wasm/duckdb-browser.bundle.mjs"
