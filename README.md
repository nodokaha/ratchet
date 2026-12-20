# Ratchet v0

「収束する非対称」を実現する宣言言語の最小実装。意味論は SPEC.md。

    python3 ratchet.py compile examples/gateway.rat --out out

成果物：out/ledger.md（台帳）、out/cage.json（檻と接触行列）、
管理画面は `python3 ratchet.py serve examples/gateway.rat --out out` で起動（読み取り専用）。
out/report.md（未カバー集合と収束指標）、out/ratchet-state.json（単調性の状態）。
チェックを消すとコンパイルが失敗する。消すには retire 文で理由を書く。
Scheme 版の管理画面は `guile -s scheme/serve.scm examples/gateway.rat out` で起動（Guile 3.0 と guile-json が必要）。同じ kernel.scm が自前 rscheme と Guile の両方で動く。
Coalton 版の判定核（格子・伝播・単調性）は `coalton/` にある。
`sh coalton/setup.sh` で SBCL と Quicklisp を取得し、
`bash coalton/difftest.sh` で Python 原型と檻・接触行列を突き合わせる。
詳細は coalton/README.md。
