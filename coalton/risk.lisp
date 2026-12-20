;;;; Risk lattice R0 < R1 < R2 < R3 in Coalton.
;;;; The typed kernel: propagation = join = maximum, and
;;;; "undeclared" is Optional, not nil (SPEC rules 1-2).
;;;; Parsing and file IO live on the Common Lisp side
;;;; (kernel.lisp); only judgement lives here.

(defpackage #:ratchet-coalton
  (:use #:coalton #:coalton-prelude)
  (:export #:run-demo #:run-core-demo #:run-kernel))

(in-package #:ratchet-coalton)

(coalton-toplevel
  (define-type Risk R0 R1 R2 R3)

  (declare risk-rank (Risk -> Integer))
  (define (risk-rank r)
    (match r
      ((R0) 0)
      ((R1) 1)
      ((R2) 2)
      ((R3) 3)))

  (declare risk-name (Risk -> String))
  (define (risk-name r)
    (match r
      ((R0) "R0")
      ((R1) "R1")
      ((R2) "R2")
      ((R3) "R3")))

  ;; Order comparison on the lattice.
  (declare risk-le (Risk * Risk -> Boolean))
  (define (risk-le a b)
    (<= (risk-rank a) (risk-rank b)))

  ;; Propagation: the join is the maximum.
  (declare risk-join (Risk * Risk -> Risk))
  (define (risk-join a b)
    (if (risk-le a b) b a))

  ;; Join over a list of dependencies; bottom is R0.
  (declare risk-join-all ((List Risk) -> Risk))
  (define (risk-join-all risks)
    (fold risk-join R0 risks))

  ;; A target declaration: name and declared risk.
  (define-type TargetDecl (TargetDecl String Risk))

  ;; Constructor wrapper so the CL side can build values
  ;; without depending on constructor representation.
  (declare make-target-decl (String * Risk -> TargetDecl))
  (define (make-target-decl name risk)
    (TargetDecl name risk))

  ;; Lookup returns Optional Risk: "not declared" is None,
  ;; which cannot be passed to risk-le / risk-join as-is.
  (declare lookup-target-in ((List TargetDecl) * String -> (Optional Risk)))
  (define (lookup-target-in decls name)
    (match decls
      ((Nil) None)
      ((Cons d rest)
       (match d
         ((TargetDecl n r)
          (if (== n name) (Some r) (lookup-target-in rest name)))))))

  ;; SPEC rule 2: undeclared target falls to R2 (narrow),
  ;; but the None case is explicit here, not hidden in nil.
  (declare effective-risk ((Optional Risk) -> Risk))
  (define (effective-risk found)
    (match found
      ((Some r) r)
      ((None) R2)))

  ;; Small fixed registry for the demo (core-demo.lisp).
  (declare demo-targets ((List TargetDecl)))
  (define demo-targets
    (make-list (TargetDecl "cache" R1)
               (TargetDecl "db" R2)
               (TargetDecl "secrets" R3)))

  (declare lookup-target (String -> (Optional Risk)))
  (define (lookup-target name)
    (lookup-target-in demo-targets name))

  (declare describe-lookup (String -> String))
  (define (describe-lookup name)
    (match (lookup-target name)
      ((Some r) (<> name (<> " declared " (risk-name r))))
      ((None) (<> name " undeclared -> effective R2")))))

(cl:defun run-demo ()
  (cl:format cl:t "join R1 R3        = ~A~%" (coalton (risk-name (risk-join R1 R3))))
  (cl:format cl:t "join R2 R0        = ~A~%" (coalton (risk-name (risk-join R2 R0))))
  (cl:format cl:t "join-all R0 R2 R1 = ~A~%"
          (coalton (risk-name (risk-join-all (make-list R0 R2 R1)))))
  (cl:format cl:t "join-all ()       = ~A~%"
          (coalton (risk-name (risk-join-all Nil))))
  (cl:format cl:t "R1 <= R2          = ~A~%" (coalton (risk-le R1 R2)))
  (cl:format cl:t "R3 <= R2          = ~A~%" (coalton (risk-le R3 R2)))
  (cl:format cl:t "~A~%" (coalton (describe-lookup "db")))
  (cl:format cl:t "~A~%" (coalton (describe-lookup "mystery")))
  (cl:format cl:t "effective mystery = ~A~%"
          (coalton (risk-name (effective-risk (lookup-target "mystery")))))
  (cl:format cl:t "propagate db+cache+undeclared = ~A~%"
          (coalton
           (risk-name
            (risk-join-all
             (make-list (effective-risk (lookup-target "db"))
                        (effective-risk (lookup-target "cache"))
                        (effective-risk (lookup-target "mystery"))))))))
