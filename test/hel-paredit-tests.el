;;; hel-paredit-tests.el --- Tests for hel-paredit -*- lexical-binding: t -*-
;;
;; SPDX-License-Identifier: GPL-3.0-or-later
;;
;;; Commentary:
;;
;; Run from this extension's root with the Hel checkout's test directory
;; on `load-path'.  For example, with Hel checked out at /path/to/hel:
;;
;;   emacs -Q --batch -L . -L /path/to/hel/test \
;;     -l hel-test-setup -l test/hel-paredit-tests.el \
;;     -f ert-run-tests-batch-and-exit < /dev/null
;;
;; Hel's setup finds the package dependencies through HEL_TEST_DEPS;
;; see the Hel checkout's test/README.org for its configuration.
;;
;;; Code:

(require 'hel-paredit)
(require 'hel-test-helpers)

(defmacro hel-paredit-tests--with-text (text &rest body)
  "Run BODY with marked TEXT in an Emacs Lisp buffer.
Enable `hel-paredit-mode' for the buffer."
  (declare (indent 1) (debug t))
  `(hel-test-with #'emacs-lisp-mode ,text
     (hel-paredit-mode 1)
     ,@body))

;;; Cut and delete

(defun hel-paredit-tests--unbalanced-keeps-selection (command)
  "Check that COMMAND refuses an unbalanced selection and keeps it."
  (hel-paredit-tests--with-text "(^foo (ba|r) baz)"
    (let ((text (buffer-string))
          (selection (hel-selection)))
      (should-error (funcall command))
      (should (equal (buffer-string) text))
      (should (equal (hel-selection) selection)))))

(ert-deftest hel-paredit-cut-unbalanced-keeps-selection ()
  (hel-paredit-tests--unbalanced-keeps-selection #'hel-paredit-cut))

(ert-deftest hel-paredit-delete-unbalanced-keeps-selection ()
  (hel-paredit-tests--unbalanced-keeps-selection #'hel-paredit-delete))

(ert-deftest hel-paredit-cut-bare-cursor ()
  (hel-paredit-tests--with-text "a|bc"
    (let ((kill-ring '("kept")))
      (hel-paredit-cut)
      (should (equal (hel-test-render) "a|c"))
      (should (equal kill-ring '("kept"))))))

(ert-deftest hel-paredit-delete-bare-cursor ()
  (hel-paredit-tests--with-text "a|bc"
    (let ((kill-ring '("kept")))
      (hel-paredit-delete)
      (should (equal (hel-test-render) "|ac"))
      (should (equal kill-ring '("kept"))))))

(ert-deftest hel-paredit-delete-bare-cursor-at-buffer-start ()
  (hel-paredit-tests--with-text "|abc"
    (hel-paredit-delete)
    (should (equal (hel-test-render) "|bc"))))

(ert-deftest hel-paredit-cut-balanced-selection ()
  (dolist (dir '(-1 1))
    (hel-paredit-tests--with-text "x |(a) y"
      (hel-select (cons 3 6) dir)
      (let ((kill-ring '("kept")))
        (hel-paredit-cut)
        (should (equal (hel-test-render) "x | y"))
        (should (equal (car kill-ring) "(a)"))))))

(ert-deftest hel-paredit-delete-balanced-selection ()
  (dolist (dir '(-1 1))
    (hel-paredit-tests--with-text "x |(a) y"
      (hel-select (cons 3 6) dir)
      (let ((kill-ring '("kept")))
        (hel-paredit-delete)
        (should (equal (hel-test-render) "x | y"))
        (should (equal kill-ring '("kept")))))))

(ert-deftest hel-paredit-delete-empty-line-selection ()
  (hel-paredit-tests--with-text "a\n|\nb"
    (hel-select (cons 3 4) 1 t)
    (hel-paredit-delete)
    (should (equal (hel-test-render) "a\n|b"))))

(ert-deftest hel-paredit-cut-and-delete-at-buffer-end ()
  (dolist (command '(hel-paredit-cut hel-paredit-delete))
    (hel-paredit-tests--with-text "abc|"
      (let ((kill-ring '("kept")))
        (funcall command)
        (should (equal (hel-test-render) "abc|"))
        (should (equal kill-ring '("kept")))))))

(ert-deftest hel-paredit-cut-and-delete-refuse-bare-delimiter ()
  (dolist (command '(hel-paredit-cut hel-paredit-delete))
    (hel-paredit-tests--with-text "|(abc)"
      (let ((selection (hel-selection))
            (kill-ring '("kept"))
            (current-prefix-arg '(4)))
        (should-error (funcall command))
        (should (equal (buffer-string) "(abc)"))
        (should (equal (hel-selection) selection))
        (should (equal kill-ring '("kept")))))))

;;; Paredit integration

(ert-deftest hel-paredit-native-motion-equivalent-cursors ()
  (pcase-dolist (`(,keys ,expected)
                 '(("C-M-f" "((f ab|) c)")
                   ("C-M-b" "((|f ab) c)")
                   ("C-M-u" "(|(f ab) c)")
                   ("C-M-n" "((f ab)| c)")))
    (dolist (input '("((f |ab) c)" "((f ^a|b) c)" "((f |a^b) c)"))
      (hel-paredit-tests--with-text input
        (should (equal (hel-selection) '((5 . 6) nil)))
        (hel-test-press! keys)
        (should (equal (hel-test-render) expected))))))

(ert-deftest hel-paredit-native-down-motion-equivalent-cursors ()
  (pcase-dolist (`(,keys ,inputs ,expected)
                 '(("C-M-d" ("(a |(b))" "(a ^(|b))" "(a |(^b))")
                    "(a (|b))")
                   ("C-M-p" ("(a (b)| c)" "(a (b)^ |c)" "(a (b)| ^c)")
                    "(a (b|) c)")))
    (dolist (input inputs)
      (hel-paredit-tests--with-text input
        (hel-test-press! keys)
        (should (equal (hel-test-render) expected))))))

(ert-deftest hel-paredit-convolute-equivalent-cursors ()
  (dolist (input '("((f |ab) c)" "((f ^a|b) c)" "((f |a^b) c)"))
    (hel-paredit-tests--with-text input
      (should (equal (hel-selection) '((5 . 6) nil)))
      (hel-test-press! "M-?")
      (should (equal (hel-test-render) "(f |( ab c))")))))

(ert-deftest hel-paredit-convolute-at-selection-head ()
  (dolist (input '("((^f a|b) c)" "((f |ab^) c)"))
    (hel-paredit-tests--with-text input
      (hel-test-press! "M-?")
      (should (equal (hel-test-render) "(f |( ab c))")))))

(ert-deftest hel-paredit-native-positioning-outside-normal-state ()
  (dolist (state '(insert emacs))
    (hel-paredit-tests--with-text "((f ^a|b) c)"
      (let ((hel-state state))
        (call-interactively #'paredit-forward)
        (should (equal (hel-test-render) "((f ^ab|) c)"))))
    (hel-paredit-tests--with-text "((f ^a|b) c)"
      (let ((hel-state state))
        (call-interactively #'hel-paredit-convolute-sexp)
        (should (equal (hel-test-render) "(f a |( b c))"))))))

(ert-deftest hel-paredit-convolute-error-restores-selection ()
  (dolist (input '("^a|b" "|ab^"))
    (hel-paredit-tests--with-text input
      (let ((selection (hel-selection)))
        (should-error (call-interactively #'hel-paredit-convolute-sexp))
        (should (equal (hel-selection) selection))
        (should (equal (buffer-string) "ab"))))))

;;; Closing delimiters

(ert-deftest hel-paredit-closing-edit-at-selection-head ()
  (pcase-dolist (`(,inputs ,command ,expected)
                 '((("((a|) b)" "((^a)| b)" "((a|) b^)")
                    hel-paredit-> "((a b|))")
                   (("((a b|) c)" "((^a b)| c)" "((a b|) c^)")
                    hel-paredit-< "((a|) b c)")))
    (dolist (input inputs)
      (hel-paredit-tests--with-text input
        (funcall command 1)
        (should (equal (hel-test-render) expected))))))

