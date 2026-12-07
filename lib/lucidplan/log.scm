;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The deployment's log: one logger, one trace per request, one id to grep.
;;;
;;; A log line is worth keeping when it can be joined to the other lines of the
;;; same thing, and LucidPlan had nothing that joined them.  Artanis' access
;;; lines and the lines the application wrote were separate islands: a 500 said
;;; which path failed and nothing about what the request did before it, and a
;;; deployment that traced its services had nowhere to hand the trace.  This
;;; module is the one place LucidPlan names logging, and it carries three
;;; things.
;;;
;;; The logger is Scriba's, read per line rather than captured once: a logger a
;;; deployment installed with `set-current-logger!' -- by a SIGHUP handler that
;;; moves a running server to another level, say -- is the one the next line
;;; goes through, and with none installed the logger the `SCRIBA_*' variables of
;;; the process describe is built on first use and kept.  `ENTRY' hands
;;; Artanis' own events to the same seam (`server-logger'), so the framework's
;;; access lines and the application's lines are one stream, in one format,
;;; going to one destination.
;;;
;;; The trace is the W3C one `(scriba trace)' speaks.  A request that arrives
;;; with a `traceparent' keeps its trace id and the caller's span, and this
;;; process opens a span of its own below it; a request that arrives without one
;;; opens a root trace, so even an untraced deployment has one id per request to
;;; grep for.  The trace is adopted once, when the request starts, rather than
;;; per line: every line a request writes names one span, and
;;; `request-traceparent' hands the next service -- or a link a reader follows
;;; from a log -- the header that continues the same trace.
;;;
;;; The request is the third: `serve-request!' notes the request this thread is
;;; serving, on the thread that serves it, so the lines a handler writes name
;;; the request and its path without the handler passing anything down, and
;;; Artanis' access line -- written on that same thread at the end of the
;;; request -- names the same ids.
;;;
;;; Nothing here decides format or destination: that is Scriba's, chosen by the
;;; environment (see "The server's log" in the manual).  What LucidPlan keeps is
;;; what it knows and the framework does not -- which request a line belongs to,
;;; and which trace continues where.

(define-module (lucidplan log)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module (web request)
  #:use-module (web uri)
  #:use-module (scriba auto)
  #:use-module (scriba scriba)
  #:use-module ((scriba text)
                #:select (single-line))
  #:use-module (scriba trace)
  #:use-module (scriba artanis)
  #:export (server-logger
            serve-request!
            log-trace!
            log-debug!
            log-info!
            log-success!
            log-warning!
            log-error!
            log-critical!
            log!
            with-request-context
            current-request
            current-request-id
            request-traceparent
            current-line-fields))

;;; ====== The logger, and writing one line ======

(define (deployment-logger)
  "The logger every line LucidPlan writes goes through.

Read per line rather than captured once, because that read is what lets a
deployment replace its logger while the process runs: a `SIGHUP' handler that
calls `set-current-logger!' changes the logger of the next line, while a caller
that had kept one would go on writing to the old one.  With nothing installed,
the logger the `SCRIBA_*' variables describe is built on first use and memoized
by `(scriba auto)'."
  (or (current-logger)
      (scriba-auto-logger)))

