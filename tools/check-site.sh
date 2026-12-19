#!/usr/bin/env bash
# Self-check for the static site in site/. Run from anywhere: bash tools/check-site.sh
# Uses only grep, find, sed, awk, tr. Prints every failure; exits 1 if there is any.
#
# Rules (non-vendor means outside site/vendor/):
#  1. Every non-vendor *.html has a Content-Security-Policy meta tag whose policy
#     has default-src 'none', no 'unsafe-eval', no 'unsafe-inline', and whose
#     script-src and connect-src list only 'self', 'wasm-unsafe-eval' or hashes.
#     Every other fetch directive (img-src, style-src, font-src, worker-src,
#     frame-src, ...) lists only 'self', 'none', hashes, data: or blob:.
#  2. No inline <script> content, no inline event-handler attributes, and every
#     <script> has a relative src (no scheme, no leading //).
#  3. Outside links rule: in non-vendor html, css, js and json, any absolute URL
#     (scheme://...) or protocol-relative URL (//host) must start with
#     https://jwildfire.github.io/sim.data/ (the site itself). The one other
#     allowed form is an <a href="..."> in html pointing to
#     https://github.com/jwildfire/sim.data or a sub-page of it. Anywhere else
#     (src, fetch, import, css url(), comments, prose) a github.com URL fails.
#  4. Every non-vendor html page has og:title, og:description, og:image, og:url
#     and twitter:card tags; og:image and og:url start with the site URL.
#  5. No file in site/ over 95 MB, no symlinks in site/.
#  6. No non-vendor text file in site/ contains /Users/, localhost, 127.0.0.1.
#  7. Non-vendor html, js and mjs: no innerHTML, outerHTML, insertAdjacentHTML or
#     document.write; no eval() or new Function(); no localStorage,
#     sessionStorage or document.cookie; no setAttribute of an on* handler or
#     a style; no DuckDB autoload/autoinstall of extensions set to true; every
#     dynamic import() takes one plain string. In html also no <form> and no
#     style attribute.
#  8. DuckDB connections: a non-vendor js or mjs file that opens a DuckDB
#     connection (calls .connect( or makes an AsyncDuckDB) must also hold the
#     statements SET autoinstall_known_extensions = false,
#     SET autoload_known_extensions = false, SET enable_external_access = false
#     and SET lock_configuration = true. No file may set
#     enable_external_access to true or lock_configuration to false. (A text
#     rule: it checks that the statements are in the file, not the order
#     they run in.) The same holds for the js files of the unserved early
#     check page in tools/dev-check/.
#  9. Non-vendor js and mjs: no property set on the global object
#     (globalThis.x =, window.x =, self.x =), so no debug or test hook ships.
# 10. Our own notes in site/vendor/ (its *.md files) are served too: rules 3
#     and 6 apply to them.
# 11. Every non-vendor html page has, inside its <header>, an <a> whose href is
#     exactly https://github.com/jwildfire/sim.data and that has an aria-label
#     (the GitHub icon link to the site's own repository).

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SITE="$ROOT/site"
BASE='https://jwildfire.github.io/sim.data/'
TMPF="$(mktemp)"
trap 'rm -f "$TMPF"' EXIT
fails=0
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
# Print failures collected in $TMPF and count them.
flush() {
  if [ -s "$TMPF" ]; then
    cat "$TMPF"
    fails=$((fails + $(wc -l < "$TMPF")))
  fi
  : > "$TMPF"
}

[ -d "$SITE" ] || { echo "FAIL: site/ not found"; exit 1; }

# Flatten a file to one line so multi-line tags can be matched.
flat() { tr '\n\r\t' '   ' < "$1"; }
rel() { echo "${1#"$ROOT"/}"; }

