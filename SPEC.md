# Ratchet v0 意味論（凍結案）

作成：2026-12-01。設計メモの
「次の一手」2 の最小集合を、この実装で凍結する。

## ホストについて

設計原則5「構文は交換可能、意味論が言語である」に従い、v0 は
Python 標準ライブラリのみのプロトタイプで意味論を固定する
（この VM に Guile が無いため。S 式構文はそのまま Guile／TangLisp へ
移植可能に保つ）。ホストの最終決定は未決のまま変えない。

## 文の最小集合

| 文 | 意味 |
|----|------|
| target | 対象と危うさレベル R0〜R3 の宣言 |
| code | コードの宣言：リスク、必要権限（needs）、触ってよい上限（up-to）、呼び出し（calls） |
| invariant | 対象の不変条件。チェックとして登録される（ID: `invariant:<target>/<name>`） |
| scenario | 障害シナリオ。チェックとして登録される（ID: `scenario:<name>`） |
| incident | 事故の記録。`:added-checks` でチェックへ結線する。`:branch unknown` のものは未カバーとしてレポートに残り続ける |
| retire | チェックの理由つき廃止。`:reason` 必須。これ以外でチェックは消せない |

## 評価規則（v0）

1. **格子**：R0 < R1 < R2 < R3。コードリスクは low < medium < high。
2. **未宣言は最狭**：宣言の無い対象は R2 扱い（RISK-GUARDRAILS の原則）。
   宣言の無いコードはリスク high、上限 R0（R0 の対象しか触れない）。
   `:up-to` の無い code は上限 R0。
3. **伝播は最大値**：code の実効リスク = 自分と、calls で辿れる全コードの
   リスクの最大値。循環は最大値の不動点で解く。
4. **檻は needs のホワイトリスト**：宣言された fs-write／net-out／exec／
   heap-max だけが許可され、書かれていないものは檻の外。
   対象については「対象の R レベル <= code の上限」なら接触可、
   超えれば不可を接触行列として事前に出す（min ルールの v0 実装形）。
5. **ラチェット（単調性）**：コンパイルは前回の状態ファイルと照合し、
   チェック集合が理由なく減っていたら失敗する。減らすには retire 文で
   理由を書くこと。それが「置き換え」の唯一の形。
6. **レポートはレンダリング**：未カバー集合（branch unknown の事故、
   invariant の無い対象、scenario の無い対象、未宣言の参照）を
   そのまま数えて出す。収束指標 = 未カバー件数。

## コンパイルの成果物

- `ledger.md`：対象とコードの台帳
- `cage.json`：コードごとの檻（許可リスト、実効リスク、上限）と接触行列
- `report.md`：未カバー集合と収束指標、廃止履歴を含むレポート
- `ratchet-state.json`：次回コンパイルが単調性を照合する状態

## v0.2 追加（2026-12-01）：内包サーバー

- `ratchet serve <file.rat> --out <dir> --port 8377`：読み取り専用の
  管理画面を起動する。表示するのは台帳、コードと檻、接触行列、
  チェック、事故、未カバー集合、廃止履歴。書き込み口は持たない
  （取り込み口は次版）。正本はファイルのままで、サーバーは
  レンダリング層に徹する。
- `ratchet snapshot <file.rat> --out <dir> --html <file>`：同じ画面を
  静的 HTML として書き出す（サーバーを起動できない環境向け）。

## v0.3 追加（2026-12-01）：取り込み口 /mcp

- serve は POST /mcp（MCP の JSON-RPC、Streamable HTTP の最小形）を
  持ち、LLM がここから書き込む。ツールは3つ：
  - get_status：チェック数、未カバー集合、事故と枝の一覧
  - submit_incident：incident 文を検証（構文・ID の一意性）してから
    連鎖ファイル `<本体>.chain.rat` へ追記する。本体ファイルは
    書き換えない。compile と管理画面は本体＋連鎖を合わせて読む
    （compile は --chain で連鎖を指定。serve は既定で本体と同名の
    .chain.rat を使う）
  - submit_proposal：scenario／invariant の提案を out/proposals.rat
    へ保留する。有効化は人間の承認後（提案はチェックにならない）
- 検証済み：initialize／tools/list／get_status、incident 投稿で
  未カバーが 6→7 に増えること、重複 ID の拒否、提案の保留。

## v0.4 追加（2026-12-01）：ターミナル（REPL）

- `ratchet repl <file.rat> --out <dir>`：対話端末として起動する。
  (status)（uncovered)（checks)（compile）の照会コマンドと、
  文（target/code/invariant/scenario/incident/retire）の入力が使える。
  文は全体で検証してから連鎖ファイルへ追記する（/mcp と同じ入口規律）。
  人間の手入力の顔であり、サーバーを起動できない環境でも同じ
  追記・照会ができる。パイプ入力（標準入力）でも動作する。

