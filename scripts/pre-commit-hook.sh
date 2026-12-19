#!/usr/bin/env bash
# Pre-commit hook for Ruchy CLI Tools Book
# Enforces EXTREME TDD quality standards (fail-closed, anti-vacuous, self-tested).
# NEVER bypass with --no-verify (FORBIDDEN)

set -uo pipefail

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

run_self_test() {
    local st_dir
    st_dir="$(mktemp -d "${TMPDIR:-/tmp}/ruchy-cli-hook-selftest.XXXXXX")"
    local st_failed=0

    make_fixture() {
        local dir="$1"
        mkdir -p "$dir/examples/demo"
        printf 'fun main() {\n    println("ok")\n}' > "$dir/examples/demo/demo.ruchy"
        printf '@test("ok")\nfun test_ok() {\n    assert_eq(1 + 1, 2, "math")\n}\n' > "$dir/examples/demo/demo_test.ruchy"
    }

    # 1. Clean examples-only workspace must pass
    make_fixture "$st_dir/clean"
    if ! (cd "$st_dir/clean" && bash "$SCRIPT_PATH" >/dev/null 2>&1); then
        echo "SELF-TEST FAIL: clean workspace failed pre-commit hook" >&2
        st_failed=$((st_failed + 1))
    fi

    # 2. Empty workspace (0 .ruchy files) must fail (anti-vacuity)
    mkdir -p "$st_dir/empty/examples"
    if (cd "$st_dir/empty" && bash "$SCRIPT_PATH" >/dev/null 2>&1); then
        echo "SELF-TEST FAIL: 0 .ruchy files exited 0" >&2
        st_failed=$((st_failed + 1))
    fi

    # 3. Invalid syntax must fail Syntax check
    make_fixture "$st_dir/bad_syntax"
    printf 'fun broken( {\n' > "$st_dir/bad_syntax/examples/demo/demo.ruchy"
    local syn_out
    syn_out="$(cd "$st_dir/bad_syntax" && bash "$SCRIPT_PATH" 2>&1 || true)"
    if (cd "$st_dir/bad_syntax" && bash "$SCRIPT_PATH" >/dev/null 2>&1) \
        || ! printf '%s\n' "$syn_out" | grep -q "Syntax check FAILED"; then
        echo "SELF-TEST FAIL: invalid syntax was not caught" >&2
        st_failed=$((st_failed + 1))
    fi

    # 4. Lint issue must fail Lint check
    make_fixture "$st_dir/bad_lint"
    printf 'fun main() {\n    let unused_val = 42\n    println("ok")\n}\n' > "$st_dir/bad_lint/examples/demo/demo.ruchy"
    ruchy fmt "$st_dir/bad_lint/examples/demo/demo.ruchy" >/dev/null 2>&1 || true
    local lint_out
    lint_out="$(cd "$st_dir/bad_lint" && bash "$SCRIPT_PATH" 2>&1 || true)"
    if (cd "$st_dir/bad_lint" && bash "$SCRIPT_PATH" >/dev/null 2>&1) \
        || ! printf '%s\n' "$lint_out" | grep -q "Lint FAILED"; then
        echo "SELF-TEST FAIL: lint warning was not caught" >&2
        st_failed=$((st_failed + 1))
    fi

    # 5. Failing test must fail Fast tests check
    make_fixture "$st_dir/bad_test"
    printf '@test("fails")\nfun test_fail() {\n    assert_eq(1, 2, "boom")\n}\n' > "$st_dir/bad_test/examples/demo/demo_test.ruchy"
    if (cd "$st_dir/bad_test" && bash "$SCRIPT_PATH" >/dev/null 2>&1); then
        echo "SELF-TEST FAIL: failing test exited 0" >&2
        st_failed=$((st_failed + 1))
    fi

    # 6. Unformatted implementation file must fail Format check
    make_fixture "$st_dir/bad_fmt"
    printf 'fun main(){println("ok")}' > "$st_dir/bad_fmt/examples/demo/demo.ruchy"
    local fmt_out
    fmt_out="$(cd "$st_dir/bad_fmt" && bash "$SCRIPT_PATH" 2>&1 || true)"
    if (cd "$st_dir/bad_fmt" && bash "$SCRIPT_PATH" >/dev/null 2>&1) \
        || ! printf '%s\n' "$fmt_out" | grep -q "Format check FAILED"; then
        echo "SELF-TEST FAIL: unformatted file was not caught" >&2
        st_failed=$((st_failed + 1))
    fi

    # 7. SATD comment must fail SATD check
    make_fixture "$st_dir/bad_satd"
    printf '// %s: fix later\nfun main() {\n    println("ok")\n}\n' "TODO" > "$st_dir/bad_satd/examples/demo/demo.ruchy"
    local satd_out
    satd_out="$(cd "$st_dir/bad_satd" && bash "$SCRIPT_PATH" 2>&1 || true)"
    if (cd "$st_dir/bad_satd" && bash "$SCRIPT_PATH" >/dev/null 2>&1) \
        || ! printf '%s\n' "$satd_out" | grep -q "SATD markers found"; then
        echo "SELF-TEST FAIL: SATD marker was not caught" >&2
        st_failed=$((st_failed + 1))
    fi

    case "$st_dir" in
        ""|"/"|"/tmp"|"/home"|"/root") ;;
        *) rm -rf "${st_dir:?}" ;;
    esac

    if [ "$st_failed" -ne 0 ]; then
        echo "pre-commit-hook self-test: FAIL ($st_failed assertion(s) failed)" >&2
        return 1
    fi
    echo "pre-commit-hook self-test: PASS (7/7 assertions)"
    return 0
}