html_files=$(find "$SITE" -path "$SITE/vendor" -prune -o -type f -name '*.html' -print | sort)
text_files=$(find "$SITE" -path "$SITE/vendor" -prune -o -type f \( -name '*.html' -o -name '*.css' -o -name '*.js' -o -name '*.mjs' -o -name '*.json' \) -print | sort)
# 10. our own notes beside the vendored files
vendor_notes=$(find "$SITE/vendor" -maxdepth 1 -type f -name '*.md' | sort)
text_files=$(printf '%s\n%s\n' "$text_files" "$vendor_notes" | grep . | sort)
code_files=$(find "$SITE" -path "$SITE/vendor" -prune -o -type f \( -name '*.html' -o -name '*.js' -o -name '*.mjs' \) -print | sort)

[ -n "$html_files" ] || fail "no html pages found under site/"

for f in $html_files; do
  r=$(rel "$f")
  content=$(flat "$f")

  # 11. GitHub icon link in the header
  hdr=$(printf '%s' "$content" | grep -oE '<header[ >].*</header>' | sed -E 's#</header>.*#</header>#' | head -n 1)
  printf '%s' "$hdr" | grep -oE '<a [^>]*>' | grep -E 'href="https://github\.com/jwildfire/sim\.data"' | grep -qE 'aria-label="[^"]+"' \
    || fail "$r: no GitHub repository link (exact href, with aria-label) inside <header>"

  # 1. CSP
  meta=$(printf '%s' "$content" | grep -oiE '<meta[^>]*http-equiv="Content-Security-Policy"[^>]*>' | head -n 1)
  if [ -z "$meta" ]; then
    fail "$r: no Content-Security-Policy meta tag"
  else
    policy=$(printf '%s' "$meta" | sed -nE 's/.*[Cc][Oo][Nn][Tt][Ee][Nn][Tt]="([^"]*)".*/\1/p')
    [ -n "$policy" ] || fail "$r: CSP meta tag has no content"
    printf '%s' "$policy" | grep -qE "(^|;)[[:space:]]*default-src[[:space:]]+'none'([[:space:];]|$)" \
      || fail "$r: CSP lacks default-src 'none'"
    printf '%s' "$policy" | grep -q "'unsafe-eval'" && fail "$r: CSP contains 'unsafe-eval'"
    printf '%s' "$policy" | grep -q "'unsafe-inline'" && fail "$r: CSP contains 'unsafe-inline'"
    for d in script-src connect-src; do
      dir=$(printf '%s' "$policy" | tr ';' '\n' | sed -E 's/^[[:space:]]+//' | grep -E "^$d([[:space:]]|$)" | head -n 1)
      if [ -z "$dir" ]; then
        fail "$r: CSP has no $d directive"
        continue
      fi
      for tok in $(printf '%s' "$dir" | sed -E "s/^$d//"); do
        case "$tok" in
          "'self'"|"'wasm-unsafe-eval'"|"'sha256-"*"'"|"'sha384-"*"'"|"'sha512-"*"'"|"'none'") ;;
          *) fail "$r: CSP $d names a source other than self, wasm-unsafe-eval or a hash: $tok" ;;
        esac
      done
    done
    printf '%s' "$policy" | tr ';' '\n' | sed -E 's/^[[:space:]]+//' | grep -E '^[a-z-]+-src([[:space:]]|$)' \
      | grep -vE '^(script-src|connect-src)([[:space:]]|$)' | while IFS= read -r dir; do
        d=$(printf '%s' "$dir" | awk '{print $1}')
        for tok in $(printf '%s' "$dir" | sed -E "s/^$d//"); do
          case "$tok" in
            "'self'"|"'none'"|"data:"|"blob:"|"'sha256-"*"'"|"'sha384-"*"'"|"'sha512-"*"'") ;;
            *) echo "FAIL: $r: CSP $d names a source other than self, none, a hash, data: or blob:: $tok" ;;
          esac
        done
      done > "$TMPF"
    flush
  fi

  # 2. scripts and handlers
  printf '%s' "$content" | grep -oiE '<script[^>]*>' | while IFS= read -r tag; do
    src=$(printf '%s' "$tag" | sed -nE 's/.*[[:space:]]src="([^"]*)".*/\1/p')
    if [ -z "$src" ]; then
      echo "FAIL: $r: <script> without a src attribute: $tag"
    elif printf '%s' "$src" | grep -qE '^([A-Za-z][A-Za-z0-9+.-]*:|//)'; then
      echo "FAIL: $r: <script> src is not relative: $src"
    fi
  done > "$TMPF"
  flush
  if printf '%s' "$content" | grep -oiE '<script[^>]*>[^<]*</script>' | sed -E 's/^<script[^>]*>//; s/<\/script>$//' | grep -qE '[^[:space:]]'; then
    fail "$r: inline <script> content"
  fi
  if printf '%s' "$content" | grep -qiE '<[a-z][a-z0-9-]*[^>]*[[:space:]"'"'"']on[a-z]+[[:space:]]*='; then
    fail "$r: inline event-handler attribute"
  fi
  printf '%s' "$content" | grep -qiE '<form([[:space:]>]|$)' && fail "$r: <form> element"
  if printf '%s' "$content" | grep -qiE '<[a-z][a-z0-9-]*[^>]*[[:space:]"'"'"']style[[:space:]]*='; then
    fail "$r: style attribute"
  fi

  # 4. share tags
  for p in og:title og:description og:image og:url; do
    printf '%s' "$content" | grep -qiE "<meta[^>]*property=\"$p\"" || fail "$r: missing $p"
  done
  printf '%s' "$content" | grep -qiE '<meta[^>]*name="twitter:card"' || fail "$r: missing twitter:card"
  for p in og:image og:url; do
    tag=$(printf '%s' "$content" | grep -oiE "<meta[^>]*property=\"$p\"[^>]*>" | head -n 1)
    [ -z "$tag" ] && continue
    val=$(printf '%s' "$tag" | sed -nE 's/.*[[:space:]]content="([^"]*)".*/\1/p')
    case "$val" in
      "$BASE"*) ;;
      *) fail "$r: $p does not point at $BASE (got: $val)" ;;
    esac
  done
