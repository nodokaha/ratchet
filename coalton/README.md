# Coalton 核

格子・伝播・単調性の判定核を Coalton（Common Lisp に埋め込む
静的型付け言語）で書いた実装です。意味論は
[../SPEC.md](../SPEC.md) の評価規則1〜5のうち判定部分です。

境界は次のとおりです。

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

SBCL と Quicklisp が要ります。手元に無ければ取得スクリプトで
`coalton/tools/` と `coalton/quicklisp/` に入れます
（gitignore 済み、システムには入れません）。

    sh coalton/setup.sh
    sh coalton/run.sh
    sh coalton/run-core.sh
    bash coalton/difftest.sh

- `setup.sh`：SBCL 公式バイナリと Quicklisp と Coalton を取得する
- `run.sh`：Risk 格子デモ
- `run-core.sh`：伝播・単調性デモ
- `difftest.sh`：Python 実装と檻・接触行列を突き合わせる

手元の SBCL / Quicklisp を使う場合は環境変数で指します。

    RATCHET_SBCL=sbcl RATCHET_QUICKLISP_SETUP=~/quicklisp/setup.lisp \
      bash coalton/difftest.sh

difftest は `examples/gateway.rat` を Coalton 核で読み、実効リスク・
上限・接触行列が Python 実装の cage.json と一致することと、
伝播・単調性デモ（正常系／違反系）を確認します。

## 範囲

Coalton 核が読むのは target / code 宣言だけです。needs の檻
（fs-write / net-out / exec / heap-max）、チェック集合と
未カバー集合の生成、ledger / report 生成は Python・Scheme 核が
担当します。