## 自己適用（2026-12-01）

- examples/ratchet-self.rat：Ratchet 自身を Ratchet で宣言したもの。
  対象は連鎖ファイル（R1）、生成物（R1）、/mcp 取り込み口（R2）。
  チェック5件（invariant 3＋scenario 2）、未カバー1件
  （ratchet-reports に対応する scenario が無い）でコンパイルが通る。
- scenario 2件（チェックの無言削除→コンパイル失敗、事故 ID の
  重複→拒否）は、v0.3 までの実装で実際に観測した振る舞いの宣言。
- 限界：自己保証は核の外側まで。検査する核そのもの（パーサ、格子、
  単調性チェック、指紋）は小さく保ち、人間が読んで確かめる側に置く。
  回帰はそこで止める（ブートストラップの信頼と同じ構造）。

## 自前 Scheme 実装マイルストーン1（2026-12-01）

- scheme/SUBSET.md：核のための最小 Scheme サブセットの定義
  （マクロなし、GC なし＝アリーナ、末尾最適化なし、alist 中心）。
- scheme/rscheme.c：その C 実装（約700行）。煙テスト済み
  （fib、クロージャ、map/fold、assoc、文字列）。
- scheme/kernel.scm：核の第二実装。チェック集合、未カバー集合、
  ラチェット違反の判定を持つ。
- scheme/difftest.sh：Python 原型との差分検証。gateway（未カバー6）、
  ratchet-self（未カバー1）、removed（両方違反）、replaced
  （両方通過）の4ケース一致を確認済み。

## 自前 Scheme 実装マイルストーン2（2026-12-01）

- scheme/sha256.scm：純 Scheme の SHA-256。標準ベクタ（""、"abc"）と
  gateway.rat のファイルハッシュが sha256sum と一致（約1.3秒）。
  実装中に rscheme の modulo のバグ（% の初項処理）を発見・修正。
- kernel.scm を拡張：檻（実効リスクと許可）、接触行列、プログラム
  指紋（ファイルの SHA-256）を生成。Python の cage.json と一致。
- scheme/gen.scm：宣言から C ヘッダ（檻と接触行列の静的テーブル＋
  ratchet_can_touch）を生成。gcc のアサーションで検証済み
  （R3 への接触不可、未宣言呼び出しによる実効リスク引き上げ）。
- difftest は6項目（チェック集合／檻＋行列／指紋／違反／置換／
  C生成）すべて一致。

## 自前 Scheme 実装マイルストーン3（2026-12-01）

- kernel.scm が ledger.md と report.md も生成するようにした。
  Python 原型と表・チェック行・未カバー行が一致（difftest に追加）。
- rscheme を引数なしで起動すると REPL になる。
- difftest は9項目すべて一致。過程で replaced.rat の長さが
  SHA-256 パディングの境界にかかり、rscheme の modulo が
  C 意味論（負の剰余）だったことを発見。Scheme 意味論に修正した。

## ライブラリ資源版マイルストーン4（2026-12-01）

- 互換シム scheme/guile-shim.scm：rscheme の組込み（read-forms /
  write-text / slurp / fatal / fold-left / bitwise-*）を Guile の
  ライブラリで賄い、同じ kernel.scm が Guile 3.0 でも動く。
  slurp は ISO-8859-1 でバイト列として読み、指紋が sha256sum と一致。
- 過程で発見：gateway.rat の :symptom はシンボルで、rscheme の
  string-append が寛容に通していた。kernel 側で val->str を
  通すよう修正（厳密な処理系でも動く形になった）。
- scheme/serve.scm：Guile 標準 (web server) と guile-json で
  ダッシュボードと /mcp を実装。Python 版と検証一致：
  get_status は checks=4 / uncovered=6、submit_incident で
  chain 追記→再読込で uncovered 7、重複 ID は isError、
  submit_proposal は pending 保存。
- kernel.scm が <program>.chain.rat を自動で読み込むようにした
  （Python の --chain 相当。両処理系で共通）。

## Coalton 核（追加）

- coalton/：格子・伝播・単調性の判定核を Coalton で書いた第三の核。
  パーサと表示は Common Lisp 側（kernel.lisp）、判定だけが型側。
  未宣言は Optional で分離され、格子比較への素通りは型エラーになる。
- coalton/difftest.sh：examples/gateway.rat の実効リスク・上限・
  接触行列が Python 原型と一致すること、伝播・単調性デモの
  正常系／違反系を確認する。
- needs の檻、チェック集合・未カバー集合、ledger / report 生成は
  従来どおり Python・Scheme 核の担当。意味論の変更は無い。
