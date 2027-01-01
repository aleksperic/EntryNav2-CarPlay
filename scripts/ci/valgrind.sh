#!/bin/sh
# Build every test binary with debug info and run it under Valgrind memcheck.
# Fails on any test failure and on any Valgrind error, including definite and
# indirect memory leaks (--errors-for-leak-kinds=definite,indirect).
#
# Usage:
#   sh scripts/ci/valgrind.sh
#   VALGRIND_TARGETS="test_bigint test_rtsp_message" sh scripts/ci/valgrind.sh
#
# Environment overrides (all optional):
#   VALGRIND_BIN     valgrind executable (default: valgrind from PATH)
#   VALGRIND_FLAGS   memcheck flags (default: full leak check failing on definite/indirect leaks,
#                    --fair-sched=yes, --error-exitcode=99)
#   VALGRIND_TARGETS space-separated test names to run (e.g. "test_bigint"; default: all)
#   CXX CC AR        compilers / archiver passed to make
#   CXXFLAGS CFLAGS  replace the default debug flags entirely
#   BUILD_DIR        make BUILD_DIR (default build/valgrind)
#   LOG_DIR          where build.log / tests.log / summary.txt and per-test logs go
#                    (default build/valgrind-logs)
#   JOBS             parallel make jobs (default: nproc)
#   TEST_TIMEOUT     seconds per test binary when `timeout` exists (default 1800)

set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"

: "${CXX:=g++}"
: "${CC:=gcc}"
: "${AR:=ar}"
: "${BUILD_DIR:=build/valgrind}"
: "${LOG_DIR:=build/valgrind-logs}"
: "${VALGRIND_BIN:=valgrind}"
# --fair-sched=yes keeps Valgrind from starving reactor/worker threads (cross-thread tests time
# out and spin forever without it).
: "${VALGRIND_FLAGS:=--leak-check=full --show-leak-kinds=definite,indirect --errors-for-leak-kinds=definite,indirect --fair-sched=yes --error-exitcode=99}"
: "${VALGRIND_TARGETS:=}"
: "${TEST_TIMEOUT:=1800}"
# Debug info makes the leak stack traces name source files and lines.
: "${CXXFLAGS:=-std=gnu++0x -O2 -g -Wall -Wextra -Werror}"
: "${CFLAGS:=-std=c99 -O2 -g -Wall -Wextra}"
if [ -z "${JOBS:-}" ]; then
    JOBS=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
fi

if ! command -v "$VALGRIND_BIN" >/dev/null 2>&1; then
    echo "::error::valgrind not found: $VALGRIND_BIN" >&2
    echo "install it (Debian/Ubuntu: apt-get install valgrind) or set VALGRIND_BIN" >&2
    exit 1
fi

mkdir -p "$LOG_DIR"
BUILD_LOG="$LOG_DIR/build.log"
TEST_LOG="$LOG_DIR/tests.log"
SUMMARY="$LOG_DIR/summary.txt"
: > "$BUILD_LOG"
: > "$TEST_LOG"
: > "$SUMMARY"

section() {
    echo
    echo "=================================================================="
    echo "== $*"
    echo "=================================================================="
}

section "Environment (valgrind)"
echo "uname -a      : $(uname -a)"
echo "valgrind      : $VALGRIND_BIN ($(command -v "$VALGRIND_BIN"))"
"$VALGRIND_BIN" --version | head -n 1
echo "CXX           : $CXX ($(command -v "$CXX" || echo 'NOT FOUND'))"
echo "BUILD_DIR     : $BUILD_DIR"
echo "LOG_DIR       : $LOG_DIR"
echo "CXXFLAGS      : $CXXFLAGS"
echo "CFLAGS        : $CFLAGS"
echo "VALGRIND_FLAGS: $VALGRIND_FLAGS"
echo "JOBS          : $JOBS"
echo "TEST_TIMEOUT  : $TEST_TIMEOUT"

# ---------------------------------------------------------------- build
section "Build (make -k: every error is reported before failing)"
# A clean build dir: make does not track CXXFLAGS/CXX changes, and the -g debug info this
# script promises must never come from a stale object built without it.
rm -rf "$BUILD_DIR"
set -- CXX="$CXX" CC="$CC" AR="$AR" BUILD_DIR="$BUILD_DIR" \
       CXXFLAGS="$CXXFLAGS" CFLAGS="$CFLAGS"
if [ -n "$VALGRIND_TARGETS" ]; then
    # Only the requested test binaries (+ their libraries) are needed.
    TARGETS=""
    for t in $VALGRIND_TARGETS; do
        TARGETS="$TARGETS $BUILD_DIR/$t"
    done
