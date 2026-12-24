#!/usr/bin/env bash
set -euo pipefail

RUCHY="${RUCHY:-ruchy}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLES="${1:-$ROOT/examples}"

verify_dir() {
  local dir="$1"
  local min="${2:-1}"
  local count=0
  local f got want

  for f in "$dir"/*.ruchy; do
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
  done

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

# Every {{#include}} target in the chapters must exist; mdbook build does not fail
# on a missing one. A ":anchor" or ":10:20" suffix is not part of the path.
check_includes() {
  local src="$1"
  local md target count=0
  for md in "$src"/*.md; do
    [ -e "$md" ] || continue
    while IFS= read -r target; do
      count=$((count + 1))
      if [ ! -f "$src/$target" ]; then
        echo "FAIL: $md includes missing file $target" >&2
        return 1
      fi
    done < <(grep -oE '\{\{[[:space:]]*#include[[:space:]]+[^}]+\}\}' "$md" |
      sed -E 's/^.*#include[[:space:]]+//; s/[[:space:]]*\}\}$//; s/:.*$//')
  done
  if [ "$count" -eq 0 ]; then
    echo "FAIL: no {{#include}} in $src/*.md (anti-vacuity)" >&2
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