(ert-deftest hel-paredit-closing-edit-targets-cursor-bracket ()
  (hel-paredit-tests--with-text "((a b)|) c"
    (hel-paredit-> 1)
    (should (equal (hel-test-render) "((a b) c|)"))))

(ert-deftest hel-paredit-closing-edit-refuses-cursor-after-bracket ()
  (dolist (input '("((a)| b)" "(a)|"))
    (hel-paredit-tests--with-text input
      (should-error (hel-paredit-> 1) :type 'user-error)
      (should (equal (hel-test-render) input)))))

(ert-deftest hel-paredit-slurp-closing ()
  (hel-paredit-tests--with-text "((a|) b c)"
    (hel-paredit-> 1)
    (should (equal (hel-test-render) "((a b|) c)"))
    (hel-paredit-> 1)
    (should (equal (hel-test-render) "((a b c|))"))))

(ert-deftest hel-paredit-slurp-closing-at-list-end ()
  (hel-paredit-tests--with-text "((a|))"
    (should-error (hel-paredit-> 1) :type 'user-error)
    (should (equal (hel-test-render) "((a|))"))))

(ert-deftest hel-paredit-slurp-closing-count ()
  (hel-paredit-tests--with-text "((a|) b c d)"
    (hel-paredit-> 2)
    (should (equal (hel-test-render) "((a b c|) d)"))))

(ert-deftest hel-paredit-slurp-closing-count-too-large ()
  (hel-paredit-tests--with-text "((a|) b)"
    (hel-paredit-> 5)
    (should (equal (hel-test-render) "((a b|))"))))

(ert-deftest hel-paredit-barf-closing ()
  (hel-paredit-tests--with-text "((a b c|) d)"
    (hel-paredit-< 1)
    (should (equal (hel-test-render) "((a b|) c d)"))
    (hel-paredit-< 1)
    (should (equal (hel-test-render) "((a|) b c d)"))))

(ert-deftest hel-paredit-barf-closing-keeps-last-sexp ()
  (hel-paredit-tests--with-text "((a|) b)"
    (should-error (hel-paredit-< 1) :type 'user-error)
    (should (equal (hel-test-render) "((a|) b)"))))

(ert-deftest hel-paredit-barf-closing-count ()
  (hel-paredit-tests--with-text "((a b c d|))"
    (hel-paredit-< 2)
    (should (equal (hel-test-render) "((a b|) c d)"))))

(ert-deftest hel-paredit-barf-closing-count-too-large ()
  (hel-paredit-tests--with-text "((a b c|))"
    (hel-paredit-< 5)
    (should (equal (hel-test-render) "((a|) b c)"))))

(ert-deftest hel-paredit-slurp-skips-comment ()
  (hel-paredit-tests--with-text "((a|) ; note\n b)"
    (hel-paredit-> 1)
    (should (string-match-p "\\`((a[ \t]+; note\n[ \t]*b|))\\'"
                            (hel-test-render)))))

(ert-deftest hel-paredit-slurp-reindents ()
  (hel-paredit-tests--with-text "(foo (bar|)\n baz)"
    (hel-paredit-> 1)
    (should (string-match-p "\\`(foo (bar\n[ \t]+baz|))\\'"
                            (hel-test-render)))))

(ert-deftest hel-paredit-closing-edit-without-node ()
  (pcase-dolist (`(,input ,command ,expected)
                 '(("((a|) b)" hel-paredit-> "((a b|))")
                   ("(a b|)" hel-paredit-< "(a|) b")))
    (hel-paredit-tests--with-text input
      (cl-letf (((symbol-function 'hel-node-on) (lambda (&rest _) nil)))
        (funcall command 1))
      (should (equal (hel-test-render) expected)))))

;;; Opening delimiters and prefixes

(ert-deftest hel-paredit-slurp-opening ()
  (hel-paredit-tests--with-text "(a b |(c))"
    (hel-paredit-< 1)
    (should (equal (hel-test-render) "(a |(b c))"))
    (hel-paredit-< 1)
    (should (equal (hel-test-render) "(|(a b c))"))))

(ert-deftest hel-paredit-slurp-opening-at-list-start ()
  (hel-paredit-tests--with-text "(|(a))"
    (should-error (hel-paredit-< 1) :type 'user-error)
    (should (equal (hel-test-render) "(|(a))"))))

(ert-deftest hel-paredit-barf-opening ()
  (hel-paredit-tests--with-text "(|(a b c))"
    (hel-paredit-> 1)
    (should (equal (hel-test-render) "(a |(b c))"))
    (hel-paredit-> 1)
    (should (equal (hel-test-render) "(a b |(c))"))))

(ert-deftest hel-paredit-barf-opening-keeps-last-sexp ()
  (hel-paredit-tests--with-text "(a |(b))"
    (should-error (hel-paredit-> 1) :type 'user-error)
    (should (equal (hel-test-render) "(a |(b))"))))

(ert-deftest hel-paredit-slurp-opening-keeps-quote-prefix ()
  (hel-paredit-tests--with-text "(a 'b |(c))"
    (hel-paredit-< 1)
    (should (equal (hel-test-render) "(a |('b c))"))))

(ert-deftest hel-paredit-barf-opening-keeps-quote-prefix ()
  (hel-paredit-tests--with-text "(|('a b))"
    (hel-paredit-> 1)
    (should (equal (hel-test-render) "('a |(b))"))))

(ert-deftest hel-paredit-opening-edits-move-list-prefix ()
  (pcase-dolist (`(,input ,command ,expected)
                 '(("(a '|(b))" hel-paredit-< "(|'(a b))")
                   ("(a |'(b))" hel-paredit-< "(|'(a b))")
                   ("(a |#'(b))" hel-paredit-< "(|#'(a b))")
                   ("(|'(a b))" hel-paredit-> "(a |'(b))")
                   ("(|#'(a b))" hel-paredit-> "(a |#'(b))")))
    (hel-paredit-tests--with-text input
      (funcall command 1)
      (should (equal (hel-test-render) expected)))))

(ert-deftest hel-paredit-opening-edit-after-core-node-selection ()
  (hel-paredit-tests--with-text "(a '(b| c))"
    (hel-select-up-backward 1)
    (hel-paredit-< 1)
    (should (equal (buffer-string) "('(a b c))"))))

(ert-deftest hel-paredit-opening-edit-at-selection-head ()
  (pcase-dolist (`(,inputs ,keys ,expected)
                 '((("(a |(b))" "(a ^(|b))" "(a |(b^))")
                    "<" "(|(a b))")
                   (("(a |(b c d))" "(a ^(|b c d))" "(a |(b c d^))")
                    "> ." "(a b c |(d))")
                   (("(a |'(b c d))" "(a ^'|(b c d))" "(a |'(b c d^))")
                    "> ." "(a b c |'(d))")))
    (dolist (input inputs)
      (hel-paredit-tests--with-text input
        (hel-test-press! keys)
        (should (equal (hel-test-render) expected))))))

(ert-deftest hel-paredit-opening-scan-stays-inside-node ()
  (dolist (text '("(|foo (bar))" "(|\"(foo)\" (bar))"))
    (hel-paredit-tests--with-text text
      (let ((before (buffer-string))
            (selection (hel-selection)))
        (should-error (hel-paredit-> 1) :type 'user-error)
        (should (equal (buffer-string) before))
        (should (equal (hel-selection) selection))))))

(ert-deftest hel-paredit-opening-edit-uses-range-not-point ()
  (pcase-dolist (`(,count ,expected)
                 '((-1 "(|'(a b c))")
                   (1 "(a b |'(c))")))
    (hel-paredit-tests--with-text "(a '(b| c))"
      (hel-paredit-opening-slurp-barf (cons 4 6) count)
      (should (equal (hel-test-render) expected)))))

(ert-deftest hel-paredit-opening-edit-validates-range-context ()
  (hel-paredit-tests--with-text "(a) \"'(b)\" |c"
    (let ((text (buffer-string))
          (selection (hel-selection)))
      (should-error (hel-paredit-opening-slurp-barf (cons 6 8) -1)
                    :type 'user-error)
      (should (equal (buffer-string) text))
      (should (equal (hel-selection) selection)))))

;;; Counts and S-expression motion

(ert-deftest hel-paredit-sexp-motion-stops-at-last-sexp ()
  (pcase-dolist (`(,input ,count ,remaining ,expected)
                 '(("|a b   " 5 3 "a b|   ")
                   ("   a b|" -5 -3 "   |a b")
                   ("|a (b" 5 4 "a| (b")
                   ("(|a)" -1 -1 "(|a)")
                   ("|a b" 0 0 "|a b")))
    (hel-paredit-tests--with-text input
      (should (= (hel-paredit--sexp-motion count) remaining))
      (should (equal (hel-test-render) expected)))))

(ert-deftest hel-paredit-slurp-barf-zero-count ()
  (dolist (command '(hel-paredit-< hel-paredit->))
    (hel-paredit-tests--with-text "(a |b c)"
      (funcall command 0)
      (should (equal (hel-test-render) "(a |b c)")))))

(ert-deftest hel-paredit-slurp-barf-negative-count ()
  "A negative count reverses delimiter movement and keeps its magnitude."
  (pcase-dolist (`(,input ,command ,expected)
                 '(("((a|) b c d)" hel-paredit-< "((a b c|) d)")
                   ("((a b c d|))" hel-paredit-> "((a b|) c d)")
                   ("(a b |(c))" hel-paredit-> "(|(a b c))")
                   ("(|(a b c))" hel-paredit-< "(a b |(c))")))
    (hel-paredit-tests--with-text input
      (funcall command -2)
      (should (equal (hel-test-render) expected)))))

;;; Rollback and invalid contexts

(ert-deftest hel-paredit-slurp-in-string-refused ()
  (hel-paredit-tests--with-text "\"(a|)\""
    (should-error (hel-paredit-closing-slurp-barf 1) :type 'user-error)))

(ert-deftest hel-paredit-slurp-barf-error-restores-selection ()
  (pcase-dolist (`(,input ,command)
                 '(("(a |b c)" hel-paredit->)
                   ("(|'(a))" hel-paredit-<)
                   ("((a|))" hel-paredit->)
                   ("(|())" hel-paredit->)
                   ("\"|(a)\"" hel-paredit-<)))
    (hel-paredit-tests--with-text input
      (let ((text (buffer-string))
            (selection (hel-selection)))
        (should-error (funcall command 1) :type 'user-error)
        (should (equal (buffer-string) text))
        (should (equal (hel-selection) selection))))))

(ert-deftest hel-paredit-slurp-barf-rolls-back-indentation-error ()
  (dolist (input '("((a|) b)" "((^a)| b)" "((a|) b^)"))
    (hel-paredit-tests--with-text input
      (let ((text (buffer-string))
            (selection (hel-selection)))
        (cl-letf (((symbol-function 'lisp-indent-line)
                   (lambda () (error "Indentation failed"))))
          (should-error (hel-paredit-> 1)))
        (should (equal (buffer-string) text))
        (should (equal (hel-selection) selection))))))

(ert-deftest hel-paredit-slurp-barf-refuses-read-only-buffer ()
  (dolist (command '(hel-paredit-< hel-paredit->))
    (hel-paredit-tests--with-text "(a |(b c))"
      (let ((buffer-read-only t))
        (should-error (call-interactively command) :type 'buffer-read-only)))))

;;; Keybindings and repeat

(ert-deftest hel-paredit-bound-commands-have-cursor-policy ()
  (hel-paredit-tests--with-text "|a"
    (hel-update-active-keymaps)
    (dolist (key '("d" "D" "M-r" "M-?" "<" ">" "g c"
                   "C-M-f" "C-M-b" "C-M-u" "C-M-d" "C-M-p" "C-M-n"
                   "C-<right>" "C-<left>" "C-M-<left>" "C-M-<right>"))
      (should (get (key-binding (kbd key)) 'multiple-cursors)))
    (should (eq (key-binding (kbd "C-M-<right>"))
                'paredit-backward-barf-sexp))))

(ert-deftest hel-paredit-normal-edits-have-repeat-policy ()
  (dolist (command '(hel-paredit-cut hel-paredit-delete
                     hel-paredit-< hel-paredit->
                     paredit-raise-sexp hel-paredit-convolute-sexp
                     paredit-comment-dwim
                     paredit-forward-slurp-sexp paredit-forward-barf-sexp
                     paredit-backward-slurp-sexp paredit-backward-barf-sexp))
    (should (eq (get command 'hel-repeat) 'edit))))

(ert-deftest hel-paredit-normal-edits-repeat-through-keys ()
  (pcase-dolist (`(,input ,keys ,expected)
                 '(("((a|) b c)" "> ." "((a b c|))")
                   ("((a b c|))" "< ." "((a|) b c)")
                   ("(a b |'(c))" "< ." "(|'(a b c))")
                   ("(outer (inner |a b) c)" "M-r ." "|a")
                   ("(a|bcd)" "d ." "(a|d)")
                   ("(a|bcd)" "D ." "|(cd)")))
    (hel-paredit-tests--with-text input
      (hel-test-press! keys)
      (should (equal (hel-test-render) expected)))))

(ert-deftest hel-paredit-convolution-and-comment-repeat-through-keys ()
  (pcase-dolist (`(,input ,command ,keys)
                 '(("(top (outer (inner |x y) z) w)"
                    hel-paredit-convolute-sexp "M-? .")
                   ("|(foo)" paredit-comment-dwim "g c .")))
    (let ((expected
           (hel-paredit-tests--with-text input
             (call-interactively command)
             (call-interactively command)
             (hel-test-render))))
      (hel-paredit-tests--with-text input
        (hel-test-press! keys)
        (should (equal (hel-test-render) expected))))))

;;; Multiple cursors

(ert-deftest hel-paredit-convolute-repeat-with-equivalent-cursors ()
  (let ((expected
         (hel-paredit-tests--with-text "(top (outer (inner |xy z) w) v)"
           (hel-test-press! "M-? .")
           (buffer-string))))
    (hel-paredit-tests--with-text
        "(top (outer (inner ^x|y z) w) v)\n(top (outer (inner xy z) w) v)"
      (save-excursion
        (forward-line 1)
        (search-forward "xy")
        (hel-create-secondary-selection (hel-char-range (- (point) 2)) nil nil))
      (hel-test-press! "M-? .")
      (should (equal (buffer-string) (concat expected "\n" expected)))
      (should (equal (hel-test-selections) '("(" "("))))))

(ert-deftest hel-paredit-closing-edit-for-every-cursor ()
  (hel-paredit-tests--with-text "((a|) b c)\n((x) y z)"
    (save-excursion
      (search-forward "x")
      (hel-create-secondary-selection (hel-char-range (point)) nil nil))
    (hel-test-press! "> .")
    (should (equal (buffer-string) "((a b c))\n((x y z))"))
    (should (equal (hel-test-selections) '(")" ")")))))

(ert-deftest hel-paredit-slurp-multiple-cursors-drop-failed-cursor ()
  (hel-paredit-tests--with-text "(a |'(b))\n(x (y))\n(z)\n"
    (save-excursion
      (search-forward "(y)")
      (hel-create-secondary-selection (cons (- (point) 3) (- (point) 2)) -1 nil)
      (search-forward "z")
      (hel-create-secondary-selection (cons (1- (point)) (point)) -1 nil))
    (hel-test-press! "<")
    (should (equal (buffer-string) "('(a b))\n((x y))\n(z)\n"))
    (should (= (hel-number-of-cursors) 2))))

(ert-deftest hel-paredit-delete-multiple-cursors-drop-failed-cursor ()
  (dolist (key '("d" "D"))
    (hel-paredit-tests--with-text "|ab\ncd\n(ef)\n"
      (hel-create-secondary-selection (cons 4 5) -1 nil)
      (hel-create-secondary-selection (cons 7 8) -1 nil)
      (hel-test-press! key)
      (should (equal (buffer-string) "b\nd\n(ef)\n"))
      (should (= (hel-number-of-cursors) 2)))))

(ert-deftest hel-paredit-native-commands-run-for-every-cursor ()
  (pcase-dolist (`(,input ,keys ,expected ,needle)
                 '(("(outer |inner)\n(outer inner)" "M-r"
                    "inner\ninner" "inner")
                   ("(a |b)\n(a b)" "C-M-<right>"
                    "a (b)\na (b)" "b")
                   ("|alpha beta\nalpha beta" "C-M-f"
                    "alpha beta\nalpha beta" "alpha")))
    (hel-paredit-tests--with-text input
      (save-excursion
        (forward-line 1)
        (search-forward needle)
        (let ((pos (- (point) (length needle))))
          (hel-create-secondary-selection (cons pos (1+ pos)) -1 nil)))
      (hel-test-press! keys)
      (should (equal (buffer-string) expected))
      (should (= (hel-number-of-cursors) 2)))))

(ert-deftest hel-paredit-insert-pair-runs-for-every-cursor ()
  (hel-paredit-tests--with-text "|a\nb"
    (hel-create-secondary-selection (cons 3 4) -1 nil)
    (hel-test-press! "i ( <escape>")
    (should (equal (buffer-string) "() a\n() b"))
    (should (= (hel-number-of-cursors) 2))))

(provide 'hel-paredit-tests)
;;; hel-paredit-tests.el ends here