done

# 3. outside links
for f in $text_files; do
  r=$(rel "$f")
  content=$(flat "$f")
  case "$f" in
    *.html)
      # drop the one allowed form: <a ... href="https://github.com/jwildfire/sim.data[/...]">
      content=$(printf '%s' "$content" | sed -E 's#(<a[[:space:]][^>]*href=")https://github\.com/jwildfire/sim\.data(/[^"]*)?(")#\1\3#g')
      ;;
  esac
  printf '%s' "$content" | grep -oE "[A-Za-z][A-Za-z0-9+.-]*://[^\"' )<>]*" | while IFS= read -r u; do
    case "$u" in
      "$BASE"*) ;;
      *) echo "FAIL: $r: disallowed URL: $u" ;;
    esac
  done > "$TMPF"
  printf '%s' "$content" | grep -oE "(src|href|action|url|import|from|fetch)[[:space:]]*[=(:]?[[:space:]]*[\"'(]//[^\"' )<>]*" | while IFS= read -r u; do
    echo "FAIL: $r: protocol-relative URL: $u"
  done >> "$TMPF"
  flush
done

# 7. risky code (whole-line // comments are left out, so prose may name these)
Q="[\"'\`]"
SET_ATTR="setAttribute[[:space:]]*\\([[:space:]]*${Q}(on[a-z]+|style)${Q}"
IMP_ANY='import[[:space:]]*\('
IMP_PLAIN='import[[:space:]]*\([[:space:]]*("[^"$\\`]*"|'"'"'[^'"'"'$\\`]*'"'"')[[:space:]]*\)'
for f in $code_files; do
  r=$(rel "$f")
  content=$(sed -E 's#^[[:space:]]*//.*$##' "$f" | tr '\n\r\t' '   ')
  check() { printf '%s' "$content" | grep -qiE "$1" && fail "$r: $2"; }
  check '(innerHTML|outerHTML|insertAdjacentHTML|document\.write)' "writes HTML from a string (innerHTML, outerHTML, insertAdjacentHTML or document.write)"
  check '(^|[^A-Za-z0-9_$.])eval[[:space:]]*\(' "eval()"
  check 'new[[:space:]]+Function[[:space:]]*\(' "new Function()"
  check '(localStorage|sessionStorage|document\.cookie)' "browser storage or cookies"
  check "$SET_ATTR" "setAttribute of an event handler or a style"
  check '(autoload|autoinstall)_known_extensions[[:space:]]*=[[:space:]]*(true|1|on)' "DuckDB extension autoload or autoinstall turned on"
  check 'enable_external_access[[:space:]]*=[[:space:]]*(true|1|on)' "DuckDB external access turned on"
  check 'lock_configuration[[:space:]]*=[[:space:]]*(false|0|off)' "DuckDB configuration unlocked"
  # 9. nothing set on the global object
  case "$f" in
    *.js|*.mjs)
      check '(^|[^A-Za-z0-9_$.])(globalThis|window|self)\.[A-Za-z_$][A-Za-z0-9_$]*[[:space:]]*=([^=]|$)' \
        "sets a property on the global object (globalThis, window or self)"
      ;;
  esac
  # 8. DuckDB connections carry the settings that keep DuckDB inside the page.
  case "$f" in
    *.js|*.mjs)
      if printf '%s' "$content" | grep -qE '\.connect[[:space:]]*\(|AsyncDuckDB[[:space:]]*\('; then
        for st in 'autoinstall_known_extensions = false' 'autoload_known_extensions = false' \
          'enable_external_access = false' 'lock_configuration = true'; do
          printf '%s' "$content" | grep -qF "SET $st" || fail "$r: opens a DuckDB connection without SET $st"
        done
      fi
      ;;
  esac
  all=$(printf '%s' "$content" | grep -oE "$IMP_ANY" | wc -l | tr -d ' ')
  plain=$(printf '%s' "$content" | grep -oE "$IMP_PLAIN" | wc -l | tr -d ' ')
  [ "$all" = "$plain" ] || fail "$r: a dynamic import() that does not take one plain string"
