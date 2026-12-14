;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The stylesheet a page links, and whether it is the pruned one.
;;;
;;; `pub/css/lucidplan.olive.min.css' is generated: `maak olive-css' fetches the
;;; release stylesheet Olive CSS ships for this project and prunes it to the
;;; classes the sources name.  The file is checked in because it is what an
;;; instance serves, so it is also a file that can be forgotten -- a stylesheet
;;; left as the generator wrote it is four megabytes a page waits for, which is
;;; what this suite is here to notice.
;;;
;;;
;;; Code:

(define-module (veritas unit stylesheet-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (olive-css tree-shaking)
  #:use-module (lucidplan olive-css)
  #:export (spec))

;; The classes a page is painted with, sorted so a test reads as a set.
(define (sorted names)
  (sort names string<?))

(define (read-classes text)
  (sorted (quoted-classes text)))

(define sheet
  (call-with-input-file stylesheet-file
    get-string-all))

(define stylesheet-suite
  (suite "The stylesheet the pages read"
         (test "it is the pruned file, not the generated one"
               (assert-true (< (string-length sheet) 200000)
                            #:name "a page waits for kilobytes, not megabytes")
               (assert-true (> (string-length sheet) 1000)
                            #:name "and it is a stylesheet, not an empty file"))
         (test "it answers for the classes a page is painted with"
               (assert-true (defines-class? sheet "flex")
                            #:name "the layout a page is built with")
               (assert-true (defines-class? sheet "text-md")
                            #:name "and the type it is set in")
               ;; The classes below are the ones a scan that only followed
               ;; `mk-class' dropped: a type size handed to a component as a
               ;; keyword, the bar's own tint, a card's shadow, the drop
               ;; highlight a script paints.  Every one of them is a page that
               ;; renders and reads wrong, so the file is checked for them.
               (assert-true (defines-class? sheet "text-3xl")
                            #:name "a size handed to a heading")
               (assert-true (defines-class? sheet "bg-jeans-blue-500\\/90")
                            #:name "the tint the bar wears")
               (assert-true (defines-class? sheet "dark\\:bg-jeans-blue-900\\/75")
                            #:name "and the tint it wears in the dark theme")
               (assert-true (defines-class? sheet "bg-stone-100\\/75")
                            #:name "the tint a pane of glass wears")
               ;; A pane rounds itself with the step its own title bar and
               ;; status strip round their corners to, and that step is a
               ;; class the sheet has to carry: a pane whose rounding was
               ;; dropped is a square pane wearing rounded chrome, which is
               ;; what the front page's own hero was until the class was
               ;; named where a page can see it.
               (assert-true (defines-class? sheet "rounded-3xl")
                            #:name "the rounding a pane of glass wears")
               (assert-true (defines-class? sheet "shadow-lg")
                            #:name "the shadow under the bar")
               (assert-true (defines-class? sheet "sticky")
                            #:name "the bar's own position")
               (assert-true (defines-class? sheet "sr-only")
                            #:name "the words only a screen reader reads")
               (assert-true (defines-class? sheet "border-t-4")
                            #:name "the border a dragged card takes"))
         ;; A component names most of what it wears in its own defaults --
         ;; the plate a `select' is painted on, the padding a card body has,
         ;; the ink a `stat-card' sets its label in -- and a default is a
         ;; class this repository never quotes.  A scan that reads only this
         ;; tree drops them, and the component then renders with whatever the
         ;; theme it is not in would have said: a pale grey pill on a
         ;; near-black page, a label the colour of the card behind it.  So the
         ;; framework's own sources are scanned beside the views, and these
         ;; three are the classes that show it.
         (test "it answers for the classes a component names in its defaults"
               (assert-true (and (framework-directory) #t)
                            #:name "the framework's sources are on the load path")
               (assert-true (defines-class? sheet "dark\\:bg-onyx-700")
                            #:name "the plate a select wears in the dark theme")
               (assert-true (defines-class? sheet "px-6")
                            #:name "the padding a card body wears")
               (assert-true (defines-class? sheet "dark\\:text-stone-500")
                            #:name "the ink a stat-card sets its label in"))
         (test "the views ask for no opacity step the framework lacks"
               ;; `unsupported-steps' reads the release stylesheet, which a
               ;; build leaves in /tmp; without it the build's own report is the
               ;; guard, so the test says nothing rather than guessing.
               (assert-true (if (file-exists? shipped-stylesheet)
                                (null? (unsupported-steps))
                                #t)
                            #:name "every step a view names exists"))))

;;; ===== What a sheet answers for =====

;;; A name is answered from where a selector opens, not from anywhere the
;;; characters happen to appear: the report the build prints is only worth
;;; reading if a name it does not report is really in the sheet, and a value like
;;; `scale:1.1 1' would otherwise answer for a class called `1'.

(define sheet-answer-suite
  (suite "what a sheet answers for"
         (test "a rule answers for its class"
               (assert-true (defines-class? ".text-3xl{font-size:2.00rem;}"
                                            "text-3xl")
                            #:name "the class the rule opens with"))
         (test "a class listed beside another is answered"
               (assert-true (defines-class? ".a{b:c},.p-2{d:e}" "p-2")
                            #:name "the second selector of the list"))
         (test "a longer name does not answer for a shorter one"
               (assert-false (defines-class? ".p-24{padding:5.76rem;}" "p-2")
                             #:name "`.p-24{' is not `.p-2'"))
         (test "a dot inside a declaration's value is not a selector"
               (assert-false (defines-class? ".scale-x-110{scale:1.1 1;}" "1")
                             #:name "a ratio in a value answers for nothing"))))

;;; The views hand most of their class lists to the framework's components as
;;; keyword arguments -- `#:size '(text-3xl)' -- rather than to `mk-class', and
;;; a scanner that only follows a class call never reads them.  What it cost was
;;; the whole type scale: a page kept its layout and lost its sizes, which is a
;;; page that renders but reads wrong.  So the classes are read from the quoting
;;; itself, in every position a view writes one.

(define quoting-suite
  (suite "the class lists a view writes"
         (test "a class list handed to a component is read"
               (assert-equal #:name "the argument of a keyword is a class list"
                             #:expect '("md\\:text-5xl" "text-3xl")
                             #:got (read-classes "#:size '(text-3xl md:text-5xl)")))
         (test "a quote may stand away from its list"
               ;; `guix style' wraps a long `(append '` onto the next line, so
               ;; the list following the quote starts with whitespace.
               (assert-equal #:name "the list is read across the line break"
                             #:expect '("font-black" "tracking-tight")
                             #:got (read-classes "(append '\n (font-black\n tracking-tight)")))
         (test "a lone quoted name is a class of its own"
               (assert-equal #:name "an icon's name is read like a class"
                             #:expect '("align-bottom")
                             #:got (read-classes "#:icon 'align-bottom")))
         (test "a class list handed to a component survives the prune"
               ;; The whole point: what the reader reports is what the pruner
               ;; keeps, and a class nobody named is still dropped.
               (let ((kept (tree-shake-css
                            ".text-3xl{font-size:2.00rem;}.p-24{padding:5.76rem;}"
                            (quoted-classes "#:size '(text-3xl)"))))
                 (assert-true (if (string-contains kept ".text-3xl{") #t #f)
                              #:name "the class the component was handed is kept")
                 (assert-false (string-contains kept ".p-24{")
                               #:name "and a class no source names is not")))
         (test "a class a script adds is read"
               ;; The drop highlight is added by `pub/js/tickets.js' while a
               ;; card is dragged: no view writes it, and the scan has to look.
               (assert-true (if (member "border-t-4" (scanned-classes))
                                #t #f)
                            #:name "a border a script paints is in the scan")
               (assert-true (if (member "border-jeans-blue-500" (scanned-classes))
                                #t #f)
                            #:name "and the colour beside it"))))

(define (spec)
  (veritas-run stylesheet-suite quoting-suite sheet-answer-suite))
