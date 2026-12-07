;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The deployment's log, read as a reader reads it: what a line carries.
;;;
;;; Three things have to be true of a line for a log to be worth keeping, and
;;; each is read here.  It has to name the request it was written for -- one id,
;;; the same in the access line the framework writes at the end of the request
;;; and in every line the application wrote while serving it -- and that id has
;;; to be the one the caller sent when a proxy named the request, so a support
;;; ticket and the log agree.  It has to carry the trace the request arrived in,
;;; and it has to start one when the request arrived without one, because an
;;; untraced deployment still needs one id per request to grep for.
;;;
;;; The lines below are read out of a logger whose destination is a string: the
;;; deployment's own logger is replaced for the reading and put back afterwards,
;;; and what is looked at is the text a destination really receives rather than
;;; the alist a call site meant to attach.  The ids are then read back out of
;;; that text, which is the only way to be sure the seam that formats a line and
;;; the seam that wrote the context agree.

(define-module (veritas unit log-spec)
  #:use-module (veritas veritas)
  #:use-module (lucidplan log)
  #:use-module (scriba console)
  #:use-module (scriba scriba)
  #:use-module (web request)
  #:use-module (web uri)
  #:use-module (srfi srfi-13)
  #:use-module (ice-9 threads)
  #:use-module (ice-9 format)
  #:export (spec))

;;; ====== Reading a line ======

;; The destination the readings are taken from.  One port for the whole file: a
;; line is read by what it added, so the text before it is what is cut away.
(define captured
  (open-output-string))

(define (a-logger)
  "The logger the lines under test are written through, into `captured'."
  (%make-scriba-console-logger #:name 'log-spec
                               #:level 'debug
                               #:out-port captured
                               #:flush-port? #t))

;; Scriba's seam is process-wide: a logger installed here is the one every line
;; in this process resolves, so it is installed for the readings and then the one
;; the run started with is put back, whatever the readings found.
(define installed-before #f)

(define (written-by thunk)
  "The lines THUNK added to the destination, as one string."
  (set! installed-before (current-logger))
  (set-current-logger! (a-logger))
  (dynamic-wind
    (lambda () #t)
    (lambda ()
      (let ((before (string-length (get-output-string captured))))
        (thunk)
        (let ((after (get-output-string captured)))
          (substring after before (string-length after)))))
    (lambda ()
      (set-current-logger! (or installed-before
                               (a-logger))))))

;;; ====== The requests the readings are about ======

(define* (a-request #:key (path "/projects/lucidplan") (headers '()))
  "A GET request for PATH, carrying HEADERS."
  (build-request (build-uri 'http #:host "localhost" #:path path)
                 #:method 'GET
                 #:headers headers))

;; A traceparent as a service in a trace sends it: version 00, a trace id, the
;; caller's span and the sampled flag.
(define a-trace-id
  "4bf92f3577b34da6a3ce929d0e0e4736")

(define a-caller-span
  "00f067aa0ba902b7")

(define a-traceparent
  (format #f "00-~a-~a-01" a-trace-id a-caller-span))

(define (hex-string? text length)
  "Is TEXT LENGTH characters of lowercase hexadecimal?"
  (and (string? text)
       (= (string-length text) length)
       (string-every (lambda (char)
                       (or (char<=? #\0 char #\9)
                           (char<=? #\a char #\f)))
                     text)))

;;; ====== The readings ======

(define log-suite
  (suite "the deployment's log"
         (test "a request is named, and keeps the trace it arrived in"
               #:shuffle? #f
               (let* ((request (a-request #:headers `((traceparent . ,a-traceparent))))
                      (name (serve-request! request #f))
                      (header (request-traceparent)))
                 (assert-equal #:name
                               "the id is the trace id the request arrived with, as no proxy named it"
                               #:expect a-trace-id
                               #:got name)
                 (assert-equal #:name
                               "and the header handed on continues that trace"
                               #:expect a-trace-id
                               #:got (and header
                                          (substring header 3 35)))
                 (assert-true (and header
                                   (not (string=? (substring header 36 52)
                                                  a-caller-span)))
                              #:name
                              "under a span of this process rather than the caller's")))
         (test "a request a proxy named is logged under the name it was given"
               #:shuffle? #f
               (assert-equal #:name
                             "the id of the proxy is the one the log carries"
                             #:expect "edge-7f3a91"
                             #:got (serve-request!
                                    (a-request #:headers '((x-request-id
                                                            . "edge-7f3a91")))
                                    #f)))
         (test "a request that arrived without a trace is still named"
               #:shuffle? #f
               (let* ((first (serve-request! (a-request) #f))
                      (second (serve-request! (a-request) #f)))
                 (assert-true (hex-string? first 32)
                              #:name "a root trace id is opened for it")
                 (assert-true (not (string=? first second))
                              #:name "and no two requests are handed the same one")))
         (test "a traceparent this process cannot read is not an error"
               #:shuffle? #f
               (let ((name (serve-request! (a-request #:headers '((traceparent
                                                                   . "00-nope")))
                                           #f)))
                 (assert-true (hex-string? name 32)
                              #:name "the request is named by a trace of its own")))
         (test "a line carries the request, its path and its trace"
               #:shuffle? #f
               (serve-request! (a-request #:path "/tickets/6754abcd-0000-4000-8000-000000000000"
                                          #:headers `((traceparent . ,a-traceparent)))
                               #f)
               (let ((line (written-by (lambda ()
                                         (log-info! "the ticket was moved")))))
                 (assert-contains #:name
                                  "the message the caller wrote"
                                  #:expect line
                                  #:got "the ticket was moved")
                 (assert-contains #:name
                                  "the id of the request"
                                  #:expect line
                                  #:got (format #f "request-id=~a" a-trace-id))
                 (assert-contains #:name
                                  "the path it was written for"
                                  #:expect line
                                  #:got "/tickets/6754abcd")
                 (assert-contains #:name
                                  "and the trace it is part of"
                                  #:expect line
                                  #:got (format #f "trace-id=~a" a-trace-id))))
         (test "one event is one line, whatever the message spans"
               #:shuffle? #f
               (serve-request! (a-request) #f)
               (let* ((line (written-by (lambda ()
                                          (log-debug! "a query:~%~a" "select 1"))))
                      (lines (filter (lambda (each)
                                       (not (string-null? each)))
                                     (string-split (string-trim-right line)
                                                   #\newline))))
                 (assert-equal #:name
                               "a message with a newline in it is folded"
                               #:expect 1
                               #:got (length lines))
                 (assert-contains #:name
                                  "and keeps both of its halves"
                                  #:expect (car lines)
                                  #:got "select 1")))
         (test "the access line names what the handler's lines named"
               #:shuffle? #f
               (let* ((request (a-request #:path "/api/v1/tickets"
                                          #:headers `((traceparent . ,a-traceparent))))
                      (name (serve-request! request #f))
                      (access (written-by (lambda ()
                                            ((server-logger) 'client 200 'text/html
                                                             #:request request)))))
                 (assert-contains #:name
                                  "the request line the framework logs"
                                  #:expect access
                                  #:got "GET /api/v1/tickets -> 200 text/html")
                 (assert-contains #:name
                                  "the id the handler's lines carry"
                                  #:expect access
                                  #:got (format #f "request-id=~a" name))
                 (assert-contains #:name
                                  "and the trace the request is part of"
                                  #:expect access
                                  #:got (format #f "trace-id=~a" a-trace-id))))
         (test "a line written outside a request invents no request to name"
               #:shuffle? #f
               ;; A thread of its own, because what a thread is serving is what
               ;; it noted, and this one has noted nothing.
               (let ((line (join-thread
                            (call-with-new-thread
                             (lambda ()
                               (written-by (lambda ()
                                             (log-info! "the task says hello"))))))))
                 (assert-contains #:name
                                  "the line the task wrote is the one read"
                                  #:expect line
                                  #:got "the task says hello")
                 (assert-false (string-contains line "request-id=")
                               #:name "and it names no request it does not have")))
         (test "the fields of a request are the ones a line adds"
               #:shuffle? #f
               (serve-request! (a-request #:path "/me") #f)
               (let ((fields (current-line-fields)))
                 (assert-equal #:name
                               "the id, the method and the path"
                               #:expect (list 'request-id 'method 'path)
                               #:got (map car fields))
                 (assert-equal #:name
                               "with the path the request asked for"
                               #:expect "/me"
                               #:got (assq-ref fields 'path))))))

(define (spec)
  (veritas-run log-suite))
