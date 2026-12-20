;;;; Ratchet monotonicity (SPEC rule 5): the check set may not
;;;; shrink without a retire statement giving a reason. The verdict
;;;; enumerates checks that vanished without being retired --
;;;; the same shape as the uncovered set (rule 6).
;;;; Loaded after risk.lisp and propagation.lisp, same package.

(in-package #:ratchet-coalton)

(coalton-toplevel
  ;; A retire statement: check id + reason. Reason is required by
  ;; the SPEC; emptiness is a runtime check (see retired-ids),
  ;; because String alone cannot enforce non-emptiness.
  (define-type Retire (Retire String String))

  (declare make-retire (String * String -> Retire))
  (define (make-retire id reason)
    (Retire id reason))

  (declare retired-ids ((List Retire) -> (List String)))
  (define (retired-ids retires)
    (match retires
      ((Nil) Nil)
      ((Cons r rest)
       (match r
         ((Retire id reason)
          (if (== reason "")
              (retired-ids rest)
              (Cons id (retired-ids rest))))))))

  (define-type RatchetVerdict
    Pass
    (Violation (List String)))

  ;; old \ new \ retired-with-reason, in old-set order.
  (declare vanished-unretired
    ((List String) * (List String) * (List Retire) -> (List String)))
  (define (vanished-unretired old new retires)
    (let ((retired (retired-ids retires)))
      (filter (fn (id)
                (and (not (contains-string id new))
                     (not (contains-string id retired))))
              old)))

  (declare check-monotonicity
    ((List String) * (List String) * (List Retire) -> RatchetVerdict))
  (define (check-monotonicity old new retires)
    (let ((gone (vanished-unretired old new retires)))
      (match gone
        ((Nil) Pass)
        ((Cons _ _) (Violation gone)))))

  (declare count-strings ((List String) -> Integer))
  (define (count-strings xs)
    (match xs
      ((Nil) 0)
      ((Cons _ rest) (+ 1 (count-strings rest)))))

  (declare join-strings ((List String) -> String))
  (define (join-strings xs)
    (match xs
      ((Nil) "")
      ((Cons x rest)
       (match rest
         ((Nil) x)
         ((Cons _ _) (<> x (<> ", " (join-strings rest))))))))

  ;; Uncovered-style count: how many checks vanished unexplained.
  (declare describe-verdict (RatchetVerdict -> String))
  (define (describe-verdict verdict)
    (match verdict
      ((Pass) "PASS (check set did not shrink unexplained)")
      ((Violation gone)
       (<> "VIOLATION uncovered="
           (<> (match (count-strings gone)
                 ;; small counts only in this demo; render via cases
                 (0 "0") (1 "1") (2 "2") (3 "3") (_ "4+"))
               (<> " vanished without retire: "
                   (join-strings gone))))))))
