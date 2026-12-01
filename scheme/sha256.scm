;; sha256.scm — 純 Scheme の SHA-256（Weinholt の hashing と同じ流儀）
;; 文字列（バイト列として扱う）の SHA-256 を16進文字列で返す手続き sha256 を定義する。

(define mask32 4294967295)
(define (u32 x) (bitwise-and x mask32))
(define (rotr x n)
  (u32 (bitwise-ior (arithmetic-shift x (- n))
                    (arithmetic-shift x (- 32 n)))))
(define (list-ref xs n) (if (zero? n) (car xs) (list-ref (cdr xs) (- n 1))))
(define (range a b) (if (>= a b) '() (cons a (range (+ a 1) b))))

(define K
  '(1116352408 1899447441 3049323471 3921009573 961987163 1508970993
    2453635748 2870763221 3624381080 310598401 607225278 1426881987
    1925078388 2162078206 2614888103 3248222580 3835390401 4022224774
    264347078 604807628 770255983 1249150122 1555081692 1996064986
    2554220882 2821834349 2952996808 3210313671 3336571891 3584528711
    113926993 338241895 666307205 773529912 1294757372 1396182291
    1695183700 1986661051 2177026350 2456956037 2730485921 2820302411
    3259730800 3345764771 3516065817 3600352804 4094571909 275423344
    430227734 506948616 659060556 883997877 958139571 1322822218
    1537002063 1747873779 1955562222 2024104815 2227730452 2361852424
    2428436474 2756734187 3204031479 3329325298))

(define H0
  '(1779033703 3144134277 1013904242 2773480762
    1359893119 2600822924 528734635 1541459225))

(define (bytes-of s)
  (map (lambda (i) (string-byte-ref s i)) (range 0 (string-length s))))

(define (pad bytes)
  (let ((bitlen (* (length bytes) 8)))
    (define (zeros n) (if (zero? n) '() (cons 0 (zeros (- n 1)))))
    (let ((with80 (append bytes (list 128))))
      (let ((z (modulo (- 56 (modulo (length with80) 64)) 64)))
        (append with80 (zeros z)
                (map (lambda (sh) (bitwise-and (arithmetic-shift bitlen (- sh)) 255))
                     '(56 48 40 32 24 16 8 0)))))))

(define (word-at bytes i)
  (bitwise-ior (arithmetic-shift (list-ref bytes (* i 4)) 24)
               (arithmetic-shift (list-ref bytes (+ (* i 4) 1)) 16)
               (arithmetic-shift (list-ref bytes (+ (* i 4) 2)) 8)
               (list-ref bytes (+ (* i 4) 3))))

(define (build-w block)
  (define (go w i)
    (if (= i 64) w
        (let ((x (list-ref w (- i 15))) (y (list-ref w (- i 2))))
          (let ((s0 (bitwise-xor (rotr x 7) (rotr x 18) (arithmetic-shift x -3)))
                (s1 (bitwise-xor (rotr y 17) (rotr y 19) (arithmetic-shift y -10))))
            (go (append w (list (u32 (+ (list-ref w (- i 16)) s0
                                        (list-ref w (- i 7)) s1))))
                (+ i 1))))))
  (go (map (lambda (i) (word-at block i)) (range 0 16)) 16))

(define (round state i w)
  (let ((a (list-ref state 0)) (b (list-ref state 1)) (c (list-ref state 2))
        (d (list-ref state 3)) (e (list-ref state 4)) (f (list-ref state 5))
        (g (list-ref state 6)) (h (list-ref state 7)))
    (let ((S1 (bitwise-xor (rotr e 6) (rotr e 11) (rotr e 25)))
          (ch (bitwise-xor (bitwise-and e f) (bitwise-and (bitwise-not e) g)))
          (S0 (bitwise-xor (rotr a 2) (rotr a 13) (rotr a 22)))
          (mj (bitwise-xor (bitwise-and a b) (bitwise-and a c) (bitwise-and b c))))
      (let ((t1 (u32 (+ h S1 ch (list-ref K i) (list-ref w i))))
            (t2 (u32 (+ S0 mj))))
        (list (u32 (+ t1 t2)) a b c (u32 (+ d t1)) e f g)))))

(define (add-states xs ys)
  (if (null? xs) '() (cons (u32 (+ (car xs) (car ys))) (add-states (cdr xs) (cdr ys)))))

(define (process-block H block)
  (let ((w (build-w block)))
    (let ((st (fold-left (lambda (i acc) (round acc i w)) H (range 0 64))))
      (add-states H st))))

(define (take n xs) (if (or (zero? n) (null? xs)) '() (cons (car xs) (take (- n 1) (cdr xs)))))
(define (drop n xs) (if (or (zero? n) (null? xs)) xs (drop (- n 1) (cdr xs))))

(define (process-all H bytes)
  (if (null? bytes) H
      (process-all (process-block H (take 64 bytes)) (drop 64 bytes))))

(define hexdigits "0123456789abcdef")
(define (byte->hex b)
  (string-append (substring hexdigits (quotient b 16) (+ (quotient b 16) 1))
                 (substring hexdigits (modulo b 16) (+ (modulo b 16) 1))))
(define (word->hex w)
  (apply string-append
         (map (lambda (sh) (byte->hex (bitwise-and (arithmetic-shift w (- sh)) 255)))
              '(24 16 8 0))))

(define (sha256 s)
  (apply string-append (map word->hex (process-all H0 (pad (bytes-of s))))))
