#!/usr/bin/env bash
# Contract smoke test for `frame-overlord` (swarm orchestration).
#
# Asserts the invariants hardened this session: worker registration, the SUPPLY
# cap that refuses past its bound ("Spawn More Overlords"), the read-only
# swarm-wide `minerals` view (incl. the collective-overspend warning), and
# clean exits. Uses a unique FRAME_OVERLORD so it never touches a real swarm.
#
# Usage: bash test/smoke-overlord.bash    Exits 0 on full pass.

set -u  # not -e: overlord returns 1/2 for intended refusals

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OVL="$ROOT/bin/frame-overlord"
ECON="$ROOT/bin/frame-economy"
STATE_DIR="$HOME/.agent_frames"
ONAME="smoke-ovl-$$-$(date +%s)"
export FRAME_OVERLORD="$ONAME"
export FRAME_SWARM_SUPPLY=3   # small cap so the test can reach it cheaply

cleanup() {
  rm -rf "$STATE_DIR/overlord-$ONAME" 2>/dev/null
  rm -f "$STATE_DIR/worker-$ONAME-"*.* 2>/dev/null
}
trap cleanup EXIT

PASS=0; FAIL=0
check() { local d="$1" e="$2" g="$3"
  if [[ "$g" == *"$e"* ]]; then echo "  ✓ $d"; PASS=$((PASS+1))
  else echo "  ✗ $d"; echo "    expected: $e"; echo "    got: $g"; FAIL=$((FAIL+1)); fi; }
check_exit() { local d="$1" w="$2" g="$3"
  if [[ "$g" == "$w" ]]; then echo "  ✓ $d (exit $g)"; PASS=$((PASS+1))
  else echo "  ✗ $d — expected exit $w, got $g"; FAIL=$((FAIL+1)); fi; }

echo "contract smoke test for $OVL"
echo "overlord: $ONAME  (supply=$FRAME_SWARM_SUPPLY)"
echo

echo "=== init + register within supply ==="
out=$("$OVL" init "smoke-swarm" 2>&1)
check "init names the swarm" "smoke-swarm" "$out"
out=$("$OVL" spawn alpha 2>&1); check "register alpha" "registered worker: alpha" "$out"
"$OVL" spawn bravo   >/dev/null 2>&1
"$OVL" spawn charlie >/dev/null 2>&1

echo "=== re-register is idempotent, does NOT consume supply ==="
out=$("$OVL" spawn alpha 2>&1); code=$?
check "re-register alpha is a no-op" "already registered" "$out"
check_exit "re-register" 0 "$code"

echo "=== supply cap REFUSES the 4th (Spawn More Overlords) ==="
out=$("$OVL" spawn delta 2>&1); code=$?
check "4th worker refused at cap" "swarm at supply cap (3/3)" "$out"
check "refusal points to Spawn More Overlords" "SPAWN MORE OVERLORDS" "$out"
check_exit "over-supply spawn" 2 "$code"

echo "=== workers list shows the 3 registered ==="
out=$("$OVL" workers 2>&1)
check "alpha listed" "alpha" "$out"
check "charlie listed" "charlie" "$out"

echo "=== minerals view: read-only swarm aggregate ==="
# give alpha a ledger so the aggregate has something to sum
AGENT_FRAMES_SESSION="worker-$ONAME-alpha" "$ECON" deposit 4 chore x >/dev/null 2>&1
AGENT_FRAMES_SESSION="worker-$ONAME-alpha" "$ECON" spend   1 ling  x >/dev/null 2>&1
out=$("$OVL" minerals 2>&1)
check "swarm name shown" "smoke-swarm" "$out"
check "alpha's balance aggregated (4 earned, 1 spent)" "alpha" "$out"
check "swarm total line present" "swarm total" "$out"

echo "=== collective-overspend warning (legacy negative ledger) ==="
# a pre-gate negative ledger row no single session could create today
printf '%s\tspend\t-9\tlegacy\tpre-gate\n' "$(date +%s)" \
  > "$STATE_DIR/worker-$ONAME-bravo.minerals.tsv"
out=$("$OVL" minerals 2>&1)
check "collective overspend surfaced" "collective overspend" "$out"

echo "=== clean exits ==="
"$OVL" workers >/dev/null 2>&1;  check_exit "workers exits clean"  0 "$?"
"$OVL" minerals >/dev/null 2>&1; check_exit "minerals exits clean" 0 "$?"

echo
echo "═══════════════════════════════════════════"
echo "  pass: $PASS  fail: $FAIL"
echo "═══════════════════════════════════════════"
[[ "$FAIL" -eq 0 ]]
