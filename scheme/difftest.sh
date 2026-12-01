#!/bin/bash
# Python 原型と Scheme 核の判定一致を確かめる
set -u
fail=0
KF=/tmp/kernel-full.scm
cat scheme/sha256.scm scheme/kernel.scm > $KF
rm -rf /tmp/dt-py /tmp/dt-sc; mkdir -p /tmp/dt-py /tmp/dt-sc
python3 ratchet.py compile examples/gateway.rat --out /tmp/dt-py >/dev/null 2>&1
scheme/rscheme $KF examples/gateway.rat /tmp/dt-sc > /tmp/sc.out 2>&1
python3 -c "import json; [print('CHECK '+c) for c in sorted(json.load(open('/tmp/dt-py/ratchet-state.json'))['checks'])]" | sort > /tmp/py.checks
grep '^CHECK ' /tmp/sc.out | sort > /tmp/sc.checks
cmp -s /tmp/py.checks /tmp/sc.checks && echo "OK checks set" || { echo "NG checks set"; fail=1; }
python3 - <<'PY' > /tmp/py.cage
import json
c = json.load(open('/tmp/dt-py/cage.json'))
for name in sorted(c['codes']):
    v = c['codes'][name]; a = v['allow']
    fs = ','.join(a['fs_write']) or '-'
    net = ','.join(f"{n['host']}:{n['port']}" for n in a['net_out']) or '-'
    ex = ','.join(a['exec']) or '-'
    heap = a['heap_max'] if a['heap_max'] is not None else '-'
    print(f"CAGE {name} eff={v['effective_risk']} up-to={v['up_to']} fs={fs} net={net} exec={ex} heap={heap}")
    for t in sorted(c['touch_matrix'][name]):
        print(f"MATRIX {name} {t} {'ok' if c['touch_matrix'][name][t] == 'allow' else 'ng'}")
PY
grep -E '^(CAGE|MATRIX) ' /tmp/sc.out | sort > /tmp/sc.cage
sort /tmp/py.cage > /tmp/py.cage.s
cmp -s /tmp/py.cage.s /tmp/sc.cage && echo "OK cage+matrix" || { echo "NG cage+matrix"; fail=1; }
fp_sc=$(grep '^FINGERPRINT ' /tmp/sc.out | cut -d' ' -f2)
fp_real=$(sha256sum examples/gateway.rat | cut -d' ' -f1)
[ "$fp_sc" = "$fp_real" ] && echo "OK fingerprint" || { echo "NG fingerprint"; fail=1; }
grep '^- ' /tmp/dt-py/report.md | sort > /tmp/py.rep; grep '^- ' /tmp/dt-sc/report.md | sort > /tmp/sc.rep
cmp -s /tmp/py.rep /tmp/sc.rep && echo "OK report" || { echo "NG report"; fail=1; }
diff <(grep '^| ' /tmp/dt-py/ledger.md | sort) <(grep '^| ' /tmp/dt-sc/ledger.md | sort) >/dev/null \
  && echo "OK ledger" || { echo "NG ledger"; fail=1; }
python3 ratchet.py compile tests/removed.rat --out /tmp/dt-py >/dev/null 2>&1; pyrc=$?
scheme/rscheme $KF tests/removed.rat /tmp/dt-sc >/dev/null 2>&1; scrc=$?
[ "$pyrc" = 1 ] && [ "$scrc" = 1 ] && echo "OK removed (both violation)" || { echo "NG removed py=$pyrc sc=$scrc"; fail=1; }
python3 ratchet.py compile tests/replaced.rat --out /tmp/dt-py >/dev/null 2>&1; pyrc=$?
scheme/rscheme $KF tests/replaced.rat /tmp/dt-sc >/dev/null 2>&1; scrc=$?
[ "$pyrc" = 0 ] && [ "$scrc" = 0 ] && echo "OK replaced (both pass)" || { echo "NG replaced py=$pyrc sc=$scrc"; fail=1; }
scheme/rscheme scheme/gen.scm examples/gateway.rat /tmp/ratchet_cage.h >/dev/null 2>&1
cat > /tmp/test_cage.c <<'C'
#include <stdio.h>
#include <assert.h>
#include "ratchet_cage.h"
int main(void) {
    assert(ratchet_can_touch("relay-daemon", "edge-gateway") == 1);
    assert(ratchet_can_touch("relay-daemon", "production-service") == 0);
    assert(ratchet_can_touch("deploy-helper", "edge-gateway") == 0);
    assert(RATCHET_CODE_EFF[ratchet_code_index("deploy-helper")] == 2);
    printf("c-ok\n"); return 0;
}
C
gcc -I/tmp -o /tmp/test_cage /tmp/test_cage.c 2>/dev/null && /tmp/test_cage | grep -q c-ok \
  && echo "OK C generation" || { echo "NG C generation"; fail=1; }
printf '(+ 1 2)\n' | scheme/rscheme | grep -q 'rscheme> 3' && echo "OK repl" || { echo "NG repl"; fail=1; }
exit $fail
