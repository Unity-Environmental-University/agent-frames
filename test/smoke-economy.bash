#!/usr/bin/env bash
# Contract smoke test for `frame-economy` (the mineral ledger + gates).
#
# Asserts the honesty invariants hardened this session: deposits accrue, the
# spend gate REFUSES below zero (the back-door that was closed), greenlight is
# a banded grant not a sized deposit, and the balance is a faithful sum of the
# append-only ledger. Each test drives the real CLI in an isolated session.
#
# Usage: bash test/smoke-economy.bash    Exits 0 on full pass.

set -u  # not -e: economy returns 1/2 for intended refusals, not test failures

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ECON="$ROOT/bin/frame-economy"
SESS="smoke-econ-$$-$(date +%s)"
STATE="$HOME/.agent_frames/$SESS"
export AGENT_FRAMES_SESSION="$SESS"

cleanup() { rm -f "$STATE".* 2>/dev/null; }
trap cleanup EXIT

PASS=0; FAIL=0
check() { local d="$1" e="$2" g="$3"
  if [[ "$g" == *"$e"* ]]; then echo "  ✓ $d"; PASS=$((PASS+1))
  else echo "  ✗ $d"; echo "    expected: $e"; echo "    got: $g"; FAIL=$((FAIL+1)); fi; }
check_exit() { local d="$1" w="$2" g="$3"
  if [[ "$g" == "$w" ]]; then echo "  ✓ $d (exit $g)"; PASS=$((PASS+1))
  else echo "  ✗ $d — expected exit $w, got $g"; FAIL=$((FAIL+1)); fi; }

echo "contract smoke test for $ECON"
echo "session: $SESS"
echo

echo "=== empty ledger starts at zero ==="
out=$("$ECON" minerals 2>&1)
check "fresh balance is 0" "minerals: 0" "$out"

echo "=== deposit accrues ==="
out=$("$ECON" deposit 4 chore "did a thing" 2>&1)
check "deposit reports new balance" "balance: 4" "$out"
out=$("$ECON" deposit 0 chore "zero" 2>&1); code=$?
check "non-positive deposit refused" "must be positive" "$out"
check_exit "zero deposit" 1 "$code"

echo "=== spend within balance ==="
out=$("$ECON" spend 3 zergling "build feature" 2>&1)
check "spend reports new balance" "balance: 1" "$out"

echo "=== spend gate REFUSES below zero (the closed back-door) ==="
out=$("$ECON" spend 5 zergling "overspend" 2>&1); code=$?
check "over-balance spend refused" "We Require More Minerals" "$out"
check_exit "over-balance spend" 2 "$code"
# and it did NOT mutate the ledger — balance still 1
out=$("$ECON" minerals 2>&1)
check "refused spend left balance untouched" "minerals: 1" "$out"

echo "=== greenlight is a banded grant, not a sized deposit ==="
out=$("$ECON" greenlight "authorized build" 2>&1)
check "default grant is 5" "+5 minerals granted" "$out"
out=$("$ECON" greenlight 7 "too big" 2>&1); code=$?
check "out-of-band grant refused" "banded 3–5" "$out"
check_exit "out-of-band greenlight" 1 "$code"
out=$("$ECON" greenlight 2>&1); code=$?
check "greenlight without note refused" "need <what-was-authorized>" "$out"
check_exit "noteless greenlight" 1 "$code"

echo "=== balance is a faithful sum (4 -3 +5 = 6) ==="
out=$("$ECON" minerals 2>&1)
check "balance sums the ledger" "minerals: 6" "$out"

echo "=== clean exit on read commands ==="
"$ECON" minerals >/dev/null 2>&1;   check_exit "minerals exits clean" 0 "$?"
"$ECON" ledger >/dev/null 2>&1;     check_exit "ledger exits clean"   0 "$?"
"$ECON" ling-types >/dev/null 2>&1; check_exit "ling-types clean"     0 "$?"

echo
echo "═══════════════════════════════════════════"
echo "  pass: $PASS  fail: $FAIL"
echo "═══════════════════════════════════════════"
[[ "$FAIL" -eq 0 ]]
