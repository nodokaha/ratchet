;;;; Demo driver for propagation + monotonicity. Loaded last.

(in-package #:ratchet-coalton)

(cl:defun run-core-demo ()
  (cl:format cl:t "== propagation ==~%")
  (cl:format cl:t "effective app (low -> helper medium -> vault-reader high) = ~A~%"
          (coalton (code-risk-name (effective-code-risk "app"))))
  (cl:format cl:t "effective helper = ~A~%"
          (coalton (code-risk-name (effective-code-risk "helper"))))
  (cl:format cl:t "effective ping (cycle ping<->pong) = ~A~%"
          (coalton (code-risk-name (effective-code-risk "ping"))))
  (cl:format cl:t "effective undeclared-code = ~A (undeclared code is high)~%"
          (coalton (code-risk-name (effective-code-risk "undeclared-code"))))
  (cl:format cl:t "~A~%" (coalton (describe-contact "app" "db")))
  (cl:format cl:t "~A (undeclared target falls to R2, app up-to R2)~%"
          (coalton (describe-contact "app" "mystery")))
  (cl:format cl:t "~A (db is R2, helper up-to R1)~%"
          (coalton (describe-contact "helper" "db")))
  (cl:format cl:t "~A~%" (coalton (describe-contact "vault-reader" "secrets")))
  (cl:format cl:t "~A (undeclared code up-to R0)~%"
          (coalton (describe-contact "undeclared-code" "cache")))
  (cl:format cl:t "== monotonicity ==~%")
  ;; old checks; new drops scenario:smoke with no retire -> violation
  (cl:format cl:t "drop without retire: ~A~%"
          (coalton
           (describe-verdict
            (check-monotonicity
             (make-list "invariant:db/no-loss" "scenario:smoke"
                        "scenario:restart")
             (make-list "invariant:db/no-loss" "scenario:restart")
             Nil))))
  ;; same drop, but retired with a reason -> pass
  (cl:format cl:t "drop with retire+reason: ~A~%"
          (coalton
           (describe-verdict
            (check-monotonicity
             (make-list "invariant:db/no-loss" "scenario:smoke"
                        "scenario:restart")
             (make-list "invariant:db/no-loss" "scenario:restart")
             (make-list (Retire "scenario:smoke"
                                "superseded by scenario:restart"))))))
  ;; retire with empty reason does not count -> still violation
  (cl:format cl:t "drop with retire but empty reason: ~A~%"
          (coalton
           (describe-verdict
            (check-monotonicity
             (make-list "invariant:db/no-loss" "scenario:smoke")
             (make-list "invariant:db/no-loss")
             (make-list (Retire "scenario:smoke" ""))))))
  ;; growth is always fine
  (cl:format cl:t "growth only: ~A~%"
          (coalton
           (describe-verdict
            (check-monotonicity
             (make-list "invariant:db/no-loss")
             (make-list "invariant:db/no-loss" "scenario:new")
             Nil)))))