if [ "${1:-}" = "--self-test" ]; then
    run_self_test
    exit $?
fi

echo "================================================================"
echo "Pre-commit Quality Gates (Ruchy Project)"
echo "================================================================"
echo ""

FAILED=0

# ============================================================================
# 0. CHECK RUCHY INSTALLATION & DISCOVER FILES (ANTI-VACUOUS)
# ============================================================================
echo "0/7 Verifying Ruchy installation..."
if command -v ruchy >/dev/null 2>&1; then
    echo "    ✓ Ruchy is installed ($(ruchy --version))"
else
    echo "    ❌ Ruchy NOT installed"
    echo "    Install: cargo install ruchy"
    exit 1
fi

SEARCH_DIRS=()
for d in examples tests tools; do
    if [ -d "$d" ]; then
        SEARCH_DIRS+=("$d")
    fi
done

RUCHY_FILES=()
if [ "${#SEARCH_DIRS[@]}" -gt 0 ]; then
    while IFS= read -r f; do
        RUCHY_FILES+=("$f")
    done < <(find "${SEARCH_DIRS[@]}" -name "*.ruchy" -type f | sort)
fi

if [ "${#RUCHY_FILES[@]}" -eq 0 ]; then
    echo "    ❌ No .ruchy files found in examples/tests/tools (anti-vacuity gate)"
    exit 1
fi
echo "    ✓ Discovered ${#RUCHY_FILES[@]} .ruchy file(s)"
echo ""

# ============================================================================
# 1. FORMAT CHECK (Ruchy files; skip @test files because ruchy fmt strips @test)
# ============================================================================
echo "1/7 Checking Ruchy code formatting..."
FMT_CHECKED=0
FMT_FAIL=0
for f in "${RUCHY_FILES[@]}"; do
    if grep -qE '^[[:space:]]*@test' "$f" 2>/dev/null; then
        continue
    fi
    FMT_CHECKED=$((FMT_CHECKED + 1))
    if ! ruchy fmt --check "$f" >/dev/null 2>&1; then
        echo "    ❌ Needs formatting: $f"
        FMT_FAIL=$((FMT_FAIL + 1))
    fi
done
if [ "$FMT_CHECKED" -eq 0 ]; then
    echo "    ❌ Format check FAILED (0 non-@test .ruchy files checked; anti-vacuity gate)"
    FAILED=1
elif [ "$FMT_FAIL" -eq 0 ]; then
    echo "    ✓ Format check passed ($FMT_CHECKED files)"
else
    echo "    ❌ Format check FAILED ($FMT_FAIL/$FMT_CHECKED files)"
    echo "    Run: make format"
    FAILED=1
fi
echo ""

# ============================================================================
# 2. LINT CHECK (Ruchy files)
# ============================================================================
echo "2/7 Running Ruchy lint..."
LINT_FAIL=0
for f in "${RUCHY_FILES[@]}"; do
    lint_out=""
    lint_rc=0
    lint_out="$(ruchy lint "$f" 2>&1)" || lint_rc=$?
    if [ "$lint_rc" -ne 0 ] || printf '%s\n' "$lint_out" | grep -qiE '(warning[[:space:]]*-|error[[:space:]]*-|found [1-9][0-9]* issue)'; then
        echo "    ❌ Lint issues in: $f"
        LINT_FAIL=$((LINT_FAIL + 1))
    fi
done
if [ "$LINT_FAIL" -eq 0 ]; then
    echo "    ✓ Lint passed (${#RUCHY_FILES[@]} files)"
else
    echo "    ❌ Lint FAILED ($LINT_FAIL/${#RUCHY_FILES[@]} files)"
    echo "    Run: make lint"
    FAILED=1
fi
echo ""

