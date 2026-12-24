#!/usr/bin/env bash
set -euo pipefail

RUCHY="${RUCHY:-ruchy}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLES="${1:-$ROOT/examples}"

verify_dir() {
  local dir="$1"
  local min="${2:-1}"
  local count=0
  local f got want list

  # Listings in subfolders are verified like the ones on top.
  list=$(find -L "$dir" -name '*.ruchy' ! -type d) || return 1
  while IFS= read -r f <&3; do
    if [ ! -e "$f" ]; then
      continue
    fi
    count=$((count + 1))
    "$RUCHY" check "$f" >/dev/null || return 1
    got=$("$RUCHY" run "$f") || return 1
    if [ ! -f "${f%.ruchy}.out" ]; then
      echo "FAIL: missing ${f%.ruchy}.out" >&2
      return 1
    fi
    want=$(cat "${f%.ruchy}.out")
    if [ "$got" != "$want" ]; then
      echo "FAIL: $f: got '$got', want '$want'" >&2
      return 1
    fi
  done 3<<<"$list"

  if [ "$count" -eq 0 ]; then
    echo "FAIL: zero .ruchy files in $dir (anti-vacuity)" >&2
    return 1
  fi

  if [ "$count" -lt "$min" ]; then
    echo "FAIL: $count .ruchy files in $dir, want at least $min" >&2
    return 1
  fi

  if [ -f "$dir/03_cli_test.ruchy" ]; then
    "$RUCHY" test "$dir/03_cli_test.ruchy" >/dev/null || return 1
  fi

  echo "OK: verified $count CLI examples in $dir"
}

# Every file that mdbook would read for a page, at any depth, must exist; mdbook
# build does not fail on a missing one. Link forms follow mdbook: "\{{#...}}" is
# literal text; include, rustdoc_include and playground read the first word, up to
# the first colon, from the page's folder. Anchors and line ranges are not checked.
check_includes() {
  local src="$1"
  local md link target pages words count=0
  local any='\\\{\{#([^[:cntrl:]]|[[:blank:]])*\}\}|\{\{[[:space:]]*#[a-zA-Z0-9_]+[[:space:]]+[^}]+\}\}'
  local reads='^\{\{[[:space:]]*#(include|rustdoc_include|playground)[[:space:]]+([^}]+)\}\}$'
  pages=$(find -L "$src" -name '*.md' ! -type d) || return 1
  while IFS= read -r md <&3; do
    [ -e "$md" ] || continue
    while IFS= read -r -d '' link; do
      [[ $link =~ $reads ]] || continue
      read -r -d '' -a words <<<"${BASH_REMATCH[2]}" || true
      [ -n "${words[0]:-}" ] || continue
      target="${words[0]%%:*}"
      count=$((count + 1))
      if [ ! -f "${md%/*}/$target" ]; then
        echo "FAIL: $md includes missing file $target" >&2
        return 1
      fi
    done < <(grep -zoE "$any" "$md")
  done 3<<<"$pages"
  if [ "$count" -eq 0 ]; then
    echo "FAIL: no {{#include}} in any page below $src (anti-vacuity)" >&2
    return 1
  fi
  echo "OK: $count include targets exist"
}

self_test() {
  local tmp
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN

  # Positive control: without it every case below also "fails" with no ruchy at all.
  printf 'def main : Int := 1\n' > "$tmp/good.ruchy"
  printf '1\n' > "$tmp/good.out"
  if ! verify_dir "$tmp"; then
    echo "SELF-TEST FAIL: known good case must pass (RUCHY=$RUCHY)" >&2
    return 1
  fi
  if verify_dir "$tmp" 2 2>/dev/null; then
    echo "SELF-TEST FAIL: too few files must fail" >&2
    return 1
  fi
  rm "$tmp/good.ruchy" "$tmp/good.out"

  if verify_dir "$tmp" 2>/dev/null; then
    echo "SELF-TEST FAIL: empty dir must fail" >&2
    return 1
  fi
  printf 'def main : Int := 1\n' > "$tmp/bad.ruchy"
  printf '2\n' > "$tmp/bad.out"
  if verify_dir "$tmp" 2>/dev/null; then
    echo "SELF-TEST FAIL: wrong output must fail" >&2
    return 1
  fi
  printf 'def main : Int := (\n' > "$tmp/bad.ruchy"
  if verify_dir "$tmp" 2>/dev/null; then
    echo "SELF-TEST FAIL: syntax error must fail" >&2
    return 1
  fi
  # Subfolder listings: a good one counts; a broken or uncovered one must fail.
  rm "$tmp/bad.ruchy" "$tmp/bad.out"
  mkdir "$tmp/sub"
  printf 'def main : Int := 1\n' > "$tmp/sub/s.ruchy"
  printf '1\n' > "$tmp/sub/s.out"
  if ! verify_dir "$tmp"; then
    echo "SELF-TEST FAIL: good subfolder listing must pass" >&2
    return 1
  fi
  printf '2\n' > "$tmp/sub/s.out"
  if verify_dir "$tmp" 2>/dev/null; then
    echo "SELF-TEST FAIL: broken subfolder listing must fail" >&2
    return 1
  fi
  rm "$tmp/sub/s.out"
  if verify_dir "$tmp" 2>/dev/null; then
    echo "SELF-TEST FAIL: uncovered subfolder listing must fail" >&2
    return 1
  fi

  # Include forms. The page always has one good include, so each case stands alone.
  local page="$tmp/book/page.md" good='{{#include page.md}}' bad
  mkdir -p "$tmp/book/sub"
  printf '%s\n' "$good" '\{{#include gone}}' > "$page"
  if ! check_includes "$tmp/book"; then
    echo "SELF-TEST FAIL: an escaped include must pass" >&2
    return 1
  fi
  for bad in '{{ #include gone }}' $'{{#include\ngone}}' '{{#rustdoc_include gone:2}}' \
    '{{#playground gone editable}}'; do
    printf '%s\n' "$good" "$bad" > "$page"
    if check_includes "$tmp/book" 2>/dev/null; then
      echo "SELF-TEST FAIL: missing target must fail: $bad" >&2
      return 1
    fi
  done
  printf '%s\n' "$good" > "$page"
  printf '{{#include gone}}\n' > "$tmp/book/sub/page.md"
  if check_includes "$tmp/book" 2>/dev/null; then
    echo "SELF-TEST FAIL: missing target in a subfolder page must fail" >&2
    return 1
  fi
  echo "SELF-TEST PASS"
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
else
  check_includes "$ROOT/book/src"
  # ch03 includes this file and it is the only one run with `ruchy test`.
  if [ ! -f "$EXAMPLES/03_cli_test.ruchy" ]; then
    echo "FAIL: missing $EXAMPLES/03_cli_test.ruchy" >&2
    exit 1
  fi
  verify_dir "$EXAMPLES" 4
fi
