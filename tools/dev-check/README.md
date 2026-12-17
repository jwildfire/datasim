An early engine check page (check.html and duckdb-check.js) from before the Demo page.
It is not served with the site and is kept here for reference only.

It no longer runs as it is: its relative paths (`../vendor/...`, `../assets/...`) were
written for `site/demo/` and do not resolve from `tools/dev-check/`, and its `og:url`
names a page the site no longer serves. To run it, copy both files into a folder next
to `site/vendor/` on a local server. Its DuckDB connection uses the same four settings
as the Demo page (extension auto-install and auto-load off, external access off, the
configuration locked), and `tools/check-site.sh` checks that it keeps them.
