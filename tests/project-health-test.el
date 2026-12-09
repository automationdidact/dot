;;; project-health-test.el --- ERT tests for my/org-project-health  -*- lexical-binding: t -*-
;; Run (from the dot repo):
;;   emacs --batch -l tests/project-health-test.el -f ert-run-tests-batch-and-exit
;; Loads the tangled ~/.emacs.d/init.el with package refresh/install stubbed,
;; so nothing is installed or synced. Tests use temp buffers only.

(require 'package)
(defun package-refresh-contents (&rest _) nil)
(defun package-install (&rest _) nil)
(load (expand-file-name "~/.emacs.d/init.el") nil t)
(require 'ert)
(require 'org)

(defun ph-test--health (text)
  "Health plist of the first heading in org TEXT."
  (with-temp-buffer
    (org-mode)
    (setq-local org-todo-keywords '((sequence "TODO" "NEXT" "WAITING" "|" "DONE")))
    (insert text)
    (org-set-regexps-and-options)
    (goto-char (point-min))
    (my/org-project-health)))

(defun ph-test--state (text) (plist-get (ph-test--health text) :state))

(ert-deftest ph-ready ()
  (should (eq 'ready (ph-test--state "* Finalize X\n** Tasks\n*** NEXT Do it\n"))))

(ert-deftest ph-ready-beats-waiting ()
  (should (eq 'ready (ph-test--state "* P\n*** NEXT a\n*** WAITING b\n"))))

(ert-deftest ph-waiting ()
  (should (eq 'waiting (ph-test--state "* P\n*** WAITING b\n*** TODO c\n"))))

(ert-deftest ph-stalled-todo-only ()
  (should (eq 'stalled (ph-test--state "* P\n*** TODO c\n"))))

(ert-deftest ph-stalled-empty ()
  (should (eq 'stalled (ph-test--state "* P\n** Info\n"))))

(ert-deftest ph-paused-property ()
  (should (eq 'paused (ph-test--state "* P\n:PROPERTIES:\n:PROJECT_PAUSED: t\n:END:\n*** NEXT a\n"))))

(ert-deftest ph-paused-tag ()
  (should (eq 'paused (ph-test--state "* P :paused:\n*** NEXT a\n"))))

(ert-deftest ph-agenda-item-is-not-a-next-action ()
  (should (eq 'stalled (ph-test--state "* P\n*** NEXT Raise it :@agendas:Vinay:\n"))))

(ert-deftest ph-future-scheduled-next-is-not-executable ()
  (let ((d (format-time-string "%Y-%m-%d %a" (time-add (current-time) (* 5 86400)))))
    (should (eq 'stalled (ph-test--state (format "* P\n*** NEXT a\nSCHEDULED: <%s>\n" d))))))

(ert-deftest ph-done-does-not-count ()
  (should (eq 'stalled (ph-test--state "* P\n*** DONE a\n"))))

(ert-deftest ph-counts ()
  (let ((h (ph-test--health "* P\n*** NEXT a\n*** NEXT b\n*** WAITING c\n*** TODO d\n")))
    (should (equal (list 2 1 1) (list (plist-get h :next) (plist-get h :wait) (plist-get h :todo))))))

(ert-deftest ph-prefix-flags-no-next ()
  (with-temp-buffer
    (org-mode)
    (insert "* P\n*** TODO c\n")
    (goto-char (point-min))
    (should (string-match-p "NO NEXT" (my/org-project-health-prefix)))))

(ert-deftest ph-reads-only ()
  "Classification must not modify the buffer."
  (with-temp-buffer
    (org-mode)
    (insert "* P\n*** NEXT a\n")
    (set-buffer-modified-p nil)
    (goto-char (point-min))
    (my/org-project-health)
    (should-not (buffer-modified-p))))
;;; project-health-test.el ends here
