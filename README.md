# Ratchet

Ratchet は、守りたい対象・それに触るコード・守るためのチェックを
宣言ファイル（`.rat`）に書き、コンパイルして台帳とレポートを
生成する宣言言語です。

中心にある規則は単調性（ラチェット）です。一度登録したチェックは、
理由を書いた `retire` 文なしには消せません。チェックを消したまま
コンパイルすると失敗します。あわせて、コードごとに触ってよい範囲
（檻）と、対象への接触可否（接触行列）を宣言から計算します。
意味論の定義は [SPEC.md](SPEC.md) にあります。

## 前提

- Python 3（標準ライブラリのみ。追加のインストールは不要）
- Scheme 核を使う場合は C コンパイラ（`cc` など）
- Guile 版の管理画面を使う場合は Guile 3.0 と guile-json
- Coalton 核を使う場合は SBCL と Quicklisp
  （取得スクリプトが `coalton/` にあります）

## 使い方

### 1. 例をコンパイルする

    python3 ratchet.py compile examples/gateway.rat --out out

`OK: checks=4 uncovered=6` と表示され、`out/` に成果物ができます。
`checks` は登録されたチェックの数、`uncovered` はまだチェックで
覆われていない項目の数です。

同じコマンドをもう一度実行すると、前回の状態
（`out/ratchet-state.json`）と照合します。チェックが理由なく
減っているとコンパイルは失敗します。

### 2. 成果物を読む

| ファイル | 内容 |
|---|---|
| `out/ledger.md` | 対象とコードの台帳 |
| `out/cage.json` | コードごとの檻（許可リスト、実効リスク、上限）と接触行列 |
| `out/report.md` | 未カバー集合と収束指標、廃止履歴 |
| `out/ratchet-state.json` | 次回コンパイルが単調性を照合する状態 |

### 3. 自分の宣言を書く

`examples/gateway.rat` を写して書き換えるのが近道です。
文は6種類あります。

| 文 | 書くこと |
|---|---|
| `target` | 対象と危うさレベル（R0〜R3） |
| `code` | コードのリスク、必要な権限（`:needs`）、触ってよい上限（`:up-to`）、呼び出し（`:calls`） |
| `invariant` | 対象の不変条件。チェックとして登録される |
| `scenario` | 障害シナリオ。チェックとして登録される |
| `incident` | 事故の記録。`:added-checks` でチェックへ結線する |
| `retire` | チェックの理由つき廃止。`:reason` が必須 |

宣言の無い対象は R2、宣言の無いコードはリスク high・上限 R0 として
扱われます。書かなかったものは狭く扱われるので、まず対象とコードを
全部宣言し、次に invariant と scenario を足して未カバーを減らして
いきます。

### 4. チェックを廃止する

チェックを消すときは、宣言を消すのではなく `retire` 文を足します。

    (retire scenario:half-open :reason "対象の構成が変わり不要になった")

理由が廃止履歴として `out/report.md` に残ります。

### 5. 管理画面と対話端末

    python3 ratchet.py serve examples/gateway.rat --out out
    python3 ratchet.py repl examples/gateway.rat --out out
    python3 ratchet.py snapshot examples/gateway.rat --out out --html snapshot.html

- `serve` は読み取り専用の管理画面を起動します（既定ポート 8377、
  `--port` で変更）。POST `/mcp` の取り込み口も持ちます。
- `repl` は対話端末です。`(status)` `(uncovered)` `(checks)`
  `(compile)` の照会と、文の入力が使えます。
- `snapshot` は管理画面と同じ内容を静的 HTML に書き出します。

取り込み口と対話端末から入力した文は、本体ファイルではなく
連鎖ファイル（`<本体>.chain.rat`）へ追記されます。compile は
`--chain <file>` で連鎖ファイルを指定して合わせて読みます。

## 追加するもの

自分のプロジェクトに Ratchet を入れるときに追加するのは、
次の2つです。

1. 宣言ファイル（`.rat`）を1つ。対象・コード・チェックを書きます。
2. 成果物の出力先ディレクトリ（`--out` で指定）。状態ファイル
   `ratchet-state.json` は次回照合に使うので、消さずに残します。

`ratchet.py` 自体は単体で動きます。プロジェクトへ写すか、
このリポジトリから実行してください。

## 他の核

判定の核は3つの実装があり、同じ意味論を共有します。

- Python 実装：`ratchet.py`（compile / serve / repl / snapshot）
- Scheme 実装：`scheme/`。Scheme インタプリタ `rscheme` の上で
  核 `kernel.scm` が動きます。同じ核は Guile でも動きます。

      cc -O2 -o scheme/rscheme scheme/rscheme.c
      bash scheme/difftest.sh
      guile -s scheme/serve.scm examples/gateway.rat out

  `difftest.sh` は Python 実装と Scheme 核の判定が一致することを
  確かめます。Scheme 核の言語範囲は
  [scheme/SUBSET.md](scheme/SUBSET.md) にあります。

- Coalton 実装：`coalton/`。格子・伝播・単調性の判定を型のある
  言語で書いた核です。手順は
  [coalton/README.md](coalton/README.md) にあります。

      sh coalton/setup.sh
      bash coalton/difftest.sh

## 例とテスト

- `examples/gateway.rat`：組み込みゲートウェイの中継デーモンの宣言
- `examples/ratchet-self.rat`：Ratchet 自身を Ratchet で宣言したもの
- `tests/removed.rat`：チェックを理由なく消した宣言（コンパイル失敗）
- `tests/replaced.rat`：`retire` で置き換えた宣言（コンパイル成功）