# ============================================================================
# 3. SYNTAX CHECK (Ruchy files)
# ============================================================================
echo "3/7 Checking Ruchy syntax..."
SYNTAX_FAIL=0
for f in "${RUCHY_FILES[@]}"; do
    if ! ruchy check "$f" >/dev/null 2>&1; then
        echo "    ❌ Syntax error in: $f"
        SYNTAX_FAIL=$((SYNTAX_FAIL + 1))
    fi
done
if [ "$SYNTAX_FAIL" -eq 0 ]; then
    echo "    ✓ Syntax check passed (${#RUCHY_FILES[@]} files)"
else
    echo "    ❌ Syntax check FAILED ($SYNTAX_FAIL/${#RUCHY_FILES[@]} files)"
    echo "    Run: ruchy check <file>"
    FAILED=1
fi
echo ""

# ============================================================================
# 4. FAST TESTS (All *_test.ruchy files across examples/ and tests/)
# ============================================================================
echo "4/7 Running fast tests..."
TEST_FILES=()
for f in "${RUCHY_FILES[@]}"; do
    case "$f" in
        *_test.ruchy) TEST_FILES+=("$f") ;;
    esac
done

if [ "${#TEST_FILES[@]}" -eq 0 ]; then
    echo "    ❌ No *_test.ruchy files found (anti-vacuity gate)"
    FAILED=1
else
    TEST_FAIL=0
    for tf in "${TEST_FILES[@]}"; do
        if ! ruchy test "$tf" >/dev/null 2>&1; then
            echo "    ❌ Test FAILED: $tf"
            TEST_FAIL=$((TEST_FAIL + 1))
        fi
    done
    if [ "$TEST_FAIL" -eq 0 ]; then
        echo "    ✓ Fast tests passed (${#TEST_FILES[@]} test files)"
    else
        echo "    ❌ Tests FAILED ($TEST_FAIL/${#TEST_FILES[@]} test files)"
        echo "    Run: make test-fast"
        FAILED=1
    fi
fi
echo ""

# ============================================================================
# 5. EXAMPLE TESTS INVENTORY
# ============================================================================
echo "5/7 Checking example tests..."
EXAMPLE_TESTS=()
for tf in "${TEST_FILES[@]}"; do
    case "$tf" in
        examples/*) EXAMPLE_TESTS+=("$tf") ;;
    esac
done
if [ "${#EXAMPLE_TESTS[@]}" -gt 0 ]; then
    echo "    ✓ Example tests verified (${#EXAMPLE_TESTS[@]} files)"
else
    echo "    ❌ No example test files found under examples/"
    FAILED=1
fi
echo ""

# ============================================================================
# 6. SATD CHECK (Zero TODO/FIXME/HACK tolerance) - Ruchy files
# ============================================================================
echo "6/7 Checking for SATD markers in Ruchy files..."
SATD_MATCHES="$(grep -rnE '\b(TODO|FIXME|HACK)\b' "${RUCHY_FILES[@]}" 2>/dev/null || true)"
if [ -n "$SATD_MATCHES" ]; then
    printf '%s\n' "$SATD_MATCHES" | head -5
    echo "    ❌ SATD markers found (TODO/FIXME/HACK) in .ruchy files"
    echo "    These are FORBIDDEN. Create GitHub issues instead."
    FAILED=1
else
    echo "    ✓ No SATD markers found in Ruchy files"
fi
echo ""

# ============================================================================
# 7. TDD VERIFICATION (Commit message check)
# ============================================================================
echo "7/7 Verifying TDD workflow..."
if [ -f .git/COMMIT_EDITMSG ]; then
    COMMIT_MSG="$(cat .git/COMMIT_EDITMSG)"
    if printf '%s\n' "$COMMIT_MSG" | grep -qE "^(RED|GREEN|REFACTOR|PROPERTY|QUALIFY|DOCS|INFRA|FIX):"; then
        echo "    ✓ TDD commit message format detected"
    else
        echo "    ⚠ Commit message should follow TDD format:"
        echo "       RED:, GREEN:, REFACTOR:, PROPERTY:, QUALIFY:"
        echo "       DOCS:, INFRA:, FIX:"
    fi
else
    echo "    ⚠ Cannot verify commit message (not available yet)"
fi
echo ""

# ============================================================================
# FINAL RESULT
# ============================================================================
echo "================================================================"
if [ "$FAILED" -eq 1 ]; then
    echo "❌ PRE-COMMIT CHECKS FAILED"
    echo "================================================================"
    echo ""
    echo "Fix the issues above and try again."
    echo ""
    echo "IMPORTANT: NEVER use 'git commit --no-verify'"
    echo "This bypasses quality gates and is STRICTLY FORBIDDEN."
    echo ""
    exit 1
else
    echo "✓ ALL PRE-COMMIT CHECKS PASSED"
    echo "================================================================"
    echo ""
    echo "Proceeding with commit..."
    echo ""
    exit 0
fi