else
    TARGETS="tests"
fi
echo "+ make -k -j$JOBS $* $TARGETS"

# No pipefail in POSIX sh: carry make's exit code out of the pipeline through a file.
RC_FILE="$LOG_DIR/.make_rc"
{ rc=0; make -k -j"$JOBS" "$@" $TARGETS || rc=$?; echo "$rc" > "$RC_FILE"; } 2>&1 | tee "$BUILD_LOG"
BUILD_RC=$(cat "$RC_FILE")
rm -f "$RC_FILE"

nerr=$(grep -c 'error:' "$BUILD_LOG" || true)
echo
echo "build: make exit code $BUILD_RC, $nerr 'error:' lines (full log: $BUILD_LOG)"

# ---------------------------------------------------------------- tests
section "Run test binaries under Valgrind memcheck"
TIMEOUT_CMD=
if command -v timeout >/dev/null 2>&1; then TIMEOUT_CMD="timeout $TEST_TIMEOUT"; fi

total=0
passed=0
failed=0
missing=0
printf '%-28s %-10s %8s  %s\n' "binary" "result" "seconds" "harness summary / valgrind" >> "$SUMMARY"
for src in tests/test_*.cpp; do
    [ -e "$src" ] || continue
    name=$(basename "$src" .cpp)
    if [ -n "$VALGRIND_TARGETS" ]; then
        case " $VALGRIND_TARGETS " in
            *" $name "*) : ;;
            *) continue ;;
        esac
    fi
    bin="$BUILD_DIR/$name"
    total=$((total + 1))
    if [ ! -f "$bin" ]; then
        echo "==> $bin: MISSING (did not build)"
        printf '%-28s %-10s %8s  %s\n' "$name" "MISSING" "-" "build failed" >> "$SUMMARY"
        missing=$((missing + 1))
        continue
    fi
    vg_log="$LOG_DIR/$name.valgrind.log"
    out="$LOG_DIR/$name.out"
    case "$bin" in
        /*) bin_abs="$bin" ;;
        *) bin_abs="$ROOT/$bin" ;;
    esac
    echo "==> $VALGRIND_BIN $bin_abs" | tee -a "$TEST_LOG"
    start=$(date +%s)
    set +e
    # Absolute path on purpose: some Valgrind builds reject writing any existing relative path
    # when the client executable itself was named by a relative path.
    # shellcheck disable=SC2086  # TIMEOUT_CMD / VALGRIND_FLAGS are intentionally word-split
    $TIMEOUT_CMD "$VALGRIND_BIN" $VALGRIND_FLAGS --log-file="$vg_log" "$bin_abs" > "$out" 2>&1
    rc=$?
    set -e
    end=$(date +%s)
    cat "$out"
    cat "$out" >> "$TEST_LOG"
    line=$(grep -E '^test_[A-Za-z0-9_]*: [0-9]+/[0-9]+ passed' "$out" | tail -n 1 || true)
    if [ -z "$line" ]; then
        line=$(grep -v '^[[:space:]]*$' "$out" | tail -n 1 | tr -d '\r' || true)
    fi
    if [ "$rc" -eq 0 ]; then
        result=PASS
        passed=$((passed + 1))
    else
        if [ "$rc" -eq 99 ]; then
            result=VG_FAIL
        elif [ "$rc" -eq 124 ] && [ -n "$TIMEOUT_CMD" ]; then
            result=TIMEOUT
        else
            result="FAIL($rc)"
        fi
        failed=$((failed + 1))
        echo "--- $name valgrind log (last 40 lines): $vg_log"
        tail -n 40 "$vg_log" 2>/dev/null || true
    fi
    printf '%-28s %-10s %8s  %s\n' "$name" "$result" "$((end - start))" "${line:-<no summary line>}" >> "$SUMMARY"
done

{
    echo
    echo "binaries: $total, passed: $passed, failed: $failed, missing: $missing; make exit: $BUILD_RC"
} >> "$SUMMARY"
section "Summary (valgrind)"
cat "$SUMMARY"

if [ "$total" -eq 0 ]; then
    echo "::error::no test binaries selected"
    exit 1
fi
if [ "$BUILD_RC" -ne 0 ] || [ "$failed" -ne 0 ] || [ "$missing" -ne 0 ]; then
    echo "::error::valgrind: build or tests FAILED (see summary above and $LOG_DIR)"
    exit 1
fi
echo "valgrind: all $total test binaries passed under Valgrind (leaks checked)"
