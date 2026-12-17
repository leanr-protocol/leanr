#!/usr/bin/env bash
# Independent kernel replay of the leanr proofs, plus the axiom and source hygiene audit.
#
# 1. builds LeanrProofs (Lean 4.36.0, pinned by lean-toolchain);
# 2. runs Lean's own kernel checker `leanchecker --fresh` on LeanrProofs, which
#    re-checks every declaration of every LeanrProofs module from scratch in a
#    fresh environment, without trusting the stored .olean check results;
# 3. runs the axiom audit (LeanrProofs/Audit.lean) and checks:
#      - 389 audited theorems, 0 sorryAx;
#      - every audited theorem uses only propext, Classical.choice, Quot.sound;
# 4. scans the Lean sources for `sorry`, `axiom`, `native_decide`,
#    `implemented_by`, `extern` and `unsafe` declarations.
#
# Usage: ./scripts/replay-proofs.sh
# Exit code 0 only if every check passes. The kernel replay takes several minutes.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0

echo "== build LeanrProofs"
LEAN_NUM_THREADS=${LEAN_NUM_THREADS:-1} lake build LeanrProofs || { echo "FAIL: proof build"; exit 1; }

echo "== leanchecker --fresh LeanrProofs"
start=$(date +%s)
if lake env leanchecker --fresh LeanrProofs; then
  echo "OK: leanchecker --fresh accepted every LeanrProofs module ($(( $(date +%s) - start ))s)"
else
  echo "FAIL: leanchecker --fresh rejected a module"; fail=1
fi

echo "== axiom audit"
lake env lean LeanrProofs/Audit.lean > audit.txt || { echo "FAIL: audit run"; fail=1; }
n=$(grep -c "depends on axioms\|does not depend" audit.txt)
sorry=$(grep -c sorryAx audit.txt)
echo "audited theorems: $n, lines mentioning sorryAx: $sorry"
[ "$n" = "389" ] || { echo "FAIL: expected 389 audited theorems"; fail=1; }
[ "$sorry" = "0" ] || { echo "FAIL: sorryAx found"; fail=1; }
# collect every axiom name that appears
others=$(grep -o "depends on axioms: \[.*\]" audit.txt | sed 's/depends on axioms: \[//; s/\]//' | tr ',' '\n' | sed 's/^ *//; s/ *$//' | sort -u | grep -v -x -e propext -e Classical.choice -e Quot.sound || true)
if [ -n "$others" ]; then echo "FAIL: other axioms: $others"; fail=1; else echo "OK: only propext, Classical.choice, Quot.sound (or no axioms)"; fi
grep -o "depends on axioms: \[.*\]" audit.txt | sort | uniq -c | sed 's/^/  /'
printf '  %s no axioms\n' "$(grep -c 'does not depend on any axioms' audit.txt)"

echo "== source hygiene"
hits=$(grep -rnE '(^|[^A-Za-z_.])(sorry|axiom|native_decide|implemented_by|unsafe)([^A-Za-z_]|$)|@\[extern' Leanr LeanrProofs Leanr.lean LeanrProofs.lean | grep -v 'LeanrProofs/Audit.lean:1:' || true)
if [ -n "$hits" ]; then echo "FAIL: hygiene hits:"; echo "$hits"; fail=1; else echo "OK: no sorry, axiom, native_decide, implemented_by, extern or unsafe in the Lean sources"; fi

if [ "$fail" = "0" ]; then echo "OK: proof replay passed"; else echo "FAILED: proof replay"; fi
exit $fail