(define (level-procedure level)
  "The Scriba procedure that writes a line at LEVEL.

An unknown level raises here rather than silently writing at `info': the seven
levels are the vocabulary of every call site, and a misspelling is a bug in
LucidPlan, not a line a reader should be handed at the wrong severity."
  (case level
    ((trace) log-trace)
    ((debug) log-debug)
    ((info) log-info)
    ((success) log-success)
    ((warning) log-warning)
    ((error) log-error)
    ((critical) log-critical)
    (else (error "lucidplan log: no line is written at this level" level))))

(define (line-message format-string args)
  "FORMAT-STRING applied to ARGS, folded onto one line.

The format is applied here, and folded, rather than handed to Scriba as a format
string: one event is one line, and a message that spans several -- a query and
its statement, Guile's rendering of a syntax error -- would otherwise reach a
destination that frames one record per line as several.  A message with no
arguments is passed on as it is, so a lone `~' in it is a character rather than a
directive."
  (single-line
   (if (null? args)
       (if (string? format-string)
           format-string
           (format #f "~a" format-string))
       (apply format #f format-string args))))

(define (log! level format-string . args)
  "Write one line at LEVEL about whatever this thread is serving.

The line carries the trace of the request this thread serves, and the fields that
name it (`request-id', `method', `path'), then whatever context an enclosing
`with-log-context' bound.  Outside a request -- in a task `maak' runs, in the
REPL -- there is no request to name and none is invented.

What the line looks like is Scriba's: the layout, the destination and the level
a deployment keeps are the `SCRIBA_*' variables', so nothing here has to know
whether the line ends up in a console, a JSON stream, a file or syslog."
  (with-trace (fluid-ref %trace)
    (with-log-context (current-line-fields)
      ((level-procedure level) (deployment-logger)
                               (line-message format-string args)))))

(define (log-trace! format-string . args)
  "Write one TRACE line -- the finest step of a path worth following."
  (apply log! 'trace format-string args))

(define (log-debug! format-string . args)
  "Write one DEBUG line -- what a maintainer reads when something is off."
  (apply log! 'debug format-string args))

(define (log-info! format-string . args)
  "Write one INFO line -- the normal course of the deployment."
  (apply log! 'info format-string args))

(define (log-success! format-string . args)
  "Write one SUCCESS line -- an operation that did what it was asked to."
  (apply log! 'success format-string args))

(define (log-warning! format-string . args)
  "Write one WARNING line -- a fault the deployment carried on through."
  (apply log! 'warning format-string args))

(define (log-error! format-string . args)
  "Write one ERROR line -- an operation that did not complete."
  (apply log! 'error format-string args))

(define (log-critical! format-string . args)
  "Write one CRITICAL line -- the deployment cannot go on."
  (apply log! 'critical format-string args))

;;; ====== The request this thread is serving ======

;;; Guile gives each thread its own dynamic state, and Artanis serves a request
;;; on the thread that read it -- dispatching the route, writing the handler's
;;; lines and logging the access line all happen there.  So what is noted here
;;; when a request starts is still readable at the end of that request, and is
;;; never readable by another request on another thread.  A thread that serves
;;; the next request overwrites it (`serve-request!' runs again), which is what
;;; keeps a line from naming the request before last.
(define %request
  (make-fluid #f))

(define %request-id
  (make-fluid #f))

(define %trace
  (make-fluid #f))

(define (inbound-header request name)
  "The value of the header NAME in REQUEST, or #f when it carries none.

`request-headers' is Guile's symbol-keyed alist, which is what the adapter of
`(scriba artanis)' is handed too."
  (and request
       (assq-ref (request-headers request) name)))

(define (opened-trace request)
  "The trace REQUEST belongs to, adopting the one it carries or opening one.

A `traceparent' a proxy, a browser or another service sent is adopted the way a
service in a trace adopts it: the trace id and the caller's span are kept, the
flags travel on, and a fresh span id is opened here.  A request that carries none
-- or something malformed, which `(scriba trace)' refuses rather than raises on --
opens a root trace of its own, so one id names the request either way.

The trace is picked once, when the request starts, and kept: adopting it per line
would open a new span per line, and a log where every line of one request has a
different span is a log nothing can be grouped by."
  (let ((header (inbound-header request 'traceparent))
        (adopted #f))
    (call-with-traceparent header
                           (lambda () (set! adopted (current-trace))))
    (if adopted
        adopted
        (let ((root #f))
          (call-with-span (lambda () (set! root (current-trace))))
          root))))

(define (request-name request trace)
  "The name this deployment logs REQUEST under.

A proxy that names the requests it forwards has the last word: the id it wrote is
the one its own log and a support ticket carry, so the header wins.  Every other
request is named by the trace id opened for it, which is an id the access line
and the handler's lines both already carry -- one word to grep for, rather than
two ids for one request."
  (or (inbound-header request 'x-request-id)
      (assq-ref trace 'trace-id)))

(define (serve-request! request request-body)
  "Note the request this thread is about to serve, and the trace it is part of.

Registered once, in `ENTRY', with `(run-after-request! serve-request!)':
Artanis runs the hook on the thread that will serve the request, before the
route is dispatched, and the hook's answers are not used.  REQUEST-BODY is
Artanis' -- the body is read by the route, not here -- and is accepted because
the hook is called with it.

What is kept is what `log!' and the access line need, so that a line written
anywhere while this request is served names the link between them rather than
each line being its own island."
  (let* ((request (if (request? request)
                      request
                      #f))
         (trace (opened-trace request))
         (name (request-name request trace)))
    (fluid-set! %request request)
    (fluid-set! %trace trace)
    (fluid-set! %request-id name)
    name))

(define (current-request)
  "The request this thread is serving, or #f when it is serving none."
  (fluid-ref %request))

(define (current-request-id)
  "The id the request this thread is serving is logged under, or #f.

The same id the access line carries, so a page, an error report or a reader who
quotes an id names one request."
  (fluid-ref %request-id))

(define (request-traceparent)
  "The `traceparent' of the request this thread is serving, or #f.

Handing this to the next service -- a mail call, an API request -- continues the
trace across it: the trace id and flags travel, and the span id is the one this
process opened for the request, which is the parent a service below would name.
A thread serving no request has no trace to continue.

It is the trace noted when the request started rather than Scriba's
`current-traceparent', because that one is only bound inside a `with-trace' --
the span of one line -- and what a caller wants here is the span of the request."
  (let ((trace (fluid-ref %trace)))
    (and trace
         (format-traceparent trace))))

(define (current-line-fields)
  "The context pairs every line LucidPlan writes about the current request adds.

Empty outside a request: a task `maak' runs and the REPL serve no request, and a
line they write names no request it does not have."
  (let ((name (fluid-ref %request-id)))
    (if name
        (let ((request (fluid-ref %request)))
          (filter (lambda (pair)
                    (cdr pair))
                  (list (cons 'request-id name)
                        (cons 'method
                              (and request
                                   (request-method request)))
                        (cons 'path
                              (and request
                                   (let ((uri (request-uri request)))
                                     (and uri
                                          (uri-path uri))))))))
        '())))

(define (with-request-context thunk)
  "Call THUNK with the trace and the fields of the current request bound.

`log!' already binds both for the one line it writes; this is for a piece of work
that writes several -- a unit that writes a line per step of what it does -- so
the reader gets the same ids on all of them without the caller threading an
argument through."
  (with-trace (fluid-ref %trace)
    (with-log-context (current-line-fields)
      (thunk))))

;;; ====== The framework's own lines ======

(define (server-logger)
  "The procedure Artanis writes its events through; `ENTRY' installs it.

Two of the adapter's arguments are the reason this module exists rather than a
bare `(make-artanis-logger)':

`#:trace' adopts a request's `traceparent', so the access line of a request that
arrived inside a trace names the trace and the caller's span.  `#:context' adds
the fields the request is logged under here -- its id, and the span this process
opened for it -- so an untraced request is named as well, and every access line
carries the one id the handler's lines carry.

The fields are read from the request this thread noted rather than minted per
event, because the access line and the handler's lines have to agree; an event
that carries no request, or one this thread did not note, adds nothing rather
than an id of its own.

The severity of an event is the adapter's to decide, and it decides it well: a
4xx is a warning and a 5xx an error, so a deployment that keeps `warning' and
above keeps the refusals and drops the 2xx line of a busy server without
LucidPlan doing anything about it."
  (make-artanis-logger #:trace #t
                       #:context (lambda (request)
                                   (if (eq? request (fluid-ref %request))
                                       (let ((trace (fluid-ref %trace)))
                                         (append (if trace
                                                     (list (cons 'trace-id
                                                                 (assq-ref trace
                                                                           'trace-id))
                                                           (cons 'span-id
                                                                 (assq-ref trace
                                                                           'span-id)))
                                                     '())
                                                 (if (fluid-ref %request-id)
                                                     (list (cons 'request-id
                                                                 (fluid-ref %request-id)))
                                                     '())))
                                       '()))))
