;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Whether a password is the one a row was written with.
;;;
;;; A row keeps a salt and the SHA-256 of the password with that salt, so
;;; signing in is a comparison.  The row is found by address, and an address
;;; nobody signed up with answers nothing at all -- which is the case these
;;; readings are here for: it has to be refused, and refused the same way a
;;; wrong password is, rather than raise where it is compared.
;;;
;;; The row below is a real one: `hunter2' with the salt `s3salt' hashes to the
;;; digest it carries, written here out of band, so what is read is the module's
;;; own work rather than the same computation made twice in one run.

(define-module (veritas unit credentials-spec)
  #:use-module (veritas veritas)
  #:use-module (lucidplan auth)
  #:export (spec))

(define a-row
  '((id . "9d3f0f7a-0000-4000-8000-000000000000")
    (username . "Lena")
    (email . "lena@example.org")
    (salt . "s3salt")
    (password
     .
     "6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8")))

(define credentials-suite
  (suite "a row says whether a password is its own"
         (test "the password the row was written with is accepted"
               (assert-true (password-matches? "hunter2" a-row)
                            #:name "the password the row holds is accepted"))
         (test "another password is refused"
               (assert-false (password-matches? "hunter2!" a-row)
                             #:name "a password the row does not hold is refused"))
         (test "an address nobody signed up with is refused, not an error"
               #:shuffle? #f
               (assert-false (password-matches? "hunter2" #f)
                             #:name "no row answers no match"))
         (test "a request that carried no password is refused"
               (assert-false (password-matches? #f a-row)
                             #:name "no password answers no match"))))

(define (spec)
  (veritas-run credentials-suite))
