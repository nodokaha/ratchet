;;;; Boundary: parse a .rat file on the Common Lisp (dynamic)
;;;; side, hand declarations to the Coalton kernel, and print
;;;; the cage / touch matrix in the same line format the
;;;; Scheme difftest uses (CAGE / MATRIX), so the three
;;;; kernels can be diffed against each other.
;;;;
;;;; Only target/code declarations are read here; needs,
;;;; invariant/scenario/incident/retire handling stays with
;;;; the Python and Scheme kernels for now.

(in-package #:ratchet-coalton)

(cl:defun sym-name (x)
  (cl:string-downcase (cl:symbol-name x)))

(cl:defun risk-of-symbol (x)
  (cl:case x
    (r0 (r0)) (r1 (r1)) (r2 (r2)) (r3 (r3))
    (cl:otherwise (cl:error "unknown risk level: ~A" x))))

(cl:defun code-risk-of-symbol (x)
  (cl:case x
    (low (low)) (medium (medium)) (high (high))
    (cl:otherwise (cl:error "unknown code risk: ~A" x))))

(cl:defun plist-get (plist key)
  (cl:loop :for (k v) :on plist :by #'cl:cddr
           :when (cl:eq k key) :return v))

(cl:defun read-forms (path)
  (cl:with-open-file (in path)
    (cl:let ((cl:*read-eval* cl:nil)
             (cl:*package* (cl:find-package '#:ratchet-coalton)))
      (cl:loop :for form = (cl:read in cl:nil :eof)
               :until (cl:eq form :eof)
               :collect form))))

;; Returns (values target-decls code-decls target-names code-names).
(cl:defun decls-from-file (path)
  (cl:let (targets codes target-names code-names)
    (cl:dolist (form (read-forms path))
      (cl:when (cl:consp form)
        (cl:case (cl:first form)
          (target
           (cl:let ((name (sym-name (cl:second form)))
                    (risk (plist-get (cl:cddr form) :risk)))
             (cl:push (make-target-decl name (risk-of-symbol risk))
                      targets)
             (cl:push name target-names)))
          (code
           (cl:let* ((name (sym-name (cl:second form)))
                     (args (cl:cddr form))
                     (risk (plist-get args :risk))
                     (up-to (plist-get args :up-to))
                     (calls (plist-get args :calls)))
             (cl:push (make-code-decl
                       name
                       (code-risk-of-symbol risk)
                       ;; SPEC rule 2: no :up-to means R0.
                       (cl:if up-to (risk-of-symbol up-to) (r0))
                       (cl:mapcar #'sym-name calls)
                       cl:nil)
                      codes)
             (cl:push name code-names))))))
    (cl:values (cl:nreverse targets) (cl:nreverse codes)
               (cl:nreverse target-names) (cl:nreverse code-names))))

(cl:defun run-kernel (path)
  (cl:multiple-value-bind (targets codes target-names code-names)
      (decls-from-file path)
    (cl:dolist (name code-names)
      (cl:format cl:t "CAGE ~A eff=~A up-to=~A~%"
                 name
                 (code-risk-name (effective-code-risk-in codes name))
                 (risk-name (code-up-to-in codes name)))
      (cl:dolist (target target-names)
        (cl:format cl:t "MATRIX ~A ~A ~A~%"
                   name target
                   (cl:if (can-touch-in codes targets name target)
                          "ok" "ng"))))))
