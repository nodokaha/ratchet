;;;; Propagation: code effective risk = max of own risk and all
;;;; transitively called code (SPEC rule 3). Undeclared code is
;;;; high with up-to R0 (rule 2); contact allowed iff target R
;;;; <= up-to (rule 4). Loaded after risk.lisp, same package.
;;;; The registry is a parameter: the CL side (kernel.lisp)
;;;; builds it from a .rat file, the demo uses a fixed one.

(in-package #:ratchet-coalton)

(coalton-toplevel
  ;; Code risk lattice: low < medium < high (SPEC rule 1).
  (define-type CodeRisk Low Medium High)

  (declare code-risk-rank (CodeRisk -> Integer))
  (define (code-risk-rank r)
    (match r
      ((Low) 0)
      ((Medium) 1)
      ((High) 2)))

  (declare code-risk-name (CodeRisk -> String))
  (define (code-risk-name r)
    (match r
      ((Low) "low")
      ((Medium) "medium")
      ((High) "high")))

  (declare code-risk-join (CodeRisk * CodeRisk -> CodeRisk))
  (define (code-risk-join a b)
    (if (<= (code-risk-rank a) (code-risk-rank b)) b a))

  ;; A code declaration: name, own risk, up-to (touch ceiling),
  ;; calls (code names), touches (target names).
  (define-type CodeDecl
    (CodeDecl String CodeRisk Risk (List String) (List String)))

  (declare make-code-decl
    (String * CodeRisk * Risk * (List String) * (List String)
     -> CodeDecl))
  (define (make-code-decl name own up-to calls touches)
    (CodeDecl name own up-to calls touches))

  (declare contains-string (String * (List String) -> Boolean))
  (define (contains-string x xs)
    (match xs
      ((Nil) False)
      ((Cons y ys) (if (== x y) True (contains-string x ys)))))

  (declare find-code-in (String * (List CodeDecl) -> (Optional CodeDecl)))
  (define (find-code-in name decls)
    (match decls
      ((Nil) None)
      ((Cons d rest)
       (match d
         ((CodeDecl n _ _ _ _)
          (if (== n name) (Some d) (find-code-in name rest)))))))

  ;; Effective risk with a visited set: revisiting a node
  ;; contributes Low (bottom), so cycles resolve to the max
  ;; around the cycle. Undeclared code is High (SPEC rule 2),
  ;; forced through the None branch, not a default value.
  (declare effective-code-risk-in ((List CodeDecl) * String -> CodeRisk))
  (define (effective-code-risk-in decls name)
    (effective-code-risk/visited decls name Nil))

  (declare effective-code-risk/visited
    ((List CodeDecl) * String * (List String) -> CodeRisk))
  (define (effective-code-risk/visited decls name visited)
    (if (contains-string name visited)
        Low
        (match (find-code-in name decls)
          ((None) High)
          ((Some decl)
           (match decl
             ((CodeDecl _ own _ calls _)
              (fold code-risk-join own
                    (map (fn (callee)
                           (effective-code-risk/visited
                            decls callee (Cons name visited)))
                         calls))))))))

  ;; Touch ceiling: undeclared code may touch only R0.
  (declare code-up-to-in ((List CodeDecl) * String -> Risk))
  (define (code-up-to-in decls name)
    (match (find-code-in name decls)
      ((None) R0)
      ((Some decl)
       (match decl
         ((CodeDecl _ _ up-to _ _) up-to)))))

  ;; Contact matrix cell: target effective R <= code up-to.
  ;; Undeclared target falls to R2 via effective-risk.
  (declare can-touch-in
    ((List CodeDecl) * (List TargetDecl) * String * String -> Boolean))
  (define (can-touch-in codes targets code-name target-name)
    (risk-le (effective-risk (lookup-target-in targets target-name))
             (code-up-to-in codes code-name)))

  ;; Small fixed registry for the demo (core-demo.lisp).
  (declare code-registry ((List CodeDecl)))
  (define code-registry
    (make-list
     (CodeDecl "app" Low R2
               (make-list "helper")
               (make-list "db" "mystery"))
     (CodeDecl "helper" Medium R1
               (make-list "vault-reader")
               (make-list "db"))
     (CodeDecl "vault-reader" High R3
               Nil
               (make-list "secrets"))
     ;; A call cycle, to show the fixed point terminates.
     (CodeDecl "ping" Low R0 (make-list "pong") Nil)
     (CodeDecl "pong" Medium R0 (make-list "ping") Nil)))

  (declare effective-code-risk (String -> CodeRisk))
  (define (effective-code-risk name)
    (effective-code-risk-in code-registry name))

  (declare can-touch (String * String -> Boolean))
  (define (can-touch code-name target-name)
    (can-touch-in code-registry demo-targets code-name target-name))

  (declare describe-contact (String * String -> String))
  (define (describe-contact code-name target-name)
    (<> code-name
        (<> " -> "
            (<> target-name
                (if (can-touch code-name target-name)
                    " : touch OK"
                    " : touch DENIED"))))))
