# Ratchet 核のための最小 Scheme サブセット v0

目的：Ratchet の核（リーダ、格子判定、単調性チェック、指紋）を
運ぶための、自前 Scheme 実装が備えるべき最小の意味を定義する。
完全な R7RS は目指さない。核が要るものだけを入れる。

## 値

- 整数（C の long）
- 文字列（UTF-8 をバイト列として扱う。中身の解釈はしない）
- シンボル（キーワード `:foo` もシンボルとして読む）
- 真偽値 #t / #f、空リスト ()、ペア
- 手続き（クロージャと組込み）

## リーダ

- 括弧、'quote、; コメント、文字列（\" と \\ のエスケープ）
- 数値とシンボルの区別は Python 原型のパーサと同じ規則

## 特殊形式

quote / if / define（変数と手続きの両形）/ lambda / let / let* /
begin / set! / cond / and / or / when / unless

マクロは持たない。核はマクロなしで書く。

## 組込み手続き

- ペア：cons car cdr null? pair? list length append reverse
  map filter fold-left apply assoc assq member
- 述語・比較：equal? eq? symbol? string? integer? procedure?
  = < > <= >= zero?
- 算術：+ - * quotient modulo
- 文字列：string-append string-length substring symbol->string
  string->symbol number->string string->number string=? string<?
- 入出力（ホスト層）：display write newline
  read-forms（ファイルを読み、全フォームをリストで返す）
  write-text（ファイルへ文字列を書く） file-exists?
  fatal（メッセージを表示して非ゼロ終了する）

## 持たないもの（v0 の割り切り）

- GC（アリーナ確保のみ。核の実行は短命プロセスなので足りる。
  長命化が必要になった時点で mark-sweep を足す）
- 末尾呼び出し最適化（核の再帰は浅い）
- 継続、マクロ、数値塔、ベクタ、ハッシュ表（alist で代替）
- 例外（fatal と戻り値で代替）

## 適合の基準

既存の例（examples/gateway.rat、examples/ratchet-self.rat、
tests/removed.rat、tests/replaced.rat）について、チェック集合、
未カバー集合、ラチェット違反の有無が Python 原型と一致すること。
食い違いがあれば、仕様（SPEC.md）がどちらが正かを決める。

## マイルストーン2での追加

- bitwise-and / bitwise-ior / bitwise-xor / bitwise-not /
  arithmetic-shift / string-byte-ref / slurp
  （SHA-256 を純 Scheme で書くために必要だった最小限）
