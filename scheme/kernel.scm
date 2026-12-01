;; kernel.scm — Ratchet の核（自前 Scheme 実装の上で動く第二実装）
;; 使い方: rscheme kernel.scm <program.rat> <outdir>
;; Python 原型と判定（チェック集合・未カバー集合・ラチェット違反）を一致させる。

(define prog-path (car *args*))
(define outdir (car (cdr *args*)))

;; ---------- 小物 ----------
(define (sort-strings xs)
  (define (insert x ys)
    (cond ((null? ys) (list x))
          ((string<? x (car ys)) (cons x ys))
          (else (cons (car ys) (insert x (cdr ys))))))
  (fold-left (lambda (x acc) (insert x acc)) '() xs))

(define (contains? x xs) (if (member x xs) #t #f))

(define (kw-get kw key default)
  (let ((p (assq key kw))) (if p (cdr p) default)))

;; フォームの残り (name :k v :k v ...) -> (name . ((:k . v) ...))
(define (split-args tail)
  (define (go xs pos kw)
    (cond ((null? xs) (cons pos (reverse kw)))
          ((and (symbol? (car xs))
                (> (string-length (symbol->string (car xs))) 0)
                (string=? (substring (symbol->string (car xs)) 0 1) ":"))
           (go (cdr (cdr xs)) pos (cons (cons (car xs) (car (cdr xs))) kw)))
          (else (go (cdr xs) (car xs) kw))))
  (go tail #f '()))

(define (form-kw f) (cdr (split-args (cdr f))))
(define (form-name f) (car (split-args (cdr f))))

;; ---------- 読み込み ----------
(define targets '())     ; name(sym) -> risk(sym)
(define codes '())       ; name(sym) -> ((risk . r) (needs . x) (up-to . r) (calls . xs))
(define check-ids '())   ; 文字列のリスト
(define incidents '())   ; id(sym) -> (symptom . branch)
(define retires '())     ; checkid(string) -> reason(string)
(define referenced-targets '())

(define (note-target t)
  (if (not (contains? t referenced-targets))
      (set! referenced-targets (cons t referenced-targets))))

(define (load-form f)
  (let ((head (car f)))
    (cond
      ((eq? head 'target)
       (set! targets (cons (cons (form-name f) (kw-get (form-kw f) ':risk 'R2)) targets)))
      ((eq? head 'code)
       (let ((kw (form-kw f)))
         (set! codes (cons (cons (form-name f)
                                 (list (cons 'risk (kw-get kw ':risk 'low))
                                       (cons 'needs (kw-get kw ':needs '()))
                                       (cons 'up-to (kw-get kw ':up-to 'R0))
                                       (cons 'calls (kw-get kw ':calls '()))))
                           codes))))
      ((eq? head 'invariant)
       (let ((target (form-name f)) (kw (form-kw f)))
         (note-target target)
         (set! check-ids (cons (string-append "invariant:" (symbol->string target) "/"
                                              (symbol->string (kw-get kw ':name '?))) check-ids))))
      ((eq? head 'scenario)
       (let ((kw (form-kw f)))
         (note-target (kw-get kw ':target '?))
         (set! check-ids (cons (string-append "scenario:" (symbol->string (form-name f))) check-ids))))
      ((eq? head 'incident)
       (let ((kw (form-kw f)))
         (set! incidents (cons (cons (form-name f)
                                     (cons (kw-get kw ':symptom "")
                                           (kw-get kw ':branch 'unknown)))
                               incidents))))
      ((eq? head 'retire)
       (let ((kw (form-kw f)))
         (set! retires (cons (cons (symbol->string (form-name f)) (kw-get kw ':reason "")) retires))))
      (else #f))))

(define chain-path (string-append prog-path ".chain.rat"))
(define forms (append (read-forms prog-path)
                      (if (file-exists? chain-path) (read-forms chain-path) '())))
(map load-form forms)

;; ---------- 格子 ----------
(define r-levels '(R0 R1 R2 R3))
(define code-risks '(low medium high))
(define (index-of x xs) (define (go ys n) (cond ((null? ys) -1) ((eq? (car ys) x) n) (else (go (cdr ys) (+ n 1))))) (go xs 0))
(define (max-sym a b xs) (if (>= (index-of a xs) (index-of b xs)) a b))

(define (code-decl name) (assq name codes))

(define (eff-risk name visiting)
  (if (contains? name visiting) 'low
      (let ((decl (code-decl name)))
        (let ((base (if decl (cdr (assq 'risk (cdr decl))) 'high)))
          (fold-left (lambda (call acc) (max-sym acc (eff-risk call (cons name visiting)) code-risks))
                     base
                     (if decl (cdr (assq 'calls (cdr decl))) '()))))))

(define (target-risk t) (let ((p (assq t targets))) (if p (cdr p) 'R2)))

;; ---------- 未カバー ----------
(define (val->str v) (cond ((string? v) v) ((symbol? v) (symbol->string v)) ((integer? v) (number->string v)) (else "?")))
(define (invariant-targets)
  (map (lambda (f) (form-name f)) (filter (lambda (f) (eq? (car f) 'invariant)) forms)))
(define (scenario-targets)
  (map (lambda (f) (kw-get (form-kw f) ':target '?)) (filter (lambda (f) (eq? (car f) 'scenario)) forms)))

(define undeclared-codes
  (sort-strings
   (map symbol->string
        (filter (lambda (n) (not (code-decl n)))
                (fold-left (lambda (c acc) (append (cdr (assq 'calls (cdr c))) acc)) '() codes)))))
(define undeclared-targets
  (sort-strings
   (map symbol->string
        (filter (lambda (t) (not (assq t targets))) referenced-targets))))

(define uncovered
  (append
   (map (lambda (inc)
          (string-append "事故 " (symbol->string (car inc)) "：枝が unknown のまま（症状 "
                         (val->str (car (cdr inc))) "）"))
        (filter (lambda (inc) (eq? (cdr (cdr inc)) 'unknown))
                (reverse incidents)))
   (fold-left (lambda (t acc)
                (append acc
                        (append (if (contains? t (invariant-targets)) '()
                                    (list (string-append "対象 " (symbol->string t) "：invariant が無い")))
                                (if (contains? t (scenario-targets)) '()
                                    (list (string-append "対象 " (symbol->string t) "：scenario が無い"))))))
              '() (map car (reverse targets)))
   (map (lambda (n) (string-append "コード " n "：未宣言（最狭の檻で扱う）")) undeclared-codes)
   (map (lambda (n) (string-append "対象 " n "：未宣言（R2 扱い）")) undeclared-targets)))

;; ---------- ラチェット（状態との差分） ----------
(define state-path (string-append outdir "/ratchet-state.scm"))
(define prev-checks '())
(define prev-retired '())
(if (file-exists? state-path)
    (let ((st (car (read-forms state-path))))
      (set! prev-checks (kw-get (form-kw (cons 'state (cdr st))) ':checks '()))
      (set! prev-retired (kw-get (form-kw (cons 'state (cdr st))) ':retired '()))))

(define retired-all (append retires prev-retired))
(define missing
  (filter (lambda (cid) (and (not (contains? cid check-ids))
                             (not (assq (string->symbol cid) retired-all))
                             (not (assoc cid retired-all))))
          prev-checks))

(if (not (null? missing))
    (fatal (string-append "RATCHET VIOLATION: checks disappeared without retire: "
                          (fold-left (lambda (s acc) (string-append acc " " s)) "" missing))))

;; ---------- 出力 ----------
(define sorted-checks (sort-strings check-ids))
(display (string-append "checks=" (number->string (length sorted-checks))
                        " uncovered=" (number->string (length uncovered))))
(newline)
(map (lambda (c) (display (string-append "CHECK " c)) (newline)) sorted-checks)
(map (lambda (u) (display (string-append "UNCOVERED " u)) (newline)) uncovered)

(define state-text
  (string-append "(state :checks (" (fold-left (lambda (s acc) (string-append acc " \"" s "\"")) "" sorted-checks) ")"
                 " :retired (" (fold-left (lambda (kv acc) (string-append acc " (\"" (car kv) "\" . \"" (cdr kv) "\")")) "" retired-all) "))\n"))
(write-text state-path state-text)

;; ---------- 檻と接触行列と指紋（sha256.scm を前に連結して使う） ----------
(define (sort-symbols xs)
  (map string->symbol (sort-strings (map symbol->string xs))))
(define (val->str v) (cond ((string? v) v) ((symbol? v) (symbol->string v)) ((integer? v) (number->string v)) (else "?")))
(define (join strs sep)
  (if (null? strs) "-" (fold-left (lambda (s acc) (if (string=? acc "") s (string-append acc sep s))) "" strs)))
(define (needs-entries name kind)
  (let ((decl (code-decl name)))
    (if decl
        (filter (lambda (e) (eq? (car e) kind)) (cdr (assq 'needs (cdr decl))))
        '())))
(define code-names (sort-symbols (map car codes)))
(define target-names (sort-symbols (map car targets)))
(map (lambda (name)
       (let ((decl (code-decl name)))
         (display (string-append
                   "CAGE " (symbol->string name)
                   " eff=" (symbol->string (eff-risk name '()))
                   " up-to=" (symbol->string (cdr (assq 'up-to (cdr decl))))
                   " fs=" (join (map (lambda (e) (val->str (car (cdr e)))) (needs-entries name 'fs-write)) ",")
                   " net=" (join (map (lambda (e) (string-append (val->str (car (cdr e))) ":" (val->str (car (cdr (cdr e)))))) (needs-entries name 'net-out)) ",")
                   " exec=" (join (map (lambda (e) (val->str (car (cdr e)))) (needs-entries name 'exec)) ",")
                   " heap=" (let ((h (needs-entries name 'heap-max))) (if (null? h) "-" (val->str (car (cdr (car h))))))))
         (newline)))
     code-names)
(map (lambda (cn)
       (map (lambda (tn)
              (display (string-append "MATRIX " (symbol->string cn) " " (symbol->string tn) " "
                                      (if (<= (index-of (target-risk tn) r-levels)
                                              (index-of (cdr (assq 'up-to (cdr (code-decl cn)))) r-levels))
                                          "ok" "ng")))
              (newline))
            target-names))
     code-names)
(display (string-append "FINGERPRINT " (sha256 (slurp prog-path)))) (newline)

;; ---------- 台帳とレポートの生成 ----------
(define target-notes '())
(map (lambda (f) (if (eq? (car f) 'target)
                     (set! target-notes (cons (cons (form-name f) (kw-get (form-kw f) ':note "")) target-notes))))
     forms)
(define (note-of t) (let ((p (assq t target-notes))) (if p (cdr p) "")))
(define (lines-join xs) (fold-left (lambda (s acc) (string-append acc s "\n")) "" xs))
(define ledger-text
  (string-append
   "# Ratchet 台帳\n\n## 対象\n\n| 対象 | R | 根拠 |\n|---|---|---|\n"
   (lines-join (map (lambda (t) (string-append "| " (symbol->string t) " | " (symbol->string (target-risk t)) " | " (note-of t) " |"))
                    target-names))
   "\n## コード\n\n| コード | 実効リスク | 上限 |\n|---|---|---|\n"
   (lines-join (map (lambda (c) (string-append "| " (symbol->string c) " | " (symbol->string (eff-risk c '())) " | "
                                               (symbol->string (cdr (assq 'up-to (cdr (code-decl c))))) " |"))
                    code-names))
   "\n## チェック\n\n"
   (lines-join (map (lambda (c) (string-append "- " c)) sorted-checks))))
(write-text (string-append outdir "/ledger.md") ledger-text)
(define report-text
  (string-append
   "# Ratchet レポート\n\n収束指標：未カバー " (number->string (length uncovered)) " 件 / チェック "
   (number->string (length sorted-checks)) " 件\n\n## 未カバー集合\n\n"
   (if (null? uncovered) "- （なし）\n" (lines-join (map (lambda (u) (string-append "- " u)) uncovered)))
   "\n## 廃止履歴（理由つき置き換え）\n\n"
   (if (null? retired-all) "- （なし）\n"
       (lines-join (map (lambda (kv) (string-append "- " (car kv) "：" (cdr kv))) retired-all)))))
(write-text (string-append outdir "/report.md") report-text)
(display (string-append "wrote " outdir "/ledger.md and report.md")) (newline)
