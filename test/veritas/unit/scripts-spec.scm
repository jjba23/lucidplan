;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The scripts a page inlines, and whether they are the ones the compiler wrote.
;;;
;;; The six scripts the pages carry -- and the search box's -- are written in
;;; TypeScript under `resources/ts' and compiled into `pub/js', which the
;;; framework reads at start-up and writes into the page.  The compiled file is
;;; checked in because it is what an instance serves, so it is also a file that
;;; can be forgotten: a script left as it was before the last edit is a page
;;; running code nobody wrote, which is what this suite is here to notice.
;;;
;;; The compiler is `tsc', from the manifest (`node-typescript'): a source that
;;; does not type-check is a red test, not a page that throws at the first
;;; reader.
;;;
;;;
;;; Code:

(define-module (veritas unit scripts-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 ftw)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:export (spec))

;;; Where the scripts are written, and where the compiler puts them.
(define source-dir
  "resources/ts")

(define script-dir
  "pub/js")

;;; Where a check compiles to.  It is under `tmp/', which the checkout does not
;;; track, so a check leaves nothing behind in the tree it read.
(define check-dir
  "tmp/scripts-check")

(define (stems dir suffix)
  "The file names of DIR that end in SUFFIX, without it, sorted.

A directory that is not there has no files, which is what a test comparing the
two sets wants to be told rather than an error."
  (sort (map (lambda (name)
               (string-drop-right name (string-length suffix)))
             (filter (lambda (name)
                       (string-suffix? suffix name))
                     (or (scandir dir (lambda (name)
                                        (not (member name '("." "..")))))
                         '())))
        string<?))

(define (scheme-sources dir)
  "Every `.scm' file under DIR, recursively."
  (file-system-fold (lambda (path stat result)
                      (and (eq? 'directory (stat:type stat))
                           (not (string=? path ".git"))))
                    (lambda (path stat result)
                      (if (string-suffix? ".scm" path)
                          (cons path result)
                          result))
                    (lambda (path stat result)
                      result)
                    (lambda (path stat result)
                      result)
                    (lambda (path stat result)
                      result)
                    (lambda (path stat errno result)
                      result)
                    '()
                    dir))

(define (slurp path)
  "The whole of PATH as a string, or #f when it is not there."
  (and (file-exists? path)
       (call-with-input-file path get-string-all)))

(define (compile-sources!)
  "Compile the TypeScript sources into the check directory.

Answers #t when the compiler accepted every source, and #f when it did not --
a source that does not type-check, or a compiler that is not installed."
  (catch #t
    (lambda ()
      (eqv? 0 (status:exit-val (system* "tsc" "-p" "tsconfig.json"
                                        "--outDir" check-dir))))
    (lambda _
      #f)))

(define (stale-scripts)
  "The scripts whose checked-in copy is not what the compiler writes."
  (if (not (file-exists? check-dir))
      '(the compiler did not write anything)
      (filter (lambda (stem)
                (not (equal? (slurp (string-append script-dir "/" stem ".js"))
                             (slurp (string-append check-dir "/" stem ".js")))))
              (stems source-dir ".ts"))))

(define function-declaration-regexp
  (make-regexp "^function [A-Za-z0-9_$]+\\("))

(define (javascript-written-into-a-view)
  "True when a Scheme source carries a script body of its own.

A function declaration is written at the left margin of the source it is in, and
a word of prose followed by a parenthesis is not one -- so what is looked for is
`function', a name, and the argument list that follows it, where a `.scm' file
would be writing a script rather than inlining a compiled one."
  (any (lambda (path)
         (call-with-input-file path
           (lambda (port)
             (let loop ((line (read-line port)))
               (cond ((eof-object? line) #f)
                     ((regexp-exec function-declaration-regexp line) #t)
                     (else (loop (read-line port))))))))
       (append (scheme-sources "app") (scheme-sources "lib"))))

(define scripts-suite
  (suite "the scripts the pages inline"
         (test "every one of them is written in TypeScript"
               (assert-equal #:name "the sources and the scripts served are the same set"
                             #:expect (stems script-dir ".js")
                             #:got (stems source-dir ".ts")))
         (test "every one of them is the script the compiler wrote"
               (assert-true (compile-sources!)
                            #:name "the sources compile")
               (assert-equal #:name "no checked-in script is behind its source"
                             #:expect '()
                             #:got (stale-scripts)))
         (test "no view writes a script of its own"
               (assert-false (javascript-written-into-a-view)
                             #:name "a function is declared in a source, not a page"))))

(define (spec)
  (veritas-run scripts-suite))
