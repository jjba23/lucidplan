;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The theme a page is read in, and the way past the bar.
;;;
;;; A page offers three themes and one control.  What can go wrong here is not
;;; the colours -- those are the stylesheet's, and a browser's to disagree with
;;; -- but the three things a reader depends on before a colour is painted at
;;; all: that the control offers every theme and names the one in force, that
;;; each row submits the value the script knows how to paint, and that the
;;; script which paints it is in the page.  A theme that exists in the sheet
;;; and is not reachable from the bar is a theme nobody has.
;;;
;;; The skip link is here beside it for the same reason: it is markup, it comes
;;; first, and if it is missing from the page there is nothing a stylesheet can
;;; do about it.

(define-module (veritas unit theme-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (lucidplan html)
  #:export (spec))

(define (translate msgid)
  "The translator a page is handed, said plainly: a test reads English."
  msgid)

(define menu
  (render-page (theme-picker translate)))

(define (holds? text needle)
  (if (string-contains text needle) #t #f))

;; The three rows, as the markup writes them: the value the script is handed,
;; and the words a reader reads.
(define rows
  '(("light" "light") ("dark" "dark") ("contrast" "high contrast")))

(define (all-hold? needles)
  "True when every NEEDLE is in the menu."
  (every (lambda (needle) (holds? menu needle)) needles))

(define (values-of rows)
  (map (lambda (row) (string-append "value=\"" (car row) "\"")) rows))

(define (words-of rows)
  (map (lambda (row) (string-append ">" (cadr row) "</option>")) rows))

(define theme-suite
  (suite "the theme a reader chooses"
         (test "the control offers every theme the sheet can paint"
               (assert-true (all-hold? (values-of rows))
                            #:name "a row for light, dark and high contrast"))
         (test "each row says what the theme is called"
               (assert-true (all-hold? (words-of rows))
                            #:name "the words a reader picks the theme by"))
         (test "the control is named for assistive technology"
               ;; The words on the control are the theme in force, so a name
               ;; read from them would change with the choice and never say
               ;; what the control is for.  The label is `sr-only': present,
               ;; bound, and not spent on the bar.
               (assert-true (holds? menu "for=\"theme\"")
                            #:name "a label bound to the control")
               (assert-true (holds? menu "sr-only")
                            #:name "and one a sighted reader does not need"))
         (test "the page carries the script that paints it"
               ;; `theme.js' is written into the head, so the theme is true
               ;; before the body is painted: a page that arrived light and
               ;; turned dark a moment later is one that flickered, and the
               ;; contrast theme is the one where that hurts.
               (let ((script (assoc-ref asset-library "pub/js/theme.js")))
                 (assert-true (if script #t #f)
                              #:name "the script is a file the page carries")
                 (assert-true (holds? script "data-contrast")
                              #:name "and it is the one that knows the third theme")
                 (assert-true (holds? script "prefers-contrast")
                              #:name "and asks the system before it guesses")))))

(define house-sheet
  (call-with-input-file "pub/css/lucidplan-luxe.css" get-string-all))

(define house-suite
  (suite "the house sheet answers for the three things the bar promises"
         (test "the skip link is off the page until it is focused"
               ;; `clip-path' rather than `display: none': a hidden element
               ;; cannot receive the tab that would reveal it.
               (assert-true (holds? house-sheet ".lp-skip {")
                            #:name "the link has styles of its own")
               (assert-true (holds? house-sheet ".lp-skip:focus-visible")
                            #:name "and is revealed by focus"))
         (test "a control wears a hairline rather than a frame"
               (assert-true (holds? house-sheet
                                    "button[class*=\"border-2\"]")
                            #:name "the rule names the controls that framed themselves")
               (assert-true (holds? house-sheet "border-width: 1px")
                            #:name "and draws one pixel of it"))
         (test "the third theme has a layer of its own"
               ;; The theme travels as `data-theme=\"dark\"' plus this
               ;; attribute, so the palette's dark half still applies; what the
               ;; attribute buys is the alpha removed from the surfaces.
               (assert-true (holds? house-sheet "[data-contrast=\"more\"]")
                            #:name "the contrast layer is in the sheet")
               (assert-true (holds? house-sheet
                                    ".dark\\:bg-onyx-900\\/75")
                            #:name "it takes the alpha off a frosted surface")
               (assert-true (holds? house-sheet
                                    "[data-contrast=\"more\"] :focus-visible")
                            #:name "and gives focus a ring that can be found"))))

(define (spec)
  (veritas-run theme-suite house-suite))