done

# 8, for the unserved early check page: its DuckDB connection keeps the settings.
for f in $(find "$ROOT/tools/dev-check" -type f \( -name '*.js' -o -name '*.mjs' \) 2>/dev/null | sort); do
  r=$(rel "$f")
  content=$(sed -E 's#^[[:space:]]*//.*$##' "$f" | tr '\n\r\t' '   ')
  if printf '%s' "$content" | grep -qE '\.connect[[:space:]]*\(|AsyncDuckDB[[:space:]]*\('; then
    for st in 'autoinstall_known_extensions = false' 'autoload_known_extensions = false' \
      'enable_external_access = false' 'lock_configuration = true'; do
      printf '%s' "$content" | grep -qF "SET $st" || fail "$r: opens a DuckDB connection without SET $st"
    done
  fi
done

# 5. size and symlinks
big=$(find "$SITE" -type f -size +95M)
[ -z "$big" ] || for b in $big; do fail "$(rel "$b"): larger than 95 MB"; done
links=$(find "$SITE" -type l)
[ -z "$links" ] || for l in $links; do fail "$(rel "$l"): symlink"; done

# 6. forbidden strings (text files only; vendor excluded, but not our notes there)
hits=$( (find "$SITE" -path "$SITE/vendor" -prune -o -type f -print; printf '%s\n' "$vendor_notes") | grep . | while IFS= read -r g; do
  grep -qIE '/Users/|localhost|127\.0\.0\.1' "$g" 2>/dev/null && echo "$g"
done)
[ -z "$hits" ] || for h in $hits; do fail "$(rel "$h"): contains /Users/, localhost or 127.0.0.1"; done

if [ "$fails" -gt 0 ]; then
  echo "site check: $fails failure(s)"
  exit 1
fi
echo "site check: ok ($(printf '%s\n' "$html_files" | grep -c .) html pages)"
