# Ratchet 意味論

Ratchet は S 式の宣言ファイル（`.rat`）を読む宣言言語です。
構文はホスト言語ごとに替えてよく、意味論はこの文書が定義します。
判定の核は Python（`ratchet.py`）、Scheme（`scheme/kernel.scm`）、
Coalton（`coalton/`）の3実装があり、同じ意味論を共有します。

## 文

| 文 | 意味 |
|----|------|
| target | 対象と危うさレベル R0〜R3 の宣言 |
| code | コードの宣言：リスク、必要権限（needs）、触ってよい上限（up-to）、呼び出し（calls） |
| invariant | 対象の不変条件。チェックとして登録される（ID: `invariant:<target>/<name>`） |
| scenario | 障害シナリオ。チェックとして登録される（ID: `scenario:<name>`） |
| incident | 事故の記録。`:added-checks` でチェックへ結線する。`:branch unknown` のものは未カバーとしてレポートに残り続ける |
| retire | チェックの理由つき廃止。`:reason` 必須。これ以外でチェックは消せない |

## 評価規則

1. **格子**：R0 < R1 < R2 < R3。コードリスクは low < medium < high。
2. **未宣言は最狭**：宣言の無い対象は R2 扱い。
   宣言の無いコードはリスク high、上限 R0（R0 の対象しか触れない）。
   `:up-to` の無い code は上限 R0。
3. **伝播は最大値**：code の実効リスク = 自分と、calls で辿れる全コードの
   リスクの最大値。循環は最大値の不動点で解く。
4. **檻は needs のホワイトリスト**：宣言された fs-write／net-out／exec／
   heap-max だけが許可され、書かれていないものは檻の外。
   対象については「対象の R レベル <= code の上限」なら接触可、
   超えれば不可を接触行列として事前に出す。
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

## 管理画面とスナップショット

- `ratchet serve <file.rat> --out <dir> --port 8377`：読み取り専用の
  管理画面を起動する。表示するのは台帳、コードと檻、接触行列、
  チェック、事故、未カバー集合、廃止履歴。正本はファイルであり、
  サーバーはレンダリング層に徹する。書き込みは取り込み口 `/mcp`
  だけが受け付ける。
- `ratchet snapshot <file.rat> --out <dir> --html <file>`：同じ画面を
  静的 HTML として書き出す（サーバーを起動できない環境向け）。

## 取り込み口 /mcp

serve は POST /mcp（MCP の JSON-RPC、Streamable HTTP）を持ち、
LLM がここから書き込む。ツールは3つ：

- get_status：チェック数、未カバー集合、事故と枝の一覧
- submit_incident：incident 文を検証（構文・ID の一意性）してから
  連鎖ファイル `<本体>.chain.rat` へ追記する。本体ファイルは
  書き換えない。compile と管理画面は本体＋連鎖を合わせて読む
  （compile は --chain で連鎖を指定。serve は既定で本体と同名の
  .chain.rat を使う）
- submit_proposal：scenario／invariant の提案を out/proposals.rat
  へ保留する。有効化は人間の承認後（提案はチェックにならない）

## ターミナル（REPL）

- `ratchet repl <file.rat> --out <dir>`：対話端末として起動する。
  (status)（uncovered)（checks)（compile）の照会コマンドと、
  文（target/code/invariant/scenario/incident/retire）の入力が使える。
  文は全体で検証してから連鎖ファイルへ追記する（/mcp と同じ入口規律）。
  サーバーを起動できない環境でも同じ追記・照会ができる。
  パイプ入力（標準入力）でも動作する。

## 自己適用の例

- examples/ratchet-self.rat：Ratchet 自身を Ratchet で宣言したもの。
  対象は連鎖ファイル（R1）、生成物（R1）、/mcp 取り込み口（R2）。
  チェック5件（invariant 3＋scenario 2）、未カバー1件
  （ratchet-reports に対応する scenario が無い）。
- scenario 2件は、チェックの無言削除→コンパイル失敗と、
  事故 ID の重複→拒否を宣言する。
- 自己保証は核の外側までである。検査する核そのもの（パーサ、格子、
  単調性チェック、指紋）は小さく保ち、人間が読んで確かめる側に置く。

## Scheme 核

- scheme/SUBSET.md：核のための Scheme サブセットの定義
  （マクロなし、GC なし＝アリーナ、末尾最適化なし、alist 中心）。
- scheme/rscheme.c：その C 実装。引数なしで起動すると REPL になる。
- scheme/kernel.scm：核の Scheme 実装。チェック集合、未カバー集合、
  ラチェット違反の判定、檻と接触行列、プログラム指紋
  （宣言ファイルの SHA-256）、ledger.md と report.md の生成を持つ。
  `<program>.chain.rat` があれば自動で読み込む。
- scheme/sha256.scm：純 Scheme の SHA-256。
- scheme/gen.scm：宣言から C ヘッダ（檻と接触行列の静的テーブル＋
  ratchet_can_touch）を生成する。
- scheme/guile-shim.scm：rscheme の組込み（read-forms /
  write-text / slurp / fatal / fold-left / bitwise-*）を Guile の
  ライブラリで賄う互換シム。同じ kernel.scm が Guile 3.0 でも動く。
  slurp は ISO-8859-1 でバイト列として読み、指紋は宣言ファイルの
  SHA-256 と一致する。
- scheme/serve.scm：Guile 標準 (web server) と guile-json による
  ダッシュボードと /mcp。get_status、submit_incident（連鎖へ追記、
  重複 ID はエラー）、submit_proposal（保留保存）を持つ。
- scheme/difftest.sh：Python 実装と Scheme 核の判定一致を確かめる
  （チェック集合、檻と接触行列、指紋、レポート、台帳、違反、置換、
  C 生成、REPL）。

## Coalton 核

- coalton/：格子・伝播・単調性の判定核を Coalton で書いた実装。
  パーサと表示は Common Lisp 側（kernel.lisp）、判定だけが型側。
  未宣言は Optional で分離され、格子比較への素通りは型エラーになる。
- coalton/difftest.sh：examples/gateway.rat の実効リスク・上限・
  接触行列が Python 実装と一致すること、伝播・単調性デモの
  正常系／違反系を確認する。
- needs の檻、チェック集合・未カバー集合、ledger / report 生成は
  Python・Scheme 核の担当である。
