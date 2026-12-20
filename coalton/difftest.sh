#!/bin/bash
# Coalton kernel vs Python prototype: effective risk, up-to
# and the touch matrix must agree on examples/gateway.rat.
# Also runs the propagation/monotonicity demo as a smoke test.
set -u
cd "$(dirname "$0")/.."
fail=0
rm -rf /tmp/dt-coalton-py; mkdir -p /tmp/dt-coalton-py
python3 ratchet.py compile examples/gateway.rat --out /tmp/dt-coalton-py >/dev/null 2>&1
python3 - <<'PY' > /tmp/py-coalton.cage
import json
c = json.load(open('/tmp/dt-coalton-py/cage.json'))
for name in sorted(c['codes']):
    v = c['codes'][name]
    print(f"CAGE {name} eff={v['effective_risk']} up-to={v['up_to']}")
    for t in sorted(c['touch_matrix'][name]):
        print(f"MATRIX {name} {t} {'ok' if c['touch_matrix'][name][t] == 'allow' else 'ng'}")
PY
sort /tmp/py-coalton.cage > /tmp/py-coalton.cage.s

. coalton/env.sh
# shellcheck disable=SC2086
$SBCL --non-interactive \
  --load "$QL_SETUP" \
  --eval '(ql:quickload :coalton :silent t)' \
  --load coalton/risk.lisp \
  --load coalton/propagation.lisp \
  --load coalton/monotonicity.lisp \
  --load coalton/core-demo.lisp \
  --load coalton/kernel.lisp \
  --eval '(ratchet-coalton:run-kernel "examples/gateway.rat")' \
  > /tmp/coalton.out 2>/tmp/coalton.err
rc=$?
grep -E '^(CAGE|MATRIX) ' /tmp/coalton.out | sort > /tmp/coalton.cage
if [ "$rc" = 0 ] && cmp -s /tmp/py-coalton.cage.s /tmp/coalton.cage; then
  echo "OK cage+matrix (coalton vs python)"
else
  echo "NG cage+matrix (coalton vs python) rc=$rc"
  diff /tmp/py-coalton.cage.s /tmp/coalton.cage || true
  tail -5 /tmp/coalton.err
  fail=1
fi

sh coalton/run-core.sh > /tmp/coalton-core.out 2>/tmp/coalton-core.err
if grep -q "effective app.*= high" /tmp/coalton-core.out \
   && grep -q "drop without retire: VIOLATION" /tmp/coalton-core.out \
   && grep -q "drop with retire+reason: PASS" /tmp/coalton-core.out; then
  echo "OK propagation+monotonicity demo"
else
  echo "NG propagation+monotonicity demo"
  tail -5 /tmp/coalton-core.err
  fail=1
fi
exit $fail
