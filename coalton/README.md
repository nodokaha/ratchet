# Coalton 核（型のある第三の核）

格子・伝播・単調性の判定核だけを Coalton（Common Lisp に埋め込む
静的型付け言語）で書いたもの。Python 原型・自前 Scheme 核に続く
第三の核で、意味論は SPEC.md の評価規則1〜5のうち判定部分。

境界は狭く保つ：

- 動的側（Common Lisp、`kernel.lisp`）：`.rat` ファイルの読み取り、
  宣言の取り出し、表示。パーサと取り込み口はこちら。
- 型側（Coalton、`risk.lisp` / `propagation.lisp` /
  `monotonicity.lisp`）：R0〜R3 と low/medium/high の格子、
  伝播（最大値、循環は不動点）、接触可否、単調性判定。

型で守れること：

- 未宣言は `Optional` で返り、格子比較に素通りさせる書き方は
  コンパイル時の型エラーになる。未宣言の扱い（対象は R2、
  コードは high・上限 R0）は必ず None 分岐として明示される。
- Risk / CodeRisk のケース漏れは match 網羅性警告で出る。
- 単調性の判定結果は `Pass` / `(Violation gone)` の直和型で、
  違反時に「何が消えたか」の一覧を必ず伴う。

実行時判定に残ること：伝播の値そのもの、単調性の成否、
retire 理由の非空（String の型では守れない）。

## 実行

SBCL と Quicklisp が要る。手元に無ければ取得スクリプトで
`coalton/tools/` と `coalton/quicklisp/` に入れる（gitignore 済み、
システムには入れない）。

    sh coalton/setup.sh        # SBCL 公式バイナリ + Quicklisp + Coalton
    sh coalton/run.sh          # Risk 格子デモ
    sh coalton/run-core.sh     # 伝播・単調性デモ
    bash coalton/difftest.sh   # Python 原型と檻・接触行列を突き合わせ

既存の SBCL / Quicklisp を使う場合は環境変数で指す：

    RATCHET_SBCL=sbcl RATCHET_QUICKLISP_SETUP=~/quicklisp/setup.lisp \
      bash coalton/difftest.sh

difftest は `examples/gateway.rat` を Coalton 核で読み、実効リスク・
上限・接触行列が Python 原型の cage.json と一致することと、
伝播・単調性デモ（正常系／違反系）を確認する。

## まだ無いもの

needs の檻（fs-write / net-out / exec / heap-max）、チェック集合と
未カバー集合の生成、ledger / report 生成は Python・Scheme 核の
担当のまま。Coalton 核が読むのは target / code 宣言だけ。
