#!/usr/bin/env bash
# RED/GREEN test suite for ruchy-cli-tools-book pre-commit-hook.sh and Makefile gates.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ruchy-cli-gate-tests.XXXXXX")"
cleanup() {
    case "${WORK_DIR:-}" in
        ""|"/"|"/tmp"|"/home"|"/root") return 0 ;;
    esac
    if [ -d "$WORK_DIR" ]; then
        rm -rf "${WORK_DIR:?}"
    fi
}
trap cleanup EXIT

PASSED=0
FAILED=0

assert_fails() {
    local label="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        echo "FAIL: expected non-zero exit for: $label"
        FAILED=$((FAILED + 1))
    else
        echo "PASS: $label"
        PASSED=$((PASSED + 1))
    fi
}

assert_passes() {
    local label="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        echo "PASS: $label"
        PASSED=$((PASSED + 1))
    else
        echo "FAIL: expected exit 0 for: $label"
        FAILED=$((FAILED + 1))
    fi
}

make_clean_ws() {
    local dir="$1"
    mkdir -p "$dir/examples/demo" "$dir/tests" "$dir/tools"
    printf 'fun main() {\n    println("ok")\n}' > "$dir/examples/demo/demo.ruchy"
    printf '@test("ok")\nfun test_ok() {\n    assert_eq(1 + 1, 2, "math")\n}\n' > "$dir/examples/demo/demo_test.ruchy"
}

# 1. pre-commit-hook.sh must PASS on a clean workspace (even when tests/ and tools/ do not exist!)
CLEAN_NO_TESTS="$WORK_DIR/clean_only_examples"
mkdir -p "$CLEAN_NO_TESTS/examples/demo"
printf 'fun main() {\n    println("ok")\n}' > "$CLEAN_NO_TESTS/examples/demo/demo.ruchy"
printf '@test("ok")\nfun test_ok() {\n    assert_eq(1 + 1, 2, "math")\n}\n' > "$CLEAN_NO_TESTS/examples/demo/demo_test.ruchy"
assert_passes "pre-commit-hook passes on clean examples-only workspace (no false SATD or missing-dir fail)" \
    bash -c 'cd "$1" && bash "$2"' _ "$CLEAN_NO_TESTS" "$REPO_ROOT/scripts/pre-commit-hook.sh"

# 2. pre-commit-hook.sh must FAIL on invalid syntax even when tests/ and tools/ exist (find -exec \; silent-pass trap!)
BAD_SYNTAX="$WORK_DIR/bad_syntax"
make_clean_ws "$BAD_SYNTAX"
printf 'fun broken( {\n' > "$BAD_SYNTAX/examples/demo/demo.ruchy"
BAD_SYNTAX_OUT="$(cd "$BAD_SYNTAX" && bash "$REPO_ROOT/scripts/pre-commit-hook.sh" 2>&1 || true)"
if printf '%s\n' "$BAD_SYNTAX_OUT" | grep -q "Syntax check FAILED"; then
    echo "PASS: pre-commit-hook syntax gate detects invalid syntax (not swallowed by find -exec)"
    PASSED=$((PASSED + 1))
else
    echo "FAIL: pre-commit-hook syntax gate silently passed invalid syntax"
    FAILED=$((FAILED + 1))
fi

# 3. pre-commit-hook.sh must FAIL on lint issues even when tests/ and tools/ exist
BAD_LINT="$WORK_DIR/bad_lint"
make_clean_ws "$BAD_LINT"
printf 'fun main() {\n    let unused_val = 42\n    println("ok")\n}' > "$BAD_LINT/examples/demo/demo.ruchy"
BAD_LINT_OUT="$(cd "$BAD_LINT" && bash "$REPO_ROOT/scripts/pre-commit-hook.sh" 2>&1 || true)"
if printf '%s\n' "$BAD_LINT_OUT" | grep -q "Lint FAILED"; then
    echo "PASS: pre-commit-hook lint gate detects lint warnings/errors"
    PASSED=$((PASSED + 1))
else
    echo "FAIL: pre-commit-hook lint gate silently passed lint warnings/errors"
    FAILED=$((FAILED + 1))
fi

# 4. pre-commit-hook.sh must FAIL on failing example tests
BAD_TEST="$WORK_DIR/bad_test"
make_clean_ws "$BAD_TEST"
printf '@test("fails")\nfun test_fail() {\n    assert_eq(1, 2, "boom")\n}' > "$BAD_TEST/examples/demo/demo_test.ruchy"
assert_fails "pre-commit-hook fails when example *_test.ruchy fails" \
    bash -c 'cd "$1" && bash "$2"' _ "$BAD_TEST" "$REPO_ROOT/scripts/pre-commit-hook.sh"

# 5. pre-commit-hook.sh anti-vacuity: 0 .ruchy files MUST fail
EMPTY_WS="$WORK_DIR/empty_ws"
mkdir -p "$EMPTY_WS/examples" "$EMPTY_WS/tests" "$EMPTY_WS/tools"
assert_fails "pre-commit-hook rejects 0 .ruchy files (anti-vacuity)" \
    bash -c 'cd "$1" && bash "$2"' _ "$EMPTY_WS" "$REPO_ROOT/scripts/pre-commit-hook.sh"

# 6. pre-commit-hook.sh --self-test passes
HOOK_ST_OUT="$(bash "$REPO_ROOT/scripts/pre-commit-hook.sh" --self-test 2>&1 || true)"
if bash "$REPO_ROOT/scripts/pre-commit-hook.sh" --self-test >/dev/null 2>&1 \
    && printf '%s\n' "$HOOK_ST_OUT" | grep -q "pre-commit-hook self-test: PASS"; then
    echo "PASS: pre-commit-hook --self-test passes"
    PASSED=$((PASSED + 1))
else
    echo "FAIL: pre-commit-hook --self-test failed"
    FAILED=$((FAILED + 1))
fi

# 7. Makefile test-fast must fail on failing example tests (not swallow with || echo)
MK_BAD_TEST="$WORK_DIR/mk_bad_test"
make_clean_ws "$MK_BAD_TEST"
cp "$REPO_ROOT/Makefile" "$MK_BAD_TEST/Makefile"
printf '@test("fails")\nfun test_fail() {\n    assert_eq(1, 2, "boom")\n}' > "$MK_BAD_TEST/examples/demo/demo_test.ruchy"
assert_fails "Makefile test-fast fails closed on failing *_test.ruchy" \
    make -C "$MK_BAD_TEST" test-fast

# 8. Makefile lint must fail on lint warnings/errors (not swallow with || true)
MK_BAD_LINT="$WORK_DIR/mk_bad_lint"
make_clean_ws "$MK_BAD_LINT"
cp "$REPO_ROOT/Makefile" "$MK_BAD_LINT/Makefile"
printf 'fun main() {\n    let unused_val = 42\n    println("ok")\n}' > "$MK_BAD_LINT/examples/demo/demo.ruchy"
assert_fails "Makefile lint fails closed on lint warnings/errors" \
    make -C "$MK_BAD_LINT" lint

# 9. Makefile test-fast passes on the real repository examples
assert_passes "Makefile test-fast passes on real ruchy-cli-tools-book examples" \
    make -C "$REPO_ROOT" test-fast

echo ""
echo "CLI tools book gate test summary: $PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
