#!/bin/sh
# Python 原型と Scheme 核の判定一致を確かめる（チェック／未カバー／檻／行列／指紋／C生成）
set -u
fail=0
KF=/tmp/kernel-full.scm
cat scheme/sha256.scm scheme/kernel.scm > $KF
rm -rf /tmp/dt-py /tmp/dt-sc; mkdir -p /tmp/dt-py /tmp/dt-sc
python3 ratchet.py compile examples/nxp.rat --out /tmp/dt-py >/dev/null 2>&1
scheme/rscheme $KF examples/nxp.rat /tmp/dt-sc > /tmp/sc.out 2>&1
# チェック集合
python3 -c "import json; [print('CHECK '+c) for c in sorted(json.load(open('/tmp/dt-py/ratchet-state.json'))['checks'])]" | sort > /tmp/py.checks
grep '^CHECK ' /tmp/sc.out | sort > /tmp/sc.checks
if cmp -s /tmp/py.checks /tmp/sc.checks; then echo "OK checks set"; else echo "NG checks set"; fail=1; fi
# 檻と行列（Python cage.json から同じ行形式を作る）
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
if cmp -s /tmp/py.cage.s /tmp/sc.cage; then echo "OK cage+matrix"; else echo "NG cage+matrix"; diff /tmp/py.cage.s /tmp/sc.cage | head; fail=1; fi
# 指紋
fp_sc=$(grep '^FINGERPRINT ' /tmp/sc.out | cut -d' ' -f2)
fp_real=$(sha256sum examples/nxp.rat | cut -d' ' -f1)
if [ "$fp_sc" = "$fp_real" ]; then echo "OK fingerprint"; else echo "NG fingerprint: $fp_sc vs $fp_real"; fail=1; fi
# 違反と置き換え
python3 ratchet.py compile tests/removed.rat --out /tmp/dt-py >/dev/null 2>&1; pyrc=$?
scheme/rscheme $KF tests/removed.rat /tmp/dt-sc >/dev/null 2>&1; scrc=$?
if [ "$pyrc" = 1 ] && [ "$scrc" = 1 ]; then echo "OK removed (both violation)"; else echo "NG removed py=$pyrc sc=$scrc"; fail=1; fi
python3 ratchet.py compile tests/replaced.rat --out /tmp/dt-py >/dev/null 2>&1; pyrc=$?
scheme/rscheme $KF tests/replaced.rat /tmp/dt-sc >/dev/null 2>&1; scrc=$?
if [ "$pyrc" = 0 ] && [ "$scrc" = 0 ]; then echo "OK replaced (both pass)"; else echo "NG replaced py=$pyrc sc=$scrc"; fail=1; fi
# C 生成
scheme/rscheme scheme/gen.scm examples/nxp.rat /tmp/ratchet_cage.h >/dev/null 2>&1
cat > /tmp/test_cage.c <<'C'
#include <stdio.h>
#include <assert.h>
#include "ratchet_cage.h"
int main(void) {
    assert(ratchet_can_touch("tunnel-task", "board-mcxn947") == 1);
    assert(ratchet_can_touch("tunnel-task", "marusankakusikaku") == 0);
    assert(ratchet_can_touch("push-helper", "board-mcxn947") == 0);
    assert(RATCHET_CODE_EFF[ratchet_code_index("push-helper")] == 2);
    printf("c-ok\n"); return 0;
}
C
if gcc -I/tmp -o /tmp/test_cage /tmp/test_cage.c 2>/dev/null && /tmp/test_cage | grep -q c-ok; then echo "OK C generation"; else echo "NG C generation"; fail=1; fi
exit $fail
