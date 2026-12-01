;; serve.scm — ライブラリ資源版の Ratchet 管理サーバ
;; Guile 標準の (web server) と guile-json の (json) を使う。
;; 起動: guile -s serve.scm <program.rat> <outdir> [port]   (既定 8377)
;; GET / は読み取り専用ダッシュボード、POST /mcp は最小 MCP (JSON-RPC)。
(use-modules (web server) (web request) (web response) (web uri)
             (json) (ice-9 textual-ports) (rnrs bytevectors) (srfi srfi-13))

(define serve-dir (dirname (car (command-line))))
(define (sibling name) (string-append serve-dir "/" name))

(primitive-load (sibling "guile-shim.scm"))
(define (reload-kernel!)
  (primitive-load (sibling "sha256.scm"))
  (primitive-load (sibling "kernel.scm")))
(reload-kernel!)

(define port (if (> (length *args*) 2) (string->number (list-ref *args* 2)) 8377))

;; ---------- ダッシュボード ----------
(define (esc s)
  (string-fold-right (lambda (c acc)
                       (string-append (cond ((char=? c #\<) "&lt;") ((char=? c #\>) "&gt;")
                                            ((char=? c #\&) "&amp;") (else (string c))) acc))
                     "" s))
(define (ul items) (string-append "<ul>" (fold-left (lambda (i a) (string-append a "<li>" (esc i) "</li>")) "" items) "</ul>"))
(define (dashboard)
  (string-append
   "<!DOCTYPE html><html lang='ja'><head><meta charset='utf-8'><title>Ratchet 管理画面 (Guile版)</title></head><body>"
   "<h1>Ratchet 管理画面</h1>"
   "<p>収束指標：未カバー " (number->string (length uncovered)) " 件 / チェック "
   (number->string (length sorted-checks)) " 件</p>"
   "<h2>未カバー集合</h2>" (ul uncovered)
   "<h2>チェック</h2>" (ul sorted-checks)
   "<h2>対象</h2>" (ul (map symbol->string target-names))
   "<h2>コード</h2>" (ul (map symbol->string code-names))
   "</body></html>"))

;; ---------- MCP ----------
(define (jget obj key) (let ((p (assoc key obj))) (if p (cdr p) #f)))
(define (parse-form text)
  (catch #t (lambda () (call-with-input-string text read)) (lambda _ #f)))
(define (append-line path text)
  (let ((p (open-file path "a"))) (display text p) (newline p) (close-port p)))
(define (tool-result id payload)
  `(("jsonrpc" . "2.0") ("id" . ,id)
    ("result" . (("content" . #((("type" . "text") ("text" . ,payload))))))))
(define (tool-error id msg)
  `(("jsonrpc" . "2.0") ("id" . ,id)
    ("result" . (("content" . #((("type" . "text") ("text" . ,msg)))) ("isError" . #t)))))
(define (status-json)
  (scm->json-string
   `(("checks" . ,(list->vector sorted-checks))
     ("checks_count" . ,(length sorted-checks))
     ("uncovered" . ,(list->vector uncovered))
     ("uncovered_count" . ,(length uncovered)))))
(define (handle-mcp body-text)
  (let* ((req (json-string->scm body-text))
         (id (jget req "id"))
         (method (jget req "method"))
         (params (jget req "params"))
         (name (and params (jget params "name")))
         (args (and params (jget params "arguments"))))
    (cond
     ((equal? method "tools/list")
      `(("jsonrpc" . "2.0") ("id" . ,id)
        ("result" . (("tools" . #((("name" . "get_status") ("description" . "現在のチェックと未カバーを返す"))
                                  (("name" . "submit_incident") ("description" . "incident 文を受け取り chain に追記する"))
                                  (("name" . "submit_proposal") ("description" . "scenario/invariant の草案を pending として保存する"))))))))
     ((equal? name "get_status") (reload-kernel!) (tool-result id (status-json)))
     ((equal? name "submit_incident")
      (let* ((text (jget args "text")) (form (and text (parse-form text))))
        (cond
         ((not (and (pair? form) (eq? (car form) 'incident))) (tool-error id "invalid incident form"))
         ((memq (form-name form) (map car incidents)) (tool-error id "duplicate incident id"))
         (else (append-line chain-path text) (reload-kernel!)
               (tool-result id (string-append "accepted: " (symbol->string (form-name form))))))))
     ((equal? name "submit_proposal")
      (let* ((text (jget args "text")) (form (and text (parse-form text))))
        (cond
         ((not (and (pair? form) (memq (car form) '(scenario invariant)))) (tool-error id "invalid proposal form"))
         (else (append-line (string-append outdir "/proposals.rat") text)
               (tool-result id "stored as pending proposal")))))
     (else (tool-error id "unknown tool")))))

(define (handler request body)
  (let ((path (uri-path (request-uri request))))
    (cond
     ((equal? path "/mcp")
      (values (build-response #:code 200 #:headers '((content-type . (application/json))))
              (scm->json-string (handle-mcp (if body (utf8->string body) "{}")))))
     (else
      (values (build-response #:code 200 #:headers '((content-type . (text/html (charset . "utf-8")))))
              (dashboard))))))

(display (string-append "ratchet serve (guile) on http://127.0.0.1:" (number->string port) "/\n"))
(run-server handler 'http `(#:addr ,(inet-pton AF_INET "127.0.0.1") #:port ,port))
