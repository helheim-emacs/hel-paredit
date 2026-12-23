;;; hel-paredit.el --- Hel integration with Paredit -*- lexical-binding: t -*-
;;
;; Copyright (C) 2025-2026 Yuriy Artemyev
;;
;; Author: Yuriy Artemyev <anuvyklack@gmail.com>
;; Maintainer: Yuriy Artemyev <anuvyklack@gmail.com>
;; Version: 2.0.0
;; Homepage: https://github.com/anuvyklack/hel-paredit
;; Package-Requires: ((emacs "29.1") (hel "2.0.0") (paredit "26") (dash "2.19.1"))
;; SPDX-License-Identifier: GPL-3.0-or-later
;;
;; This file is not part of GNU Emacs.
;;
;;; Commentary:
;;
;; Hel integration with Paredit: balanced deletion and structural editing
;; commands bound in Hel's Normal state.
;;
;;; Code:

(eval-when-compile (require 'hel-macros))
(require 'dash)
(require 'hel-lib)
(require 'hel-core)
(require 'hel-commands)
(require 'hel-structural-selection)
(require 'paredit)

;;; Minor mode

;;;###autoload (autoload 'hel-paredit-mode "hel-paredit" nil t)
(define-minor-mode hel-paredit-mode
  "Hel integration with Paredit."
  :keymap (make-sparse-keymap))

;;;; Keybindings

(hel-keymap-set hel-paredit-mode-map :state 'normal
  "d"      'hel-paredit-cut
  "D"      'hel-paredit-delete

  "M-r"    'paredit-raise-sexp
  "M-?"    'hel-paredit-convolute-sexp
  "<"      'hel-paredit-<
  ">"      'hel-paredit->
  "g c"    'paredit-comment-dwim)

(hel-keymap-set hel-paredit-mode-map
  "<remap> <forward-sexp>"     'paredit-forward       ; `C-M-f' or `C-M-<right>'
  "<remap> <backward-sexp>"    'paredit-backward      ; `C-M-b' or `C-M-<left>'
  "<remap> <backward-up-list>" 'paredit-backward-up   ; `C-M-u' or `C-M-<up>'
  "<remap> <down-list>"        'paredit-forward-down  ; `C-M-d' or `C-M-<down>'
  "<remap> <backward-list>"    'paredit-backward-down ; `C-M-p'
  "<remap> <forward-list>"     'paredit-forward-up)   ; `C-M-n'

(hel-keymap-set hel-paredit-mode-map :state 'insert
  ";"      'paredit-semicolon
  "\""     'paredit-doublequote
  "M-\""   'paredit-meta-doublequote
  "\\"     'paredit-backslash
  "M-;"    'paredit-comment-dwim
  "("      'paredit-open-round
  ")"      'paredit-close-round
  "["      'paredit-open-square
  "]"      'paredit-close-square)

;;; Commands

;; d
(hel-define-command hel-paredit-cut ()
  "Kill the selection if removing it leaves balanced Lisp syntax.
Like `hel-cut', keep a bare cursor's character out of the `kill-ring'.
Leave the text and selection unchanged if the balance check fails."
  :multiple-cursors t
  :merge-selections t
  :repeat edit
  (interactive "*")
  (-let [(begin . end) (hel-selection-bounds)]
    (paredit-check-region-for-delete begin end))
  (hel-cut))

;; D
(hel-define-command hel-paredit-delete ()
  "Delete the selection if removing it leaves balanced Lisp syntax.
Like `hel-delete', leave the `kill-ring' unchanged and move backward
only when deleting a bare cursor's character.
Leave the text and selection unchanged if the balance check fails."
  :multiple-cursors t
  :merge-selections t
  :repeat edit
  (interactive "*")
  (-let [(begin . end) (hel-selection-bounds)]
    (paredit-check-region-for-delete begin end))
  (hel-delete))

;; M-r
(hel-define-advice paredit-raise-sexp (:around (orig-fun &rest args))
  "Don't deactivate region."
  (hel-save-selection
    (apply orig-fun args)))

(put 'paredit-raise-sexp 'mulitple-cursors t)
(put 'paredit-raise-sexp 'hel-repeat 'edit)

;; M-?
(defalias 'hel-paredit-convolute-sexp #'paredit-convolute-sexp
  "Convolute S-expression.

Save the S-expressions preceding the cursor and delete them. Splice the
S-expressions following the cursor. Wrap the enclosing list in a new list
prefixed by the saved text. With a prefix argument COUNT, move up COUNT lists
before wrapping.

  (let ((x 5)             (frob
        (y 3))       ->    |(let ((x 5)
    (frob |(zwonk))               (y 3))
    (wibblethwop))            (zwonk)
                              (wibblethwop)))

\(fn &optional COUNT)")

(hel-define-advice hel-paredit-convolute-sexp (:around (orig-fun &rest args))
  "Convolute at the cursor character in Normal state."
  (if (eq hel-state 'normal)
      (hel-restore-selection-on-error
        (hel-set-cursor (hel-selection-head))
        (prog1 (apply orig-fun args)
          (hel-set-cursor (point))))
    (apply orig-fun args)))

(put 'hel-paredit-convolute-sexp 'mulitple-cursors t)
(put 'hel-paredit-convolute-sexp 'hel-repeat 'edit)

;; gc
(hel-advice-add 'paredit-comment-dwim :around #'hel-keep-selection-a)
(put 'paredit-comment-dwim 'mulitple-cursors t)
(put 'paredit-comment-dwim 'hel-repeat 'edit)

;; Insert state commands
(put 'paredit-newline          'mulitple-cursors t)
(put 'paredit-semicolon        'mulitple-cursors t)
(put 'paredit-doublequote      'mulitple-cursors t)
(put 'paredit-meta-doublequote 'mulitple-cursors t)
(put 'paredit-backslash        'mulitple-cursors t)
(put 'paredit-open-round       'mulitple-cursors t)
(put 'paredit-close-round      'mulitple-cursors t)
(put 'paredit-open-square      'mulitple-cursors t)
(put 'paredit-close-square     'mulitple-cursors t)

;;; Slurping and barfing

;; <
(hel-define-command hel-paredit-< (count)
  "Move the list delimiter under the cursor COUNT sexps backward.
At the opening bracket or its prefix, move the bracket and prefix together.
At the closing bracket, move that bracket. Keep at least one sexp in the
list when barfing. Signal a user error if no sexp can be moved across.
A negative COUNT moves forward."
  :multiple-cursors t
  :merge-selections t
  :repeat edit
  (interactive "*p")
  (let ((deactivate-mark nil))
    (hel-paredit--slurp-barf (- count)))
  (hel-extend-selection -1))

;; >
(hel-define-command hel-paredit-> (count)
  "Move the list delimiter under the cursor COUNT sexps forward.
The delimiter and prefix rules are those of `hel-paredit-<'.
A negative COUNT moves backward."
  :multiple-cursors t
  :merge-selections t
  :repeat edit
  (interactive "*p")
  (let ((deactivate-mark nil))
    (hel-paredit--slurp-barf count))
  (hel-extend-selection -1))

(defun hel-paredit--slurp-barf (count)
  "Move the opening or closing delimiter at point COUNT sexps forward.
A negative COUNT moves backward. Signal a user error when point is not
at a list boundary or no sexp can be moved across."
  (unless (zerop count)
    (hel-restore-selection-on-error
      (atomic-change-group
        (-let* ((pos (hel-selection-head))
                (producer (hel-tree-lisp-source))
                ;; Depth -1 stops just inside the opening bracket.
                (opening (-when-let* ((node (hel-node-on producer (hel-char-range pos)))
                                      ((begin . end) (hel-node-bounds producer node))
                                      (after-open (ignore-errors (scan-lists begin 1 -1))))
                           (when (<= after-open end)
                             (cons begin after-open)))))
          (cond ((and opening (hel-char-in-range-p pos opening))
                 (hel-paredit-opening-slurp-barf opening count)
                 (hel-set-cursor (point)))
                ((memq (char-after pos) '(?\) ?\] ?}))
                 (goto-char (1+ pos))
                 (hel-paredit-closing-slurp-barf count)
                 (hel-set-cursor (1- (point))))
                (t
                 (user-error "No list delimiter at point"))))))))

(defun hel-paredit--slurp-position (pos count)
  "Return a marker where COUNT sexps from POS end, or nil without a sexp there.
A negative COUNT goes backward. With fewer than COUNT sexps, the marker
stands after the last of them."
  (save-excursion
    (goto-char pos)
    (unless (= count (hel-paredit--sexp-motion count))
      (point-marker))))

(defun hel-paredit--barf-position (pos count)
  "Return a marker at the near edge of the sexp that follows COUNT sexps from POS.
POS lies inside a list next to its bracket, and a negative COUNT goes
backward. With too few sexps, the marker stands at the last of them. The
result is nil when the list holds fewer than two sexps, because a list
keeps at least one."
  (save-excursion
    (goto-char pos)
    (let* ((dir (hel-sign count))
           (steps (+ count dir))
           (rest (hel-paredit--sexp-motion steps)))
      (when (<= 2 (abs (- steps rest)))
        (hel-paredit--sexp-motion (- dir))
        (point-marker)))))

(defun hel-paredit--sexp-motion (count)
  "Move over COUNT sexps, backward when COUNT is negative.
Stop at the last available sexp and return the signed number of steps
left to make. Include prefix characters when moving backward."
  (hel-motion-loop (dir count)
    (when-let* ((pos (ignore-errors (scan-sexps (point) dir))))
      (goto-char pos)
      (when (< dir 0)
        (backward-prefix-chars)))))

(defun hel-paredit-opening-slurp-barf (range count)
  "Move the opening bracket and prefix in RANGE across COUNT sexps.
A positive COUNT barfs, keeping at least one sexp in the list; a negative
COUNT slurps. Signal a user error if RANGE is in a string, comment or
character literal, or no sexp can be moved across.
RANGE is a (BEGIN . END) pair covering the prefix and opening bracket."
  (-let [(begin . end) range]
    (save-excursion
      (goto-char begin)
      (when (or (paredit-in-comment-p)
                (paredit-in-string-p)
                (paredit-in-char-p))
        (user-error "Invalid context for slurping or barfing S-expression")))
    (let ((opening-text (buffer-substring begin end))
          (pos (if (< 0 count)
                   (hel-paredit--barf-position end count)
                 (hel-paredit--slurp-position begin count))))
      (unless pos
        (user-error "No S-expression to slurp or barf"))
      (delete-region begin end)
      (goto-char pos)
      (insert opening-text)
      (goto-char pos)
      (set-marker pos nil)
      (save-excursion
        (ignore-errors (backward-up-list))
        (lisp-indent-line)
        (indent-sexp)))))

(defun hel-paredit-closing-slurp-barf (count)
  "Move the closing bracket across COUNT sexps.
A positive COUNT slurps; a negative COUNT barfs, keeping at least one sexp
in the list. Signal a user error if no sexp can be moved across.
Point must be immediately after the closing bracket."
  (when (or (paredit-in-comment-p)
            (paredit-in-string-p)
            (save-excursion (backward-char) (paredit-in-char-p)))
    (user-error "Invalid context for slurping or barfing S-expression"))
  (let ((close (char-before))
        (pos (if (< count 0)
                 (hel-paredit--barf-position (1- (point)) count)
               (hel-paredit--slurp-position (point) count))))
    (unless pos
      (user-error "No S-expression to slurp or barf"))
    (delete-char -1)
    (goto-char pos)
    (insert close)
    (set-marker pos nil)
    (save-excursion
      (ignore-errors (backward-up-list))
      (lisp-indent-line)
      (indent-sexp))))

;;; .
(provide 'hel-paredit)
;;; hel-paredit.el ends here
