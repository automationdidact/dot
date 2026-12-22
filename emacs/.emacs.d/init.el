;;; init.el --- Aaron Miller's Emacs Configuration -*- lexical-binding: t -*-
;;
;; Conventions:
;;   my/   — interactive commands and public functions
;;   my--  — private/internal helpers
;;
;; Sections (C-s ";;;" to jump):
;;   1. Bootstrap      package.el + use-package
;;   2. Core           behaviour, files, history
;;   3. UI             theme, visual helpers
;;   4. Git            magit + autosync (one worker commits and syncs)
;;   5. Org / GTD      capture, agenda, clarify workflow
;;   6. Languages      Terraform, Ruby/Rails, Go, Python, Nushell
;;   7. LSP            lsp-mode
;;   8. IDE            finding, completion, git lens, docs (C-c e shows them all)
;;
;; Required language servers (install once, outside Emacs):
;;   Terraform  →  terraform-ls              (brew install hashicorp/tap/terraform-ls)
;;   Ruby       →  ruby-lsp                  (gem install ruby-lsp  — install in WSL)
;;   Go         →  gopls                     (go install golang.org/x/tools/gopls@latest)
;;   Python     →  pyright                   (pip install pyright)
;;   PowerShell →  PowerShell Editor Services (see below)
;;                   Linux/WSL: Install pwsh, then lsp-mode auto-installs PSES
;;                   Windows:   Install-Module -Name PowerShellEditorServices -Scope CurrentUser
;;   Nushell    →  built-in to nushell       (nu --lsp  — requires nushell 0.90+)
;;
;; Filesystem architecture (all repos under ~/repos/, WSL filesystem on the work laptop):
;;   Config repo  →  ~/repos/dot/emacs/.emacs.d/
;;   Org repos    →  ~/repos/gtd-personal/ (personal), ~/repos/gtd-professional/ (professional)
;;   Dev projects →  ~/repos/<project>/
;;
;; Do NOT place a .dir-locals.el in an org directory.


;;; ============================================================
;;; 1. BOOTSTRAP
;;; ============================================================

(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(load custom-file 'noerror)

(require 'package)
(setq package-archives
      '(("melpa"  . "https://melpa.org/packages/")
        ("gnu"    . "https://elpa.gnu.org/packages/")
        ("nongnu" . "https://elpa.nongnu.org/nongnu/")))
(package-initialize)

;; Refresh archive index if absent or older than 7 days.
;; Prevents "Not found" errors from a stale local index.
(when (or (not (file-exists-p
                (expand-file-name "archives/melpa/archive-contents"
                                  package-user-dir)))
          (> (- (float-time)
                (float-time
                 (nth 5 (file-attributes
                         (expand-file-name "archives/melpa/archive-contents"
                                           package-user-dir)))))
             (* 7 24 60 60)))
  (package-refresh-contents))

(unless (package-installed-p 'use-package)
  (package-refresh-contents)
  (package-install 'use-package))

(require 'use-package)
(setq use-package-always-ensure t)


;;; ============================================================
;;; 2. CORE
;;; ============================================================

;; Native compilation turns packages into machine code in the background
;; (once per Emacs build). Its warnings are about the packages' own code,
;; not mine, so keep them out of my way; real errors still show.
(setq native-comp-async-report-warnings-errors 'silent)

(setq inhibit-startup-screen  t
      inhibit-startup-message  t
      initial-scratch-message  nil)

;; Versioned backups in one tidy location
(setq backup-directory-alist
      `(("." . ,(expand-file-name "backups" user-emacs-directory)))
      backup-by-copying   t
      version-control     t
      kept-new-versions   10
      kept-old-versions   2
      delete-old-versions t)

(setq auto-save-file-name-transforms
      `((".*" ,(expand-file-name "auto-save-list/" user-emacs-directory) t)))

(savehist-mode 1)
(setq savehist-additional-variables '(kill-ring search-ring regexp-search-ring))

(recentf-mode 1)
(global-set-key (kbd "C-x C-r") #'recentf-open-files)

(setq-default indent-tabs-mode  nil
              fill-column        80)
(setq sentence-end-double-space nil)
(delete-selection-mode 1)
(global-auto-revert-mode 1)

;; Links open in my desktop browser. WSL2 has no browser of its own, so
;; where wslview is present it hands links to Windows (test the program,
;; not the machine).
(when (executable-find "wslview")
  (setq browse-url-browser-function #'browse-url-generic
        browse-url-generic-program  "wslview"))


;;; ============================================================
;;; 3. UI
;;; ============================================================

(when (fboundp 'tool-bar-mode)   (tool-bar-mode   -1))
(when (fboundp 'scroll-bar-mode) (scroll-bar-mode -1))
(setq ring-bell-function 'ignore)

(set-face-attribute 'default nil :height 130)

(use-package zenburn-theme
  :config (load-theme 'zenburn t))

(use-package which-key
  :custom (which-key-idle-delay 0.5)   ; pause half a second after a prefix
  :config
  (which-key-mode)
  ;; Names for my prefixes, so the popup reads as words
  (which-key-add-key-based-replacements
    "C-c a" "agenda views"
    "C-c c" "capture"
    "C-c g" "git and sync"
    "C-c n" "roam notes"
    "C-c w" "switch org view"
    "C-c h" "my reference sheet"
    "C-c d" "edit init.el"
    "C-c e" "code menu"
    "C-c i" "capture with link"))

(add-hook 'prog-mode-hook #'display-line-numbers-mode)

(which-function-mode 1)

;; Move lines up/down
(defun my/move-line-up ()
  (interactive) (transpose-lines 1) (forward-line -2))

(defun my/move-line-down ()
  (interactive) (forward-line 1) (transpose-lines 1) (forward-line -1))

(global-set-key (kbd "M-<up>")   #'my/move-line-up)
(global-set-key (kbd "M-<down>") #'my/move-line-down)

;; Files under ~/Downloads/<folder>/ open read-only: look, don't touch.
;; (General guard for generated data directories; adjust the path to taste.)
(defun ad/generated-read-only ()
  "Open files under generated-data directories read-only."
  (when (and buffer-file-name
             (string-match-p "/Downloads/transcripts/" buffer-file-name))
    (read-only-mode 1)))
(add-hook 'find-file-hook #'ad/generated-read-only)

;; ── Config root ───────────────────────────────────────────────

(defconst my/emacs-config-root
  (let ((preferred (expand-file-name "~/repos/dot/emacs/.emacs.d/")))
    (if (file-directory-p preferred)
        preferred
      (expand-file-name "~/Projects/git/dot/emacs/.emacs.d/")))
  "Location of the version-controlled Emacs configuration.")

;; Jump to this file from anywhere
(defun my/open-init ()
  "Open my init.el (the version in dot)."
  (interactive)
  (find-file (expand-file-name "init.el" my/emacs-config-root)))
(global-set-key (kbd "C-c d") #'my/open-init)

;; My reference sheet: every key and command I chose, plus the built-in
;; ones I use, and how to look anything up myself (USAGE.md in dot).
(defun my--open-usage (section)
  "Open USAGE.md read-only at top-level SECTION (a number)."
  (find-file (expand-file-name "../../USAGE.md" my/emacs-config-root))
  (view-mode 1)
  (goto-char (point-min))
  (when (re-search-forward (format "^## %d\\. " section) nil t)
    (beginning-of-line) (recenter 0)))

(defun my/reference ()
  "Open my reference sheet (USAGE.md) read-only, at the Emacs section."
  (interactive)
  (my--open-usage 2))
(global-set-key (kbd "C-c h") #'my/reference)

(defun my/reference-code ()
  "Open my reference sheet (USAGE.md) read-only, at the coding section."
  (interactive)
  (my--open-usage 7))


;;; ============================================================
;;; 4. GIT
;;; ============================================================

(use-package magit
  :bind (("C-x g"   . magit-status)
         ("C-x C-g" . magit-status)))

;; ── Autosync: GitHub is the single source of truth ───────────
;;
;; One worker owns committing and syncing: autosync.nu, in dot
;; (task-automation/nushell). It seals my notes, pulls what is safe and
;; pushes what is sealed, for every repo under ~/repos. It runs:
;;   - every 5 minutes from a systemd timer (autosync.nu install), and
;;   - 5 s after I save a file in an org space, or finish a capture.
;; Emacs only asks for a round; it never commits by itself (one owner).
;; Where there is no systemd timer (WSL2 without systemd), Emacs runs a
;; round every 5 minutes itself. Problems pop up on the desktop and in
;; the echo area; `autosync.nu status' in a shell shows each repo.
;; C-c g s runs a round now and waits; Emacs pulls at start, syncs at close.

(defconst my/autosync-script
  (expand-file-name "~/repos/dot/task-automation/nushell/autosync.nu")
  "The one worker that commits and syncs my repos.")

(defvar my/autosync-delay 5
  "Seconds after the last save before a round starts.")

(defvar my--autosync-timer nil)

(defun my--autosync-available-p ()
  (and (file-executable-p my/autosync-script) (executable-find "nu")))

(defun my--org-space-file-p (file)
  "Non-nil when FILE is inside one of this machine's org spaces."
  (and file
       (let ((f (expand-file-name file)))
         (seq-some (lambda (s) (string-prefix-p (cdr s) f))
                   (my/org-present-spaces)))))

(defun my--org-revert-changed-buffers ()
  "Show what a sync brought in: reload org buffers whose file changed on disk
and that have no unsaved edits."
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (and buffer-file-name (derived-mode-p 'org-mode)
                 (not (buffer-modified-p))
                 (file-exists-p buffer-file-name)
                 (not (verify-visited-file-modtime buf)))
        (revert-buffer t t t)))))

(defun my/autosync-run (&optional repo)
  "Start one autosync round in the background (REPO, or every repo).
Says nothing unless something needs me."
  (interactive)
  (when (my--autosync-available-p)
    (let ((buf (generate-new-buffer " *autosync*")))
      (make-process
       :name "autosync" :buffer buf :noquery t
       :command (append (list my/autosync-script "run" "--brief") (when repo (list repo)))
       :sentinel (lambda (proc _event)
                   (when (memq (process-status proc) '(exit signal))
                     (let* ((buf (process-buffer proc))
                            (out (with-current-buffer buf (string-trim (buffer-string)))))
                       (kill-buffer buf)
                       (my--org-revert-changed-buffers)
                       (when (fboundp 'my--autosync-read-problems) (my--autosync-read-problems))
                       (when (or (/= 0 (process-exit-status proc))
                                 (string-match-p "needs you\\|offline" out))
                         (message "%s" out)))))))))

(defun my--autosync-soon ()
  "Ask for a round a few seconds from now; saves meanwhile share it."
  (when (timerp my--autosync-timer) (cancel-timer my--autosync-timer))
  (setq my--autosync-timer (run-with-timer my/autosync-delay nil #'my/autosync-run)))

(defun my--autosync-after-save ()
  (when (my--org-space-file-p buffer-file-name) (my--autosync-soon)))
(add-hook 'after-save-hook #'my--autosync-after-save)

(defun my--autosync-after-capture ()
  "A capture is finished: save the space files it touched, then ask for a round."
  (save-some-buffers t (lambda () (my--org-space-file-p buffer-file-name)))
  (my--autosync-soon))
(add-hook 'org-capture-after-finalize-hook #'my--autosync-after-capture)

(defun my--autosync-timer-on-p ()
  "Non-nil when systemd's autosync.timer is running on this machine."
  (and (executable-find "systemctl")
       (= 0 (call-process "systemctl" nil nil nil "--user" "is-active" "--quiet" "autosync.timer"))))

;; No systemd timer here? Emacs keeps the 5-minute rounds itself.
(add-hook 'emacs-startup-hook
          (lambda ()
            (unless (my--autosync-timer-on-p)
              (run-with-timer 300 300 #'my/autosync-run))))

(global-set-key (kbd "C-c g a") #'my/autosync-run)


;;; ============================================================
;;; 5. ORG / GTD
;;;
;;; One org root per machine, chosen at start-up (see `my/org-root'):
;;;   personal machine  ~/repos/gtd-personal/       (personal org repo)
;;;   work laptop       ~/repos/gtd-professional/   (professional org repo; personal never lives here)
;;; $ORG_ROOT overrides the choice. The root in use is printed at start-up.
;;; Captures and refiling only ever touch the root.
;;;
;;; Professional on my personal machine: if ~/repos/gtd-professional/ also exists
;;;   there, C-c w switches the agenda between personal and personal + professional.
;;;   Only C-c c w and C-c c a write to professional from home.
;;;
;;; gtd-mode is my name for this layer: my GTD system built on top of org-mode.
;;;   The mode line says "gtd-mode: personal". Plain org-mode still works
;;;   everywhere else, around it.
;;;
;;; GTD the David Allen way first (his 1994 software screens,
;;; ~/repos/dot/projects/gtd-source/DA_software.pdf, indexed in its README.md):
;;;   contexts are his book's list; I prune at weekly reviews, and add my own
;;;   only after trying his. Views: C-c a g dashboard (flags first, empty
;;;   blocks hidden), C-c a P projects (browse beside, RET to open),
;;;   C-c a i in-basket, C-c a c next actions by context,
;;;   C-c a p one person's agendas + waiting-fors.
;;;
;;; Protection against lost notes (I lost buffers in WSL2 before):
;;;   - org buffers are written to disk 5 s after I stop typing
;;;   - meeting and note captures are written into the real file at once,
;;;     so I type in a saved file, not in a capture buffer
;;;   - run Emacs as a daemon (emacsclient), so a lost WSLg window
;;;     does not take the buffers with it
;;;
;;; Expected files:
;;;   inbox.org         Capture target -- everything lands here first
;;;   projects.org      The Projects list: one level-1 heading per active
;;;                     project, purpose and successful outcome beneath;
;;;                     notes and planning detail as plain text. The project's
;;;                     ONE next action lives in tasks.org, not here.
;;;                     (Rob Wheeler's "one note for projects"; the GTD
;;;                     Installation Guide, Step 10-11, p. 15-16.)
;;;   tasks.org         ALL next actions by context tag, plus WAITING.
;;;                     One NEXT per project.
;;;   agenda.org        Scheduled / calendar items
;;;   someday-maybe.org Incubated ideas
;;;   reference.org     Reference, A to Z: one top-level heading per topic (no TODO state)
;;;   *.org_archive     Finished items, kept as the record (C-c a d shows them)
;;;   zet/              Knowledge notes, one file per note: YYYYMMDDHHMM.org,
;;;                     #+TITLE: inside (C-c c z here, beorg Notes on the phone)
;;; ============================================================

;; ── Org spaces: the same system on every machine ───────────
;; A space is one org repo. My system (keys, views, captures, sync) is the
;; same everywhere; only which spaces exist differs:
;;   personal machine  personal + professional   (the house holds the wardrobe)
;;   work laptop       professional only         (the wardrobe never holds the house)
;; The first space present is the home space: C-c c i and friends land in
;; its inbox. $ORG_ROOT overrides the home space.

(defconst my/org-spaces
  '((personal . "~/repos/gtd-personal/")
    (professional . "~/repos/gtd-professional/"))
  "My org spaces, in order of preference for the home space.
David Allen's pair: side by side, nothing fits both (principle 65).")

(defconst my/org-space-keys
  '((personal . ?p)
    (professional . ?w))
  "The one key that picks each space when a capture asks which (C-c c a).
Professional keeps w, as C-c c w, since p already means personal and Project.")

;; The two views, the same idea on every machine:
;;   home  my home space only        (personal at home, professional at work)
;;   all   every space on this machine (personal + professional at home)
;; There is never a professional-only view at home: one brain, not two.
;; Professional comes home only alongside personal, where career meets life.
(defvar my/org-default-view 'home
  "The view Emacs starts in: `home' or `all'.")

(defun my/org-present-spaces ()
  "The spaces whose folders exist on this machine, as (NAME . DIR)."
  (seq-filter (lambda (s) (file-directory-p (cdr s)))
              (mapcar (lambda (s) (cons (car s) (file-name-as-directory (expand-file-name (cdr s)))))
                      my/org-spaces)))

(defconst my/org-root
  (file-name-as-directory
   (expand-file-name
    (or (getenv "ORG_ROOT")
        (cdr (car (my/org-present-spaces)))
        (cdr (car my/org-spaces)))))
  "My home space on this machine. No .dir-locals.el should exist here.")

(defun my/org-file (name)
  "Absolute path of NAME inside my home space."
  (expand-file-name name my/org-root))

(defun my/org-space-dir (space)
  "Folder of SPACE on this machine, or nil when it isn't here."
  (cdr (assq space (my/org-present-spaces))))

(defun my/gtd-space-dir (marker)
  "The space folder holding the item at MARKER (else my home space)."
  (let* ((buf (and marker (marker-buffer marker)))
         (fname (and buf (buffer-file-name buf)))
         (file (and fname (file-truename fname))))
    (if file
        (or (seq-find (lambda (dir) (string-prefix-p (file-truename dir) file))
                      (mapcar #'cdr (my/org-present-spaces)))
            my/org-root)
      my/org-root)))

(defun my/org-space-files ()
  "Every org file in every space on this machine (refile targets).
calendar.org is left out: calendar-sync rebuilds it from Outlook."
  (seq-remove (lambda (f) (string= (file-name-nondirectory f) "calendar.org"))
              (mapcan (lambda (s) (directory-files (cdr s) t "\\.org\\'"))
                      (my/org-present-spaces))))

;; ── Views (C-c w): home space, or every space ───────────────
(defvar my/org-view my/org-default-view
  "What the agenda shows: `home' (my home space) or `all' (every space here).")

(defun my/org-home-space ()
  "The name of my home space (the one `my/org-root' points at)."
  (or (car (seq-find (lambda (s) (string= (cdr s) my/org-root)) (my/org-present-spaces)))
      (car (car (my/org-present-spaces)))))

(defun my/org-agenda-directories ()
  "The folders the current view shows."
  (if (and (eq my/org-view 'all) (cdr (my/org-present-spaces)))
      (mapcar #'cdr (my/org-present-spaces))
    (list my/org-root)))

(defvar my/org-agenda-hidden-files '("inbox.org" "inbox-mobile.org")
  "Top-level org files the dashboard never reads: the in-baskets.
Their items are to be processed, not to act on; C-c a i lists them.
calendar.org stays (scheduled items must show). Subdirectories
(archive/, reference/, zet/) are never scanned at all.")

(defun my/org-agenda-real-files ()
  "The org files the dashboard reads: top level of each shown space,
in-baskets and subdirectories left out."
  (mapcan (lambda (dir)
            (seq-remove
             (lambda (f)
               (or (file-directory-p f)
                   (member (file-name-nondirectory f) my/org-agenda-hidden-files)))
             (directory-files dir t "\\.org\\'")))
          (my/org-agenda-directories)))

(defun my/org-views ()
  "The views this machine offers: `home', and `all' when there are two spaces."
  (if (cdr (my/org-present-spaces)) '(home all) '(home)))

(defun my/org-view-label (&optional view)
  "VIEW (default: the current one) in words: \"personal\", \"personal + professional\", \"professional\"."
  (if (and (eq (or view my/org-view) 'all) (cdr (my/org-present-spaces)))
      (mapconcat (lambda (s) (symbol-name (car s))) (my/org-present-spaces) " + ")
    (symbol-name (my/org-home-space))))

(defun my/org-shown-file (name)
  "NAME in every folder the current view shows (e.g. each projects.org)."
  (seq-filter #'file-exists-p
              (mapcar (lambda (dir) (expand-file-name name dir)) (my/org-agenda-directories))))

(defun my/org-refresh-agendas ()
  "Rebuild every open agenda so it matches the view at once."
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (derived-mode-p 'org-agenda-mode)
        (org-agenda-redo t)))))

(defun my/org-set-view (view)
  "Show VIEW (`home' or `all'): open agendas rebuild at once."
  (interactive
   (list (let ((choices (mapcar (lambda (v) (cons (my/org-view-label v) v)) (my/org-views))))
           (cdr (assoc (completing-read "gtd-mode view: " choices nil t) choices)))))
  (setq my/org-view view)
  (set-default 'org-agenda-files (my/org-agenda-directories))
  (my/org-refresh-agendas)
  (force-mode-line-update t)
  (message "gtd-mode: %s" (my/org-view-label)))

(defun my/org-cycle-view ()
  "Switch the agenda between my home space and every space on this machine."
  (interactive)
  (if (null (cdr (my/org-views)))
      (message "gtd-mode: %s (the only space on this machine)" (my/org-view-label))
    (my/org-set-view (if (eq my/org-view 'all) 'home 'all))))

;; ── The view in the mode line, bottom left: "gtd-mode: personal" ──
;; Click it for a menu: pick a view directly, or the other org commands.
(defun my/org-mode-line-menu ()
  "The menu behind the gtd-mode entry in the mode line."
  `("gtd-mode"
    ,@(mapcar (lambda (v)
                (vector (my/org-view-label v) (lambda () (interactive) (my/org-set-view v))
                        :style 'radio :selected (eq my/org-view v)))
              (my/org-views))
    "---"
    ["Where am I?   C-c g ?" my/org-where]
    ["Sync now      C-c g s" my/org-sync]
    ["Dashboard     C-c a g" (org-agenda nil "g")]
    ["Reference     C-c h"   my/reference]))

(defun my/org-mode-line-click (event)
  (interactive "e")
  (popup-menu (my/org-mode-line-menu) event))

(defconst my/org-mode-line-entry
  `(:eval (propertize (format " gtd-mode: %s " (my/org-view-label))
                      'face 'mode-line-emphasis
                      'mouse-face 'mode-line-highlight
                      'help-echo "gtd-mode view\nmouse-1: choose a view or command\nC-c w: switch view"
                      'local-map (let ((map (make-sparse-keymap)))
                                   (define-key map [mode-line mouse-1] #'my/org-mode-line-click)
                                   map))))

;; Right after the buffer name, so it is never pushed off the edge.
(let ((tail (memq 'mode-line-buffer-identification (default-value 'mode-line-format))))
  (if tail
      (unless (member my/org-mode-line-entry (default-value 'mode-line-format))
        (setcdr tail (cons my/org-mode-line-entry (cdr tail))))
    (add-to-list 'global-mode-string my/org-mode-line-entry t)))

;; ── autosync in the mode line: shown only when it needs me ────
;; autosync.nu rebuilds ~/.local/state/autosync/needs-you.txt after every
;; round (one line per repo with a problem) and deletes it when all is
;; well. Emacs looks every 30 s; while the file exists, " autosync: needs
;; you (org) " sits beside the org view. Hover for why; click for the log.
;; Like a warning light on a dashboard: dark when fine, lit until fixed.

(defconst my/autosync-problems-file
  (expand-file-name "autosync/needs-you.txt"
                    (or (getenv "XDG_STATE_HOME") "~/.local/state"))
  "What autosync says needs me right now (absent when nothing does).")

(defvar my--autosync-problems nil
  "Lines from `my/autosync-problems-file', one per repo, or nil.")

(defun my--autosync-read-problems ()
  (let ((now (when (file-exists-p my/autosync-problems-file)
               (with-temp-buffer
                 (insert-file-contents my/autosync-problems-file)
                 (split-string (buffer-string) "\n" t "[ \t]+")))))
    (unless (equal now my--autosync-problems)
      (setq my--autosync-problems now)
      (force-mode-line-update t))))

(run-with-timer 2 30 #'my--autosync-read-problems)

(defun my/autosync-show ()
  "Show what autosync needs from me, and its recent log."
  (interactive)
  (with-current-buffer (get-buffer-create "*autosync*")
    (let ((inhibit-read-only t)
          (process-environment (cons "NO_COLOR=1" process-environment)))
      (erase-buffer)
      (insert "Needs me:\n"
              (if my--autosync-problems
                  (mapconcat (lambda (l) (concat "  " l)) my--autosync-problems "\n")
                "  nothing")
              "\n\nRecent rounds (autosync.nu log):\n")
      (when (my--autosync-available-p)
        (call-process my/autosync-script nil t nil "log" "--last" "10"))
      (goto-char (point-min))
      (special-mode))
    (pop-to-buffer (current-buffer))))

(defconst my/autosync-mode-line-entry
  '(:eval (when my--autosync-problems
            (propertize (format " autosync: needs you (%s) "
                                (mapconcat (lambda (l) (car (split-string l ":"))) my--autosync-problems ", "))
                        'face 'error
                        'mouse-face 'mode-line-highlight
                        'help-echo (concat (string-join my--autosync-problems "\n")
                                           "\nmouse-1: show the autosync log")
                        'local-map (let ((map (make-sparse-keymap)))
                                     (define-key map [mode-line mouse-1] #'my/autosync-show)
                                     map)))))

;; Just after the org view, so the two are read together.
(let ((tail (member my/org-mode-line-entry (default-value 'mode-line-format))))
  (if tail
      (unless (member my/autosync-mode-line-entry (default-value 'mode-line-format))
        (setcdr tail (cons my/autosync-mode-line-entry (cdr tail))))
    (add-to-list 'global-mode-string my/autosync-mode-line-entry t)))

(global-set-key (kbd "C-c g l") #'my/autosync-show)

(global-set-key (kbd "C-c w") #'my/org-cycle-view)
(global-set-key (kbd "C-c g v") #'my/org-set-view)   ; choose a view by name

;; The files the agenda reads are worked out from the view every time an
;; agenda opens, never kept from start-up: a stale or buffer-local value
;; (custom.el, a .dir-locals.el, an old daemon) can't hide my lists.
(defun my/org-agenda-files-from-view (&rest _)
  (let ((dirs (my/org-agenda-directories)))
    ;; Explicit top-level files, never whole directories: org would scan a
    ;; directory recursively and drag in archive/, reference/ and zet/.
    ;; The in-baskets are excluded too: their items are "needs to be
    ;; processed", counted by the in-basket flag and listed by C-c a i,
    ;; never mixed into the lists.
    (set-default 'org-agenda-files (my/org-agenda-real-files))
    (when (local-variable-p 'org-agenda-files)    ; and any buffer's own copy
      (setq org-agenda-files (my/org-agenda-real-files)))))
(advice-add 'org-agenda :before #'my/org-agenda-files-from-view)

(defun my/org-where ()
  "Say which spaces are here, the view, and how many files the agenda reads."
  (interactive)
  (my/org-agenda-files-from-view)
  (let ((files (org-agenda-files t)))
    (message "Spaces: %s | home: %s | view: %s | agenda reads %d files%s"
             (mapconcat (lambda (s) (symbol-name (car s))) (my/org-present-spaces) " + ")
             (abbreviate-file-name my/org-root) (my/org-view-label) (length files)
             (if (local-variable-p 'org-agenda-files) " (this buffer had its own list: ignored now)" ""))))

(global-set-key (kbd "C-c g ?") #'my/org-where)

;; ── Sync (C-c g s): the same on every machine ─────────────────
;; Every space here, through autosync.nu: save, commit what changed, pull
;; (my commits replayed on top), push. Emacs pulls every space when it
;; starts and syncs when it closes, so each machine starts from GitHub and
;; ends on it; between those, the background rounds keep it there.

(defun my/org-sync-space (name dir &optional pull-only)
  "Sync one space through autosync.nu (the one owner) and wait; return its report."
  (if (not (my--autosync-available-p))
      (format "%s: autosync.nu not found at %s" name my/autosync-script)
    (save-some-buffers t (lambda () (and buffer-file-name (string-prefix-p dir buffer-file-name))))
    (with-temp-buffer
      (apply #'call-process my/autosync-script nil t nil "run" "--brief"
             (append (when pull-only '("--pull-only"))
                     (list (file-name-nondirectory (directory-file-name dir)))))
      (format "%s: %s" name (string-remove-prefix "autosync: " (string-trim (buffer-string)))))))

(defun my/org-sync (&optional pull-only)
  "Sync every org space on this machine with GitHub.
With PULL-ONLY (or a prefix argument), only bring changes in."
  (interactive "P")
  (let ((reports (mapcar (lambda (s) (my/org-sync-space (car s) (cdr s) pull-only))
                         (my/org-present-spaces))))
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (when (and buffer-file-name (derived-mode-p 'org-mode) (not (buffer-modified-p)))
          (revert-buffer t t t))))
    (message "Org sync — %s" (string-join reports "; "))))

(global-set-key (kbd "C-c g s") #'my/org-sync)
(add-hook 'emacs-startup-hook (lambda () (my/org-sync t)))
(add-hook 'kill-emacs-hook (lambda () (ignore-errors (my/org-sync))))

;; ── Which space a capture goes to ─────────────────────────────
(defun my/org-pick-space (prompt)
  "Ask which space (one key) when this machine has more than one."
  (let ((spaces (my/org-present-spaces)))
    (if (null (cdr spaces))
        (cdr (car spaces))
      (let* ((keys (mapcar (lambda (s) (cons (alist-get (car s) my/org-space-keys) s)) spaces))
             (key (read-char-choice
                   (format "%s %s: " prompt
                           (mapconcat (lambda (k) (format "[%c] %s" (car k) (car (cdr k)))) keys "  "))
                   (mapcar #'car keys))))
        (cdr (cdr (assq key keys)))))))

(defun my/org-space-file (space name)
  "NAME in SPACE; refuse clearly when SPACE isn't on this machine."
  (let ((dir (my/org-space-dir space)))
    (unless dir (user-error "No %s space on this machine" space))
    (expand-file-name name dir)))

(add-hook 'emacs-startup-hook
          (lambda () (message "Org spaces: %s (home: %s)"
                              (mapconcat (lambda (s) (symbol-name (car s))) (my/org-present-spaces) " + ")
                              my/org-root)))

;; Write org buffers to their real file 5 s after I stop typing.
;; A crash, a lost WSLg window or a closed lid then costs seconds, not hours.
;; Only org buffers: code is saved when I choose.
(setq auto-save-visited-interval  5
      auto-save-visited-predicate (lambda () (derived-mode-p 'org-mode)))
(auto-save-visited-mode 1)

;; org-crypt: a heading tagged :crypt: is encrypted on disk, so GitHub and the phone
;; see only ciphertext, yet stays readable in my buffer. Plain org-crypt re-encrypts
;; on every save, and saves happen every 5 s (above), so an open entry would snap
;; shut while I read it. These hooks encrypt before writing, then reopen what was
;; open; unchanged entries keep their ciphertext, so git sees no churn.
;; Open an entry with M-x org-decrypt-entry. Key: my GPG key for this address.
(with-eval-after-load 'org
(require 'org-crypt)
(add-to-list 'org-tags-exclude-from-inheritance org-crypt-tag-matcher)
(setq org-crypt-key "aaron@automationdidact.com"
      org-crypt-disable-auto-save t)

(defvar-local my--crypt-reopen nil
  "Markers at :crypt: headings I had open when the buffer was saved.")

(defun my--crypt-before-save ()
  "Encrypt every :crypt: entry before the file is written; remember which were open."
  (when (derived-mode-p 'org-mode)
    (setq my--crypt-reopen nil)
    (org-with-wide-buffer
     (org-map-entries
      (lambda ()
        (unless (org-at-encrypted-entry-p)
          (push (point-marker) my--crypt-reopen)))
      org-crypt-tag-matcher 'file))
    (when my--crypt-reopen
      (let ((here (point-marker)))
        (org-encrypt-entries)
        (goto-char here)))))

(defun my--crypt-after-save ()
  "Open again the :crypt: entries that were open, so a save never closes my work."
  (when my--crypt-reopen
    (let ((here (point-marker)))
      (dolist (m my--crypt-reopen)
        (save-excursion (goto-char m) (org-decrypt-entry)))
      (setq my--crypt-reopen nil)
      (goto-char here)
      (set-buffer-modified-p nil))))

(add-hook 'org-mode-hook
          (lambda ()
            (add-hook 'before-save-hook #'my--crypt-before-save nil t)
            (add-hook 'after-save-hook  #'my--crypt-after-save  nil t))))

;; verb (HTTP requests from org) is bound to C-c C-r below. It must be
;; installed first: without it, the org :config stops at that line and
;; every capture template and agenda view after it silently goes missing.
(use-package verb :defer t)

;; super-save: auto-save org buffers on focus loss.
;; Suspended during capture to prevent mid-capture saves.
(use-package super-save
  :config
  (super-save-mode +1)
  (add-hook 'org-capture-mode-hook      (lambda () (super-save-mode -1)))
  (add-hook 'org-capture-after-finalize-hook (lambda () (super-save-mode +1))))

(use-package org
  :ensure nil
  :custom
  (org-directory                      my/org-root)
  (org-agenda-files                   (my/org-agenda-real-files))
  ;; Hide every tag in the agenda except contexts (@…), so I can see them.
  (org-agenda-hide-tags-regexp        "^[^@]")
  ;; Contexts: David Allen's own list (Getting Things Done), as written.
  ;; I prune one only when weekly reviews show I never use it, and add a
  ;; "mental" context (energy, focus) only after trying his way first.
  ;; Waiting For is a list, not a context: the WAITING keyword.
  ;; People: a person's name as a tag (Capitalised, one word) beside
  ;; @agendas, so C-c a p shows everything to raise with them.
  (org-tag-alist
   '(("@calls"    . ?c)   ; Calls: phone or Teams
     ("@computer" . ?p)   ; At Computer
     ("@email"    . ?E)   ; Email: sending or triage (professional)
     ("@messages" . ?M)   ; Chat/DM: Teams, WhatsApp (professional)
     ("@errands"  . ?e)   ; Errands: out and about
     ("@office"   . ?o)   ; At Office: only possible on site
     ("@home"     . ?h)   ; At Home
     ("@agendas"  . ?a)   ; Agendas: to raise with a person or at a meeting
     ("@read"     . ?r)   ; Read/Review
     ("@anywhere" . ?y)   ; Anywhere: Allen's Next Actions Lists examples sheet
     ("meeting"   . ?m)
     ("event"     . ?v)
     ("deadline"  . ?l)))
  ;; A project (top-level heading in projects.org) is stuck when its one
  ;; next action (in tasks.org, :PROJECT_CODE: naming its :CODE:) is missing.
  ;; Allen's flag: "You have __ projects with no next action".
  ;; Finished (DONE) projects are never stuck.
  (org-stuck-projects '("LEVEL=1/-DONE" ("NEXT") nil ""))
  ;; Refile: actions go to tasks.org (the Next Actions lists); projects,
  ;; when clarify expands one, go to projects.org at level 1. Support
  ;; material keeps living under its project's own heading by hand.
  (org-refile-targets                 '((my/org-refile-projects-file :regexp . "^\\*\\* Tasks")
                                        (my/org-tasks-file :level . 1)))
  (org-refile-target-verify-function  #'my/org-refile-target-verify)
  (org-refile-use-outline-path        t)
  (org-outline-path-complete-in-steps nil)
  (org-log-done                       'time)
  ;; In the flat format projects carry no [%] cookies and no todo
  ;; statistics; checkbox lists under a project are plain text.
  (org-hierarchical-todo-statistics   t)
  (org-agenda-inhibit-startup         nil)
  (org-todo-keywords
   ;; David Allen's states only. No DOING (an action is done or not; a
   ;; half-done one gets a new next action) and no CANCELLED (a dropped
   ;; commitment is renegotiated: Someday/Maybe, reference or trash).
   '((sequence "TODO(t)" "NEXT(n)" "WAITING(w)" "|" "DONE(d)")))

  :mode (("\\.org\\'" . org-mode)
         ("\\.org_archive\\'" . org-mode))   ; the record of finished items
  :config
  (define-key org-mode-map (kbd "C-c C-r") verb-command-map)

  ;; ── Work log (work.org, professional space) ───────────────
  ;; My logbook, after a ship's: what I'm doing, and sometimes why,
  ;; so my future self can say "I did this today" and "because ...".
  ;; A datetree files each entry under Year > Month > Day. The time is
  ;; plain text, not an org timestamp, so the log never shows as an action.
  (defun my/work-log-line ()
    "Ask what I'm doing and, optionally, why; return the entry's text."
    (let ((doing (string-trim (read-string "Doing: "))))
      (when (string-empty-p doing) (user-error "Nothing logged"))
      (let ((because (string-trim (read-string "Because (RET to skip): "))))
        (concat (format-time-string "%H:%M ") doing
                (if (string-empty-p because) ""
                  (concat "\n/Because/ " because))))))

  (defun my/work-log-file ()
    "work.org in the professional space."
    (my/org-space-file 'professional "work.org"))

  ;; ── Capture templates ─────────────────────────────────────
  (setq org-capture-templates
        `(("i" "Inbox"
           entry (file ,(my/org-file "inbox.org"))
           "* TODO %?\n/Captured/ %U")

          ;; Meetings and notes are written for a while, so they go
          ;; straight into the real file (:immediate-finish) and Emacs
          ;; jumps there (:jump-to-captured). I type in a saved file.
          ;; Allen's Meetings screen: who, the proposed agenda, then each
          ;; topic's decisions and next actions (who / what / when).
          ;; At my weekly review, next actions here go to my inbox.
          ("m" "Meeting"
           entry (file+headline ,(my/org-file "agenda.org") "Future")
           "* %^{Meeting} :meeting:\n<%<%Y-%m-%d %a %H:%M>>\n*Participants:* \n*Project:* \n\n*Agenda*\n- Info to give :: \n- Info to get :: \n- Options to explore :: \n- Choices to make :: \n- Next meeting? :: \n\n*Notes*\n- \n\n*Decisions*\n- \n\n*Next actions (who / what / when)*\n- [ ] \n"
           :immediate-finish t :jump-to-captured t)

          ("n" "Reference"
           entry (file ,(my/org-file "reference.org"))
           "* %^{Note}\n/Captured/ %U\n\n%a\n"
           :immediate-finish t :jump-to-captured t)

          ;; Zet: one knowledge note per file, named by the minute it was
          ;; made (zet/YYYYMMDDHHMM.org); the title lives inside. The phone
          ;; writes to the same folder through beorg's Notes.
          ("z" "Zet note (one file per note)"
           plain (file my/zet-new-file)
           "#+TITLE: %^{Title}\n/Captured/ %U\n\n%?\n\n%a"
           :jump-to-captured t)

          ;; The professional inbox, from any machine that has the professional space.
          ("w" "Professional inbox"
           entry (file (lambda () (my/org-space-file 'professional "inbox.org")))
           "* TODO %?\n/Captured/ %U")

          ;; Allen's Agendas: something to raise with a person, a team or a
          ;; meeting (one Capitalised tag each). The name prompt completes
          ;; from names already used (TAB), so one person is one list.
          ;; Asks which space only when this machine has more than one.
          ("a" "Agenda item (person, team or meeting)"
           entry (file (lambda () (expand-file-name "tasks.org" (my/org-pick-space "Space:"))))
           "* NEXT %(my/org-agenda-item-heading)\n/Captured/ %U"
           :immediate-finish t)

          ("p" "Project (lands in inbox for clarify)"
           entry (file ,(my/org-file "inbox.org"))
           "* %?\n/Captured/ %U\n"
           :empty-lines 1)

          ;; Work log: one line of what I'm doing (and why, if I say),
          ;; with a link to wherever I was. Back to work in two prompts.
          ("l" "Log what I'm doing (work.org)"
           entry (file+olp+datetree my/work-log-file)
           "* %(my/work-log-line)\n%a"
           :immediate-finish t)

          ;; Decision record: who asked, what I proposed, what was decided
          ;; and why, so it can be read back months later. Written straight
          ;; into work.org, then Emacs jumps there to add more.
          ("d" "Decision record (work.org)"
           entry (file+olp+datetree my/work-log-file)
           "* %<%H:%M> %^{Decision} :decision:\n- Asked by :: %^{Asked by}\n- What I proposed :: %^{What I proposed}\n- What was decided :: %^{What was decided}\n- Reason given :: %^{Reason given}\n- Consequence I expect :: %^{Consequence I expect}\n%a\n"
           :immediate-finish t :jump-to-captured t)))

  ;; ── Habits ────────────────────────────────────────────────
  (require 'org-habit)
  (add-to-list 'org-modules 'org-habit)
  (setq org-habit-graph-column               50
        org-habit-show-habits-only-for-today  t
        org-habit-preceding-days             7
        org-habit-following-days             1)

  ;; ── Checklists that reset when a repeating task is done ────
  ;; A heading with :RESET_CHECK_BOXES: t (e.g. my weekly review) gets
  ;; all its boxes unticked each time I mark it DONE and it repeats.
  (defun my/reset-checkboxes-on-repeat ()
    (when (org-entry-get (point) "RESET_CHECK_BOXES")
      (org-reset-checkbox-state-subtree)))
  (add-hook 'org-todo-repeat-hook #'my/reset-checkboxes-on-repeat)

  ;; ── State logging & statistics ────────────────────────────
  (defun my/log-next-activation (&rest _)
    "Stamp ACTIVATED property when a heading first enters NEXT."
    (when (and (string= (org-get-todo-state) "NEXT")
               (not (org-entry-get nil "ACTIVATED")))
      (org-entry-put nil "ACTIVATED" (format-time-string "[%Y-%m-%d]"))))

  (add-hook 'org-after-todo-state-change-hook #'my/log-next-activation)
  (add-hook 'org-after-todo-state-change-hook #'org-update-parent-todo-statistics)
  (add-hook 'org-after-refile-insert-hook     #'org-update-parent-todo-statistics)

  ;; ── Refile helpers ────────────────────────────────────────
  (defun my/org-refile-target-verify ()
    "Keep only level-1 headings in tasks.org, and active projects."
    (let ((file (buffer-file-name)))
      (or (and (= (org-current-level) 1)
               (or (not file) (string-suffix-p "tasks.org" file)))
          (and (= (org-current-level) 1)
               file
               (string-suffix-p "projects.org" file)
               (not (org-entry-is-done-p))))))

  (defun my/org-refile-projects-file ()
    "The projects.org and tasks.org files in the space holding the item
being refiled, as two targets."
    (let* ((marker (or (and (bound-and-true-p org-refile-marker)
                            org-refile-marker)
                       (and (eq major-mode 'org-agenda-mode)
                            (org-get-at-bol 'org-marker))
                       (point-marker)))
           (dir (my/gtd-space-dir marker)))
      (append
       (let ((file (expand-file-name "projects.org" dir)))
         (if (file-exists-p file) (list file) (list (my/org-file "projects.org"))))
       (let ((file (expand-file-name "tasks.org" dir)))
         (if (file-exists-p file) (list file) (list (my/org-file "tasks.org")))))))

  (defun my/org-tasks-file ()
    "The tasks.org file in the space holding the item being refiled."
    (list (expand-file-name
           "tasks.org"
           (my/gtd-space-dir
            (or (and (bound-and-true-p org-refile-marker) org-refile-marker)
                (and (eq major-mode 'org-agenda-mode) (org-get-at-bol 'org-marker))
                (point-marker))))))

  (defun my/ensure-org-buffers ()
    "Visit all agenda files so refile targets are fully populated."
    (dolist (f (org-agenda-files))
      (unless (find-buffer-visiting f)
        (find-file-noselect f))))

  (defun my/prepare-refile (&rest _)
    "Pre-refile: load targets, save buffers, pause super-save."
    (my/ensure-org-buffers)
    (save-some-buffers t (lambda () (derived-mode-p 'org-mode)))
    (when (bound-and-true-p super-save-mode)
      (super-save-mode -1)
      (run-with-timer 2 nil (lambda () (super-save-mode +1))))
    (setq org-refile-cache nil))

  (advice-add 'org-refile :before #'my/prepare-refile)

  ;; ── GTD Agenda view  (C-c a g) ────────────────────────────
  ;; Lists and blocks have names, never emojis.
  (defvar my/org-recent-days 14
    "Finished projects closed within this many days still show on the dashboard.")

  ;; Allen's initial screen shows flags only when they fire, and shows a list
  ;; only when something is on it. An empty block is noise, so the dashboard
  ;; drops it: a block stays only when it holds an item.
  (defvar my/org-agenda-hide-empty nil
    "Non-nil (a view's setting) drops blocks with no items when the view is built.")

  (defun my/org-in-basket-files ()
    "Every in-basket the current view shows: inbox.org and inbox-mobile.org."
    (append (my/org-shown-file "inbox.org") (my/org-shown-file "inbox-mobile.org")))

  (defun my/org-in-basket-count ()
    "How many top-level items wait in my in-baskets."
    (apply #'+ (mapcar (lambda (f)
                         (with-current-buffer (find-file-noselect f)
                           (org-with-wide-buffer
                            (goto-char (point-min))
                            (count-matches "^\\* "))))
                       (my/org-in-basket-files))))

  (defun my/org-agenda-in-basket-flag (&optional _match)
    "Allen's first flag: You have __ items to process in your in-basket."
    (let ((n (my/org-in-basket-count)))
      (when (> n 0)
        (goto-char (point-max))
        (insert (propertize (format "\n» You have %d %s to process in your in-basket (C-c a i)\n"
                                    n (if (= n 1) "item" "items"))
                            'face 'org-agenda-structure
                            'my/org-agenda-keep t)))))

  (defun my/org-agenda-drop-empty-blocks ()
    "Delete every block of this agenda that holds no item."
    (when my/org-agenda-hide-empty
      (let ((inhibit-read-only t)
            (starts (list (point-min))))
        ;; Each block after the first opens with a blank line and a separator.
        (goto-char (point-min))
        (while (re-search-forward "^\n━+$" nil t)
          (push (match-beginning 0) starts))
        ;; Last block first, so earlier positions stay valid.
        (let ((end (point-max)))
          (dolist (start starts)
            (unless (or (text-property-not-all start end 'org-marker nil)
                        (text-property-not-all start end 'my/org-agenda-keep nil))
              (delete-region start end))
            (setq end start)))
        ;; A dropped first block leaves the next one's separator on top.
        (goto-char (point-min))
        (when (looking-at "\n*━+\n")
          (delete-region (point) (match-end 0)))
        (when (= (point-min) (point-max))
          (insert (propertize "\n» Nothing needs you: every list is clear\n"
                              'face 'org-agenda-structure)))
        (goto-char (point-min)))))
  (add-hook 'org-agenda-finalize-hook #'my/org-agenda-drop-empty-blocks)

  ;; Allen's Projects screen (DA_software.pdf, p. 7): the list on the
  ;; left, the chosen project's purpose, outcome and actions on the right.
  ;; n and p move through the list and show each project, narrowed to
  ;; itself, beside it; the cursor stays in the list, and the file stays
  ;; untouched until I press RET. On a frame too narrow for two columns
  ;; the list keeps a strip at the top and the project fills the rest.
  (defvar my/org-agenda-browse nil
    "Non-nil (a view's setting) makes follow mode show each entry's whole subtree.")

  (defvar-local my/org-agenda-browsing nil
    "Non-nil in an agenda buffer built by a browse view (C-c a P).")

  (defvar my/org-agenda-browse-min-columns 140
    "Frame width, in columns, from which the browsed project shows on the right.")

  (defun my/org-agenda-browse-setup ()
    "Show the followed entry as its own subtree, beside the list, in a frame of its own."
    (when my/org-agenda-browse
      (setq-local org-agenda-follow-indirect t)
      (setq my/org-agenda-browsing t)
      (let ((win (get-buffer-window (current-buffer))))
        (when (window-live-p win)
          (delete-other-windows win)))))
  (add-hook 'org-agenda-finalize-hook #'my/org-agenda-browse-setup)

  (defun my/org-agenda-browse-display-p (buffer _action)
    "Non-nil when BUFFER is a project shown from a browse view."
    (and (buffer-base-buffer (get-buffer buffer))
         (buffer-local-value 'my/org-agenda-browsing (window-buffer (selected-window)))))

  (defun my/org-agenda-browse-display (buffer alist)
    "Show BUFFER right of the list, or below a short list on a narrow frame.
The window that showed the last project is reused, so n and p never split again."
    (let ((last (cdr (assq 'window alist))))
      (if (and (window-live-p last) (not (eq last (selected-window))))
          (window--display-buffer buffer last 'reuse alist)
        (display-buffer-in-direction
         buffer
         (if (>= (frame-width) my/org-agenda-browse-min-columns)
             '((direction . right) (window-width . 0.62))
           '((direction . below) (window-height . 0.8)))))))

  (add-to-list 'display-buffer-alist
               '(my/org-agenda-browse-display-p (my/org-agenda-browse-display)))

  ;; The browsed project opens brief: its Info open, Notes and Tasks
  ;; showing their heading only. V (view all) opens every section and
  ;; closes them again; the cursor stays in the list. Long lines wrap,
  ;; so I read the project without leaving the list.
  (defvar my/org-agenda-browse-open-sections '("Info")
    "Sections of a browsed project shown open; the others show their heading only.")

  (defvar-local my/org-agenda-browse-all nil
    "Non-nil in a browsed project whose sections are all open (V).")

  (defun my/org-agenda-browse-fold (&optional all)
    "Wrap the browsed project's lines and open its Info only, or ALL of it."
    (when (buffer-live-p org-last-indirect-buffer)
      (with-current-buffer org-last-indirect-buffer
        (visual-line-mode 1)
        (setq my/org-agenda-browse-all all)
        (save-excursion
          (goto-char (point-min))
          (org-fold-subtree t)
          (org-fold-show-entry 'hide-drawers)
          (org-fold-show-children)
          (let ((level (1+ (org-outline-level))))
            (while (outline-next-heading)
              (when (and (= (org-outline-level) level)
                         (or all (member (org-get-heading t t t t)
                                         my/org-agenda-browse-open-sections)))
                (org-fold-show-subtree)
                (org-cycle-hide-drawers 'subtree)))))
        (dolist (win (get-buffer-window-list (current-buffer) nil t))
          (set-window-start win (point-min))))))

  (defun my/org-agenda-browse-brief (&rest _)
    "Open the project just shown from a browse view with Info only."
    (when my/org-agenda-browsing
      (my/org-agenda-browse-fold)))
  (advice-add 'org-agenda-tree-to-indirect-buffer :after #'my/org-agenda-browse-brief)

  (defun my/org-agenda-browse-toggle ()
    "Open every section of the browsed project, or close all but Info again."
    (interactive)
    (unless (and my/org-agenda-browsing (buffer-live-p org-last-indirect-buffer))
      (user-error "No project shown: press n or p in C-c a P"))
    (my/org-agenda-browse-fold
     (not (buffer-local-value 'my/org-agenda-browse-all org-last-indirect-buffer))))
  (with-eval-after-load 'org-agenda
    (define-key org-agenda-mode-map (kbd "V") #'my/org-agenda-browse-toggle))

  ;; The C-c a menu shows each view's name only. Its search string
  ;; (LEVEL=1/-DONE) is for org, not for me; hovering still shows it.
  (setq org-agenda-menu-show-matcher nil)

  ;; ── Contexts: where I am decides what I can do ────────────
  ;; Allen's lists, in the order every view shows them. Both C-c a c and
  ;; the dashboard are built from this list, so a context's list name
  ;; lives in one place (its key lives in org-tag-alist).
  (defconst my/org-contexts
    '(("@calls"    . "Calls")
      ("@computer" . "At Computer")
      ("@email"    . "Email")
      ("@messages" . "Messages (Teams, chat)")
      ("@office"   . "At Office")
      ("@agendas"  . "Agendas (people and meetings)")
      ("@read"     . "Read/Review")
      ("@errands"  . "Errands")
      ("@home"     . "At Home")
      ("@anywhere" . "Anywhere"))
    "Context tags and their list names, in the order the views show them.")

  (defconst my/org-no-context-match
    (concat (mapconcat (lambda (c) (concat "-" (car c))) my/org-contexts "") "/NEXT")
    "Tags search for next actions on no context list.")

  (defun my/org-no-context-count ()
    "How many next actions sit on no context list (future-scheduled ones excepted)."
    (length (delq nil (org-map-entries
                       (lambda ()
                         (let ((s (org-entry-get nil "SCHEDULED")))
                           (not (and s (> (org-time-stamp-to-now s) 0)))))
                       my/org-no-context-match 'agenda))))

  ;; A fourth flag beside Allen's three: an action with no context is on
  ;; no list I will look at when I sit down somewhere.
  (defun my/org-agenda-no-context-flag (&optional _match)
    "Flag: You have __ next actions with no context."
    (let ((n (my/org-no-context-count))
          (inhibit-read-only t))          ; the block before it left the buffer read-only
      (when (> n 0)
        (goto-char (point-max))
        ;; A block of its own, so an empty block before it can still be dropped.
        (unless (bobp)
          (insert "\n" (if (stringp org-agenda-block-separator)
                           org-agenda-block-separator
                         (make-string (window-width) org-agenda-block-separator))
                  "\n"))
        (insert (propertize (format "\n» You have %d next %s with no context (listed last under Next actions; C-c C-q adds one)\n"
                                    n (if (= n 1) "action" "actions"))
                            'face 'org-agenda-structure
                            'my/org-agenda-keep t)))))

  ;; ── System checks: my binder's rules (gtd-check.el, in dot) ─
  ;; One rule list and one engine; this block, M-x gtd-check (every item,
  ;; RET jumps to it), gtd-check.nu and autosync's pop-up are views of it.
  ;; Two writers (Emacs, Orgzly), one checker. Rules the dashboard already
  ;; flags in blocks of their own are left out here, so nothing shows twice.
  (load (expand-file-name "~/repos/dot/task-automation/elisp/gtd-check") 'noerror 'nomessage)
  (setq gtd-check-directories-function #'my/org-agenda-directories)
  (defconst my/org-checks-shown-elsewhere '(project-without-next next-without-context)
    "Rules the dashboard flags in blocks of their own (stuck projects, no context).")
  (defun my/org-agenda-checks-flag (&optional _match)
    "Flag: each binder rule something breaks, with a count (M-x gtd-check lists the items)."
    (when (fboundp 'gtd-check-run)
      (let* ((found (seq-remove (lambda (f) (memq (plist-get f :rule) my/org-checks-shown-elsewhere))
                                (mapcan #'gtd-check-run (my/org-agenda-directories))))
             (inhibit-read-only t))
        (when found
          (goto-char (point-max))
          (unless (bobp)
            (insert "\n" (if (stringp org-agenda-block-separator)
                             org-agenda-block-separator
                           (make-string (window-width) org-agenda-block-separator))
                    "\n"))
          (insert (propertize
                   (concat (format "\n» System checks: %d %s break a binder rule (M-x gtd-check lists each)\n"
                                   (length found) (if (= (length found) 1) "item" "items"))
                           (mapconcat (lambda (c) (format "    %s: %d\n" (gtd-check-rule (car c) :says) (cdr c)))
                                      (gtd-check-summary found) ""))
                   'face 'org-agenda-structure
                   'my/org-agenda-keep t))))))

  ;; Allen's action carries its project (p. 15); the file name does not
  ;; help me, so the dashboard's rows show the project instead. The
  ;; column is as wide as my longest open project, up to a limit.
  (defvar my/org-agenda-project-width-max 60
    "Widest the dashboard's project column grows, in characters.")

  (defun my/org-project-title ()
    "The heading at point without its keyword, tags or progress cookies."
    (replace-regexp-in-string
     " *\\[[0-9]*[%/][0-9]*\\]" "" (org-get-heading t t t t)))

  (defvar my--org-agenda-project-width nil
    "The project column's width, with the file states it was measured from.")

  (defun my/org-agenda-project-width ()
    "Width of the longest open project title shown, capped by the limit.
Measured again only when a projects.org has changed."
    (let* ((bufs (mapcar #'find-file-noselect (my/org-shown-file "projects.org")))
           (key (mapcar #'buffer-modified-tick bufs)))
      (unless (equal key (car my--org-agenda-project-width))
        (setq my--org-agenda-project-width
              (cons key
                    (apply #'max 0
                           (mapcar (lambda (buf)
                                     (with-current-buffer buf
                                       (org-with-wide-buffer
                                        (goto-char (point-min))
                                        (let ((w 0))
                                          (while (re-search-forward "^\\* " nil t)
                                            (unless (org-entry-is-done-p)
                                              (setq w (max w (string-width (my/org-project-title))))))
                                          w))))
                                   bufs)))))
      (min (cdr my--org-agenda-project-width) my/org-agenda-project-width-max)))

  (defun my/org-agenda-where ()
    "Where the action at point belongs, padded for a dashboard row.
An action in a project shows the project; a single action (tasks.org)
shows nothing. A NEXT anywhere else is in a file for non-actions, so
it names the file to refile it from (C-c C-w)."
    (let* ((file (file-name-nondirectory
                  (or (buffer-file-name (buffer-base-buffer)) "")))
           (where (cond
                   ((string= file "projects.org")
                    (save-excursion
                      (while (org-up-heading-safe))
                      (my/org-project-title)))
                   ((string= file "tasks.org") "")
                   (t (format "refile from %s" file)))))
      (truncate-string-to-width where (max 26 (my/org-agenda-project-width)) nil ?\s "…")))

  (defconst my/org-dashboard-action-settings
    '((org-agenda-todo-ignore-scheduled 'future)   ; calendar's until its day
      (org-agenda-tags-todo-honor-ignore-options t)
      (org-agenda-prefix-format "  %(my/org-agenda-where)  ")
      (org-agenda-todo-keyword-format "")
      (org-agenda-remove-tags t))
    "Settings for the dashboard's next-action blocks: each row shows its project.")

  ;; ── Quiet rows: say it once ───────────────────────────────
  ;; In a list view the header already names what every row shares (the
  ;; context, the person, the state), so a row shows only its own words:
  ;; no file name, no keyword, no tags. The space (personal, professional)
  ;; appears as a quiet grey label only when both spaces are on screen;
  ;; how long each item has waited is a toggle (W), off by default.
  (defconst my/org-agenda-quiet-settings
    '((org-agenda-prefix-format "    ")
      (org-agenda-todo-keyword-format "")
      (org-agenda-remove-tags t)
      (my--org-agenda-quiet t))
    "Settings for list views whose header says what every row shares.")

  ;; ── Tickler: a reminder, never a commitment ──────────────
  ;; Allen's tickler is 43 folders: you open today's and reconsider
  ;; what's inside. In org a tickler is an open TODO with a SCHEDULED
  ;; date (Clarify: incubate, then a date). It has its own block on the
  ;; day it falls due, missed ones included; it never shows in Today,
  ;; Next 7 days or Overdue, which hold commitments.
  (defun my/org-tickler-p ()
    "Non-nil when the entry at point is a tickler: TODO with a SCHEDULED date."
    (and (equal (org-get-todo-state) "TODO")
         (org-entry-get nil "SCHEDULED")
         (not (org-entry-get nil "DEADLINE"))))   ; a deadline is a commitment

  (defun my/org-skip-tickler ()
    "Skip a tickler, for blocks that hold commitments."
    (when (my/org-tickler-p)
      (or (outline-next-heading) (point-max))))

  (setq org-agenda-custom-commands
        `(("c" "Next actions by context (David Allen's lists)"
           (,@(mapcar (lambda (c)
                        `(tags-todo ,(concat (car c) "/NEXT")
                                    ((org-agenda-overriding-header ,(concat "\n» " (cdr c))))))
                      my/org-contexts)
            (todo "WAITING"            ((org-agenda-overriding-header "\n» Waiting For")))
            (tags-todo ,my/org-no-context-match
                       ((org-agenda-overriding-header "\n» No context yet (add one: C-c C-q)"))))
           ;; A day-specific action belongs to the calendar until its day
           ;; (Allen): one scheduled for Friday stays off these lists
           ;; until Friday. tags-todo obeys the ignore option only when told.
           ,(append my/org-agenda-quiet-settings
                    '((org-agenda-todo-ignore-scheduled 'future)
                      (org-agenda-tags-todo-honor-ignore-options t))))
          ;; Allen's Persons screen: discussion agendas and waiting-fors
          ;; for one person, team or meeting. Asks which (their tag).
          ("p" "One person/meeting: agendas and waiting-fors" my/org-person-view "")
          ;; Every Agendas list at a glance, one block per person or meeting.
          ("A" "All agendas, by person and meeting" my/org-all-agendas "")
          ;; Allen's Projects screen: every active project, one line each.
          ;; Follow mode is on from the start (F turns it off).
          ("P" "Projects (n/p to browse, RET to open)"
           tags "LEVEL=1/-DONE"
           ((org-agenda-overriding-header
             "\n» Projects  (n/p: next/previous, shown beside; V: open/close all sections; RET: open in its file; F: follow on/off)")
            (org-agenda-files (my/org-shown-file "projects.org"))
            (org-agenda-prefix-format "  %-10:c ")
            (org-agenda-start-with-follow-mode t)
            (my/org-agenda-browse t)))
          ;; The in-basket, item by item, for processing (Clarify: C-c g).
          ("i" "In-basket (to process)"
           tags "LEVEL=1"
           ((org-agenda-overriding-header "\n» In-basket")
            (org-agenda-files (my/org-in-basket-files))
            (org-agenda-prefix-format "  %-14:c ")))
          ;; What I've finished: projects, then actions, newest first,
          ;; archives included. Asks how far back.
          ("d" "Achievements: what I've finished" my/org-achievements "")
          ;; Weekly review, Get Current: one list at a time, Allen's order.
          ("R" "Weekly review: Get Current, one step at a time" my/gtd-get-current "")
          ("g" "GTD Dashboard"
           (;; Flags first, as on Allen's initial screen. Each block below
            ;; shows only when something is on it (my/org-agenda-hide-empty).
            (my/org-agenda-in-basket-flag "")

            (stuck ""
                   ((org-agenda-overriding-header "\n» Projects with no next action defined")
                    (org-agenda-files (my/org-shown-file "projects.org"))))

            (my/org-agenda-no-context-flag "")
            (my/org-agenda-checks-flag "")

            ;; Allen's third flag. Only actions carry dates: anything that
            ;; isn't an open TODO, NEXT or WAITING (reference, a finished
            ;; item, an old CANCELLED heading) can never be overdue. A missed
            ;; tickler is not overdue either: it waits in the Tickler block.
            (tags "SCHEDULED<\"<today>\"|DEADLINE<\"<today>\""
                  ((org-agenda-skip-function
                    '(or (org-agenda-skip-entry-if 'nottodo '("TODO" "NEXT" "WAITING"))
                         (my/org-skip-tickler)))
                   (org-agenda-overriding-header "\n» Previous calendar items not completed\n")
                   (org-agenda-prefix-format "  %i %-12:c %?-12t% s")
                   (org-agenda-sorting-strategy '(deadline-up scheduled-up))))

            ;; Section 2: TODAY (all of today's scheduled items)
            (agenda ""
                    ((org-agenda-span 'day)
                     (org-agenda-start-day "0d")
                     ;; Allen's day page is always there, empty or not (p. 2).
                     (org-agenda-overriding-header
                      ,(propertize "\n» Today\n" 'my/org-agenda-keep t))
                     (org-agenda-skip-function '(my/org-skip-tickler))
                     ;; Only what falls today: missed items are Overdue's,
                     ;; coming deadlines are Deadlines' (one item, one block).
                     (org-scheduled-past-days 0)
                     (org-deadline-past-days 0)
                     (org-deadline-warning-days 0)
                     (org-agenda-prefix-format "  %i %-12:c %?-12t% s")
                     (org-agenda-scheduled-leaders '("" ""))
                     (org-agenda-time-grid
                      '((daily today require-timed)
                        (800 1000 1200 1400 1600 1800 2000)
                        "......" "----------------"))))

            ;; Tickler: today's folder. Reminders to reconsider, not
            ;; commitments; missed ones stay here until I clarify them.
            (tags "SCHEDULED<=\"<today>\"/TODO"
                  ((org-agenda-overriding-header "\n» Tickler: reconsider today")
                   (org-agenda-skip-function
                    '(unless (my/org-tickler-p) (or (outline-next-heading) (point-max))))
                   (org-agenda-prefix-format "  %i %-12:c ")
                   (org-agenda-todo-keyword-format "")))

            ;; Section 3: UPCOMING (the 7 days after today, no DONE items).
            ;; Every day shows, empty or not, as on Allen's week strip (p. 2);
            ;; a 7-day span would otherwise snap back to Monday
            ;; (start-on-weekday).
            (agenda ""
                    ((org-agenda-span 7)
                     (org-agenda-start-day "+1d")
                     (org-agenda-start-on-weekday nil)
                     (org-agenda-show-all-dates t)
                     (org-scheduled-past-days 0)
                     (org-deadline-past-days 0)
                     (org-deadline-warning-days 0)
                     (org-agenda-skip-function
                      '(or (org-agenda-skip-entry-if 'todo '("DONE"))
                           (my/org-skip-tickler)))   ; a tickler shows on its day only
                     (org-agenda-overriding-header "\n» Next 7 days\n")
                     (org-agenda-prefix-format "  %i %-12:c %?-12t% s")
                     (org-agenda-scheduled-leaders '("" ""))
                     (org-agenda-time-grid nil)))

            ;; Allen's Projects column (p. 2): every active project, one line
            ;; each. C-c a P browses them.
            (tags "LEVEL=1/-DONE"
                  ((org-agenda-overriding-header "\n» Projects")
                   (org-agenda-files (my/org-shown-file "projects.org"))
                   (org-agenda-prefix-format "  ")))

            ;; Section 4: Next actions by context, as on Allen's initial
            ;; screen (Calls, Other, Errands). Each row shows its project.
            ;; The actions on no list come last, as a question to answer.
            ,@(mapcar (lambda (c)
                        `(tags-todo ,(concat (car c) "/NEXT")
                                    ((org-agenda-overriding-header ,(concat "\n» Next actions: " (cdr c)))
                                     ,@my/org-dashboard-action-settings)))
                      my/org-contexts)
            (tags-todo ,my/org-no-context-match
                       ((org-agenda-overriding-header
                         "\n» Next actions with no context: where would I do each? (C-c C-q adds one)")
                        ,@my/org-dashboard-action-settings))

            ;; Section 5: WAITING
            (todo "WAITING"
                  ((org-agenda-overriding-header "\n» Waiting For")
                   ,@my/org-dashboard-action-settings))

            ;; Section 6: Deadlines (extended to 14 days)
            (agenda nil
                    ((org-agenda-entry-types '(:deadline))
                     (org-agenda-format-date "")
                     (org-deadline-warning-days 14)
                     (org-agenda-overriding-header "\n» Deadlines")))

            ;; Finished projects stay out of sight, except those closed
            ;; recently: last, as a record rather than a call to act.
            ;; The in-basket's items are not listed here: the flag counts
            ;; them, and C-c a i lists them for processing.
            (tags (format "LEVEL=1+CLOSED>=\"<-%dd>\"/DONE" my/org-recent-days)
                  ((org-agenda-overriding-header
                    (format "\n» Projects completed in the last %d days" my/org-recent-days))
                   (org-agenda-files (my/org-shown-file "projects.org"))
                   (org-agenda-archives-mode t))))   ; still seen once archived
           ((my/org-agenda-hide-empty t)))))

  (defun my/org-person-tags ()
    "Tags in my agenda files that name a person (Capitalised)."
    (let ((case-fold-search nil))
      (seq-uniq
       (seq-filter (lambda (tag) (string-match-p "\\`[[:upper:]]" tag))
                   (mapcar (lambda (entry) (substring-no-properties (car entry)))
                           (org-global-tags-completion-table))))))

  (defun my/org-person-name (name)
    "NAME as one Capitalised tag: \"line manager\" becomes LineManager."
    (let ((parts (split-string (string-trim name) "[^[:alnum:]]+" t)))
      (mapconcat (lambda (w) (concat (upcase (substring w 0 1)) (substring w 1))) parts "")))

  (defun my/org-read-person (prompt)
    "Ask for a person, team or meeting with PROMPT; TAB completes names already used.
A new name is allowed; it is shaped into one Capitalised tag."
    (let ((name (my/org-person-name (completing-read prompt (my/org-person-tags)))))
      (if (string-empty-p name) (user-error "A name is needed") name)))

  (defun my/org-agenda-item-heading ()
    "Heading text for an Agendas capture: the topic, then :@agendas:<Name>:."
    (let* ((topic (read-string "To raise: "))
           (who (my/org-read-person "With (TAB for names already used): ")))
      (format "%s :@agendas:%s:" topic who)))

  (defun my/org-person-view (&optional _match)
    "Allen's Persons screen: what I want to raise with someone, and what I'm waiting for from them."
    (interactive)
    (let* ((person (my/org-read-person "Person, team or meeting (TAB completes): "))
           (org-agenda-custom-commands
            `(("p*" ,(concat "Agenda: " person)
               ((tags-todo ,(concat person "+@agendas")
                           ((org-agenda-overriding-header ,(format "\n» %s: to raise" person))))
                (tags-todo ,(concat person "/WAITING")
                           ((org-agenda-overriding-header ,(format "\n» %s: waiting for" person)))))
               ,my/org-agenda-quiet-settings))))
      (org-agenda nil "p*")))

  (defun my/org-all-agendas (&optional _match)
    "Every open @agendas item, one block per person, team or meeting."
    (interactive)
    (let* ((who (sort (seq-uniq
                       (mapcan (lambda (m)
                                 (org-with-point-at m
                                   (seq-filter (lambda (tag) (let ((case-fold-search nil)) (string-match-p "\\`[[:upper:]]" tag)))
                                               (org-get-tags))))
                               (org-map-entries #'point-marker "+@agendas/!" 'agenda)))
                      #'string<))
           (blocks (mapcar (lambda (tag)
                             `(tags-todo ,(concat tag "+@agendas")
                                         ((org-agenda-overriding-header ,(concat "\n» Agenda: " tag)))))
                           who))
           (org-agenda-custom-commands
            `(("A*" "All agendas" ,(or blocks '((tags-todo "@agendas" ((org-agenda-overriding-header "\n» Agendas: none yet (C-c c a adds one)")))))
               ,my/org-agenda-quiet-settings))))
      (org-agenda nil "A*")))

  ;; ── Weekly review: Get Current (C-c a R) ──────────────────
  ;; Allen's Weekly De-Briefing (DA_software.pdf p. 17), the part after
  ;; Get Clear (data dump, process the in-basket): one list at a time, in
  ;; the screen's order. C-c a R shows the next step; the echo area names
  ;; it and the question to ask. A review left for 12 hours starts again.
  ;; Step one is mine, not Allen's: the system checks, because a list I
  ;; can't trust is not worth reviewing (conflict markers, 2026-11-04).
  (defvar my/gtd-get-current-step 0 "The next Get Current step (0 is the first).")
  (defvar my/gtd-get-current-last nil "When the last Get Current step was shown.")
  (defconst my/gtd-get-current-steps
    '(("System checks" "repair anything that makes a list untrustworthy (RET jumps to it)"
       my/gtd-get-current-checks)
      ("Daily pages since the last review" "anything done, missed or noted still to capture?"
       my/gtd-get-current-past)
      ("Today's calendar" "is today still right?"
       my/gtd-get-current-today)
      ("Project review" "for each one: anything done, anything new to add, a next action?"
       my/gtd-get-current-projects)
      ("Waiting-for review" "chase it, note the date, or tick it off"
       my/gtd-get-current-waiting)
      ("Routines and checklists" "does a checklist remind me of anything?"
       my/gtd-get-current-checklists)
      ("Upcoming calendar" "what needs preparing, or a next action now?"
       my/gtd-get-current-upcoming)
      ("Next actions review" "mark off what is done; is each still the right next step?"
       my/gtd-get-current-actions))
    "Get Current, in the order of Allen's Weekly De-Briefing screen: (NAME QUESTION FUNCTION).")

  (defun my/gtd-get-current (&optional _match)
    "Show the next step of Get Current; run it again (C-c a R) for the step after."
    (interactive)
    (when (or (null my/gtd-get-current-last)
              (> (float-time (time-since my/gtd-get-current-last)) (* 12 3600))
              (>= my/gtd-get-current-step (length my/gtd-get-current-steps)))
      (setq my/gtd-get-current-step 0))
    (let* ((n my/gtd-get-current-step)
           (step (nth n my/gtd-get-current-steps))
           (last (= (1+ n) (length my/gtd-get-current-steps))))
      (setq my/gtd-get-current-step (1+ n)
            my/gtd-get-current-last (current-time))
      (funcall (nth 2 step))
      (message "Get Current %d/%d, %s: %s  (C-c a R: %s)"
               (1+ n) (length my/gtd-get-current-steps) (nth 0 step) (nth 1 step)
               (if last "start again. Get Creative is next: someday-maybe.org, horizons.org"
                 "next step"))))

  (defun my/gtd-get-current--view (key desc type match settings)
    "Show one agenda view built here (KEY DESC TYPE MATCH SETTINGS), as person-view does."
    (let ((org-agenda-custom-commands `((,key ,desc ,type ,match ,settings))))
      (org-agenda nil key)))

  (defun my/gtd-get-current-checks ()
    (if (fboundp 'gtd-check) (gtd-check)
      (message "gtd-check.el is not loaded (~/repos/dot/task-automation/elisp/)")))

  (defun my/gtd-get-current-past ()
    (my/gtd-get-current--view
     "R1" "Daily pages since the last review" 'agenda ""
     '((org-agenda-span 8)
       (org-agenda-start-day "-7d")
       (org-agenda-start-on-weekday nil)
       (org-agenda-show-all-dates t)
       (org-agenda-start-with-log-mode t)
       (org-agenda-log-mode-items '(closed state))
       (org-agenda-overriding-header "\n» Daily pages since the last review (l: what I finished, on/off)\n"))))

  (defun my/gtd-get-current-today ()
    (my/gtd-get-current--view
     "R2" "Today's calendar" 'agenda ""
     '((org-agenda-span 'day)
       (org-agenda-start-day "0d")
       (org-agenda-overriding-header "\n» Today's calendar\n"))))

  (defun my/gtd-get-current-projects ()
    (org-agenda nil "P"))

  (defun my/gtd-get-current-waiting ()
    (my/gtd-get-current--view
     "R4" "Waiting For" 'todo "WAITING"
     `((org-agenda-overriding-header "\n» Waiting For")
       ,@my/org-agenda-quiet-settings)))

  (defun my/gtd-get-current-checklists ()
    (let ((file (expand-file-name "reference/checklists.org" my/org-root)))
      (if (file-exists-p file) (find-file file)
        (message "No checklists yet: %s" (abbreviate-file-name file)))))

  (defun my/gtd-get-current-upcoming ()
    (my/gtd-get-current--view
     "R6" "Upcoming calendar" 'agenda ""
     '((org-agenda-span 14)
       (org-agenda-start-day "+1d")
       (org-agenda-start-on-weekday nil)
       (org-agenda-show-all-dates t)
       (org-deadline-warning-days 0)
       (org-agenda-skip-function '(org-agenda-skip-entry-if 'todo '("DONE")))
       (org-agenda-overriding-header "\n» Upcoming calendar: the next 14 days\n"))))

  (defun my/gtd-get-current-actions ()
    (org-agenda nil "c"))

  ;; ── Quiet labels, right-aligned and grey ──────────────────
  (defvar my--org-agenda-quiet nil
    "Non-nil while a quiet view is being built (set by its settings).")
  (defvar-local my--org-agenda-quiet-buffer nil
    "Non-nil in an agenda buffer built as a quiet view.")
  (defvar my/org-agenda-show-age nil
    "Show how long each open item has waited, in quiet views (W toggles it).")

  (defun my/org-entry-age-days (marker)
    "Whole days since the entry at MARKER was captured (or first made NEXT), or nil."
    (org-with-point-at marker
      (let* ((end (save-excursion (outline-next-heading) (point)))
             (date (or (save-excursion
                         (when (re-search-forward "/Captured/ \\[\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\)" end t)
                           (match-string 1)))
                       (let ((a (org-entry-get nil "ACTIVATED")))
                         (and a (string-match "[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}" a)
                              (match-string 0 a))))))
        (when date
          (max 0 (floor (/ (float-time (time-subtract (current-time) (org-time-string-to-time date)))
                           86400)))))))

  (defun my/org-entry-space (marker)
    "The name of the space the entry at MARKER lives in, as a string."
    (let ((file (buffer-file-name (marker-buffer marker))))
      (when file
        (car (seq-find (lambda (s) (string-prefix-p (cdr s) (file-truename file)))
                       (mapcar (lambda (s) (cons (symbol-name (car s)) (file-truename (cdr s))))
                               (my/org-present-spaces)))))))

  (defun my--org-agenda-label (marker)
    "The quiet label for the entry at MARKER: age (when shown), space (when both show)."
    (let ((parts nil))
      (when (and (eq my/org-view 'all) (cdr (my/org-present-spaces)))
        (when-let ((space (my/org-entry-space marker))) (push space parts)))
      (when (and my/org-agenda-show-age
                 (not (org-with-point-at marker (org-entry-is-done-p))))
        (when-let ((days (my/org-entry-age-days marker)))
          (push (if (= days 0) "today" (format "%dd" days)) parts)))
      (when parts (string-join parts "  "))))

  (defun my--org-agenda-quiet-finalize ()
    "Mark a quiet view, then add its grey labels at the right edge.
Org also runs this after changing one line (t, :), outside the view's
settings, so the buffer remembers it is quiet; a fresh build resets it."
    (when my--org-agenda-quiet (setq my--org-agenda-quiet-buffer t))
    (remove-overlays (point-min) (point-max) 'my-quiet-label t)
    (when my--org-agenda-quiet-buffer
      (save-excursion
        (goto-char (point-min))
        (while (not (eobp))
          (when-let* ((marker (org-get-at-bol 'org-hd-marker))
                      (label (my--org-agenda-label marker)))
            (let ((ov (make-overlay (line-end-position) (line-end-position))))
              (overlay-put ov 'my-quiet-label t)
              (overlay-put ov 'after-string
                           (concat (propertize " " 'display `(space :align-to (- right ,(1+ (string-width label)))))
                                   (propertize label 'face 'shadow)))))
          (forward-line 1)))))
  (add-hook 'org-agenda-finalize-hook #'my--org-agenda-quiet-finalize)

  (defun my/org-agenda-toggle-age ()
    "Show or hide how long each open item has waited (quiet views)."
    (interactive)
    (setq my/org-agenda-show-age (not my/org-agenda-show-age))
    (org-agenda-redo)
    (message "Age %s" (if my/org-agenda-show-age "shown" "hidden")))

  ;; ── Agenda edits save at once ─────────────────────────────
  ;; Marking, tagging, scheduling or refiling from an agenda writes the
  ;; changed files straight away (autosync then commits them), and a quiet
  ;; view rebuilds so its rows stay clean. One smooth motion (principle 50).
  (defvar my--org-agenda-in-bulk nil
    "Non-nil during a bulk action (B): save once at the end, not per item.")

  (defun my/org-agenda-save-after-edit (&rest _)
    "Save every changed org file; rebuild a quiet view."
    (unless my--org-agenda-in-bulk
      (org-save-all-org-buffers)
      (when (and (derived-mode-p 'org-agenda-mode) my--org-agenda-quiet-buffer)
        (org-agenda-redo))))

  (dolist (cmd '(org-agenda-todo org-agenda-set-tags org-agenda-priority
                 org-agenda-schedule org-agenda-deadline org-agenda-refile
                 org-agenda-add-note org-agenda-set-property org-agenda-set-effort
                 org-agenda-archive-default org-agenda-kill))
    (advice-add cmd :after #'my/org-agenda-save-after-edit))

  (defun my--org-agenda-bulk-then-save (fn &rest args)
    "Run a bulk action, then save and rebuild once."
    (let ((my--org-agenda-in-bulk t)) (apply fn args))
    (my/org-agenda-save-after-edit))
  (advice-add 'org-agenda-bulk-action :around #'my--org-agenda-bulk-then-save)

  (with-eval-after-load 'org-agenda
    (define-key org-agenda-mode-map (kbd "W") #'my/org-agenda-toggle-age))

  ;; ── Achievements (C-c a d) ────────────────────────────────
  ;; Finished items keep their CLOSED stamp; the weekly review archives
  ;; them (my/gtd-archive-done) into the *.org_archive beside each file.
  ;; This view reads both, so nothing finished is ever lost from sight.
  ;; Topics raised from Agendas are conversations, not outcomes: left out.
  (defun my/org-closed-time (marker)
    "The CLOSED time of the entry at MARKER, or nil."
    (when-let ((c (and marker (org-with-point-at marker (org-entry-get nil "CLOSED")))))
      (org-time-string-to-time c)))

  (defun my/org-agenda-closed-label ()
    "The day this entry was finished, as \"27 Oct\" (for the prefix)."
    (let ((c (org-entry-get (point) "CLOSED")))
      (if c (format-time-string "%e %b" (org-time-string-to-time c)) "")))

  (defun my/org-agenda-cmp-closed (a b)
    "Order agenda lines A and B by when they were finished."
    (let ((ta (my/org-closed-time (get-text-property 0 'org-marker a)))
          (tb (my/org-closed-time (get-text-property 0 'org-marker b))))
      (cond ((and (null ta) (null tb)) nil)
            ((null ta) -1)
            ((null tb) 1)
            ((time-less-p ta tb) -1)
            ((time-less-p tb ta) 1))))

  ;; A task archived on its own from inside a project lands at level 1 in
  ;; projects.org_archive, like a project. Org gives it ARCHIVE_OLPATH (its
  ;; old outline path); a whole project archived from level 1 has none.
  ;; So that property tells a stray task from a project. Tested in bare
  ;; Emacs (org 9.7.11), 2026-11-05.
  (defun my/org-archived-from-inside-p ()
    "Non-nil when the entry was archived from inside another heading."
    (org-entry-get nil "ARCHIVE_OLPATH"))

  (defun my/org-skip-archived-from-inside ()
    "Skip a task archived from inside a project (it is not a project)."
    (when (my/org-archived-from-inside-p)
      (or (outline-next-heading) (point-max))))

  (defun my/org-skip-project-heading ()
    "Skip a project's own heading (level 1 in projects.org or its archive)."
    (when (and (= (org-current-level) 1)
               (string-prefix-p "projects.org" (file-name-nondirectory (or buffer-file-name "")))
               (not (my/org-archived-from-inside-p)))
      (or (outline-next-heading) (point-max))))

  (defun my/org-achievements (&optional _match)
    "What I've finished: projects, then actions, newest first; archives included."
    (interactive)
    (let* ((span (pcase (read-char-choice "Achievements in: [w]eek  [m]onth  [y]ear  [a]ll   " '(?w ?m ?y ?a))
                   (?w '("the last 7 days" . "<-7d>"))
                   (?m '("the last month" . "<-1m>"))
                   (?y '("the last year" . "<-1y>"))
                   (?a '("all time" . nil))))
           (closed (if (cdr span) (format "+CLOSED>=\"%s\"" (cdr span)) ""))
           (org-agenda-custom-commands
            `(("d*" "Achievements"
               ((tags ,(concat "LEVEL=1" closed "/DONE")
                      ((org-agenda-overriding-header ,(format "\n» Projects finished, %s" (car span)))
                       (org-agenda-files ',(my/org-shown-file "projects.org"))
                       (org-agenda-skip-function '(my/org-skip-archived-from-inside))))
                (tags ,(concat "-@agendas" closed "/DONE")
                      ((org-agenda-overriding-header ,(format "\n» Actions done, %s" (car span)))
                       (org-agenda-skip-function '(my/org-skip-project-heading)))))
               ((org-agenda-archives-mode t)
                (org-agenda-prefix-format "  %-7(my/org-agenda-closed-label) ")
                (org-agenda-todo-keyword-format "")
                (org-agenda-remove-tags t)
                (org-agenda-sorting-strategy '((tags user-defined-down)))
                (org-agenda-cmp-user-defined #'my/org-agenda-cmp-closed)
                (my--org-agenda-quiet t))))))
      (org-agenda nil "d*")))

  ;; Visual formatting for agenda
  (setq org-agenda-block-separator ?━
        org-agenda-compact-blocks nil)

  ;; Full window for capture
  (add-hook 'org-capture-mode-hook #'delete-other-windows)

  ;; Keep org files ending with a newline (clean git diffs)
  (defun my/ensure-final-newline ()
    (when (and (derived-mode-p 'org-mode)
               (not (eq (char-before (point-max)) ?\n)))
      (save-excursion (goto-char (point-max)) (insert "\n"))))
  (add-hook 'before-save-hook #'my/ensure-final-newline))

;; ── Global org bindings ───────────────────────────────────────
(global-set-key (kbd "C-c a") #'org-agenda)
(global-set-key (kbd "C-c c") #'org-capture)
(defun my/capture-with-link ()
  "Capture to the inbox with a link back to where I am."
  (interactive)
  (call-interactively #'org-store-link)
  (org-capture nil "i"))
(global-set-key (kbd "C-c i") #'my/capture-with-link)


;;; ── GTD Clarify Workflow ─────────────────────────────────────
;;;
;;; Press  C  on any agenda item to process it through the GTD
;;; decision tree:
;;;
;;;   Actionable?  (Am I committed to doing something about it?)
;;;     No  -> [t]rash / [i]ncubate = Someday/Maybe / [r]eference
;;;     Yes -> Under 2 min? -> DONE (do it now)
;;;           No -> [n]ext / [w]aiting / [s]cheduled / [p]roject
;;;
;;; The item stays in its own space: a professional item clarified at home is
;;; filed in professional's files, a personal one in personal's. The wardrobe's
;;; contents never move into the house, nor the reverse.

(defun my/gtd-ask-context ()
  "Allen: deciding a next action means putting it on the list for the
context it needs. One key from my contexts; SPC leaves it for later
(it then shows under \"No context yet\" in C-c a c)."
  (let* ((ctx (seq-filter (lambda (e) (and (consp e) (stringp (car e))
                                           (string-prefix-p "@" (car e))))
                          org-tag-alist))
         (key (read-char-choice
               (concat "Context:  "
                       (mapconcat (lambda (e) (format "[%c]%s" (cdr e) (substring (car e) 1))) ctx "  ")
                       "  [SPC] later   ")
               (cons ?\s (mapcar #'cdr ctx)))))
    (car (rassq key ctx))))

;; (Candidate-TODOs helper removed: projects no longer hold nested TODOs.
;; A captured action already under a project is promoted by hand or by
;; my/gtd-move-action-to-project.)
(defun my/gtd-get-projects (dir)
  "Active level-1 headings from DIR's projects.org, with progress cookies stripped."
  (let ((file (expand-file-name "projects.org" dir)) projects)
    (when (file-exists-p file)
      (with-current-buffer (find-file-noselect file)
        (save-excursion
          (goto-char (point-min))
          (while (re-search-forward org-heading-regexp nil t)
            (when (and (= (org-current-level) 1)
                       (not (org-entry-is-done-p)))
              (push (replace-regexp-in-string
                     " *\\[[0-9]*[%/][0-9]*\\] *" ""
                     (org-get-heading t t t t))
                    projects))))))
    (nreverse projects)))

(defun my/gtd-project-code (project dir)
  "PROJECT heading's :CODE: property in DIR's projects.org, nil if absent."
  (with-current-buffer (find-file-noselect (expand-file-name "projects.org" dir))
    (save-excursion
      (goto-char (point-min))
      (catch 'found
        (while (re-search-forward
                (format "^\\* %s\\s-*$" (regexp-quote project)) nil t)
          (throw 'found (org-entry-get (point) "CODE")))
        nil))))

(defun my/gtd-next-project-code (&optional dir)
  "Next unused project code P-YYMM-NN for this month, from projects.org CODEs.
DIR is the space folder; nil means my home space."
  (let* ((file (expand-file-name "projects.org" (or dir my/org-root)))
         (prefix (format "P-%s" (format-time-string "%y%m")))
         (codes (and (file-exists-p file)
                     (org-map-entries
                      (lambda () (or (org-entry-get (point) "CODE") ""))
                      nil (list file)))))
    (cl-loop for n from 1
             for code = (format "%s-%02d" prefix n)
             unless (member code codes) return code)))

(defun my/gtd-move-action-to-project (marker project dir &optional state)
  "Move the action at MARKER under PROJECT's Project Support heading
in DIR's projects.org as plain text (its TODO keyword stripped). When
PROJECT has no next action yet in tasks.org, the moved action becomes it:
NEXT there with a :PROJECT_CODE: naming the project's :CODE:."
  (ignore state)                       ; kept for call compatibility
  (org-with-point-at marker
    (org-back-to-heading t)
    (org-cut-subtree)
    (save-buffer))
  (with-current-buffer (find-file-noselect (expand-file-name "projects.org" dir))
    (save-excursion
      (goto-char (point-min))
      (unless (re-search-forward
               (format "^\\* %s\\s-*$" (regexp-quote project)) nil t)
        (error "Project not found: %s" project))
      ;; Into Project Support: create it if absent, then paste inside it.
      (let ((support-end nil))
        (unless (re-search-forward "^\\*\\* Project Support\\s-*$" nil t)
          (org-end-of-subtree t)
          (insert "\n** Project Support\n")
          (forward-line -1))
        (org-end-of-subtree t)
        (setq support-end (point))
        (unless (bolp) (insert "\n"))
        (let ((beg (point)))
          (org-paste-subtree 3)
          (save-excursion
            (goto-char beg)
            (org-map-tree
             (lambda ()
               (when (org-get-todo-state)
                 (org-todo "")))))))
      (save-buffer)))
  (unless (my/gtd-project-has-next project dir)
    (let ((code (my/gtd-project-code project dir)))
      (with-current-buffer (find-file-noselect (expand-file-name "tasks.org" dir))
        (goto-char (point-max))
        (unless (bolp) (insert "\n"))
        (insert (format "* NEXT %s\n:PROPERTIES:\n:PROJECT_CODE: %s\n:END:\n/Captured/ from clarify\n\n"
                        (or code project) (or code "")))
        (save-buffer)))))

(defun my/gtd-project-has-next (project dir)
  "Whether tasks.org in DIR has a NEXT with :PROJECT_CODE: matching
PROJECT's :CODE: (falls back to the old :PROJECT: name match)."
  (let ((code (my/gtd-project-code project dir)))
    (with-current-buffer (find-file-noselect (expand-file-name "tasks.org" dir))
      (save-excursion
        (goto-char (point-min))
        (catch 'found
          (while (re-search-forward "^\\* NEXT\\b" nil t)
            (let ((pc (org-entry-get (point) "PROJECT_CODE" t))
                  (po (org-entry-get (point) "PROJECT" t)))
              (when (or (and code pc (string= pc code))
                        (and po (string= po project)))
                (throw 'found t))))
          nil)))))

(defun my/gtd-clarify ()
  "Process the current agenda item through the GTD decision tree."
  (interactive)
  (unless (eq major-mode 'org-agenda-mode)
    (user-error "Run my/gtd-clarify from org-agenda"))
  (let* ((marker     (or (org-get-at-bol 'org-marker) (org-agenda-error)))
         (dir        (my/gtd-space-dir marker))
         (agenda-line (line-number-at-pos)))

    (if (not (y-or-n-p "Actionable (committed to act on it)? "))

        (pcase (read-char-choice
                "Not actionable:  [t]rash  [i]ncubate (Someday/Maybe)  [r]eference   " '(?t ?i ?r))
          (?t
           (org-with-point-at marker
             (org-back-to-heading t)
             (delete-region (point) (save-excursion (org-end-of-subtree t t))))
           (message "Trashed."))
          (?i
           (if (y-or-n-p "Schedule for a specific date? ")
               (org-with-point-at marker
                 (org-todo "TODO")
                 (call-interactively #'org-schedule)
                 (org-refile nil nil (list "tasks.org" (expand-file-name "tasks.org" dir) nil nil)))
             (org-with-point-at marker
               (org-todo "TODO")
               (org-refile nil nil (list "someday-maybe.org"
                                         (expand-file-name "someday-maybe.org" dir) nil nil))))
           (message "Incubated."))
          (?r
           ;; Reference is not an action, so it keeps no keyword and no
           ;; date (C-u removes a SCHEDULED or DEADLINE line).
           (org-with-point-at marker
             (org-todo "")
             (org-schedule '(4))
             (org-deadline '(4))
             (org-refile nil nil (list "reference.org" (expand-file-name "reference.org" dir) nil nil)))
           (message "Filed as reference.")))

      (if (y-or-n-p "Under 2 minutes?  Do it now -> DONE? ")
          (progn
            (org-with-point-at marker
              (org-todo "DONE")
              (org-archive-subtree))   ; the record of finished items (C-c a d)
            (message "Marked DONE. Go do it!"))

        (pcase (read-char-choice
                "Type:  [n]ext  [w]aiting  [s]cheduled  [p]roject   "
                '(?n ?w ?s ?p))

          (?n
           (if (y-or-n-p "Part of an existing project? ")
               (let ((sel (completing-read "Project: " (my/gtd-get-projects dir) nil t)))
                 (my/gtd-move-action-to-project marker sel dir "NEXT")
                 (message "Moved under project: %s (it becomes the project's NEXT if none yet)" sel))
             (let ((ctx (my/gtd-ask-context)))
               (org-with-point-at marker
                 (org-todo "NEXT")
                 (when ctx (org-toggle-tag ctx 'on))
                 (org-entry-put nil "ACTIVATED" (format-time-string "[%Y-%m-%d]"))
                 (org-refile nil nil (list "tasks.org" (expand-file-name "tasks.org" dir) nil nil)))
               (message "Marked NEXT%s." (if ctx (concat " " ctx) ", no context yet")))))

          (?w
           (let ((note (read-string "Waiting for (person / thing): ")))             
             (if (y-or-n-p "Part of an existing project? ")
                 (let ((sel (completing-read "Project: " (my/gtd-get-projects dir) nil t)))
                   (my/gtd-move-action-to-project marker sel dir "WAITING")
                   (message "WAITING in project's waiting line: %s" sel))
               (org-with-point-at marker
                 (org-todo "WAITING")
                 (org-entry-put nil "WAITING_FOR" note)
                 (org-refile nil nil (list "tasks.org" (expand-file-name "tasks.org" dir) nil nil)))
               (message "Marked WAITING for: %s" note))))

          (?s
           (let ((ctx (my/gtd-ask-context)))
           (org-with-point-at marker
             (org-todo "NEXT")
             (when ctx (org-toggle-tag ctx 'on))
             (call-interactively #'org-schedule)
             (org-entry-put nil "ACTIVATED" (format-time-string "[%Y-%m-%d]"))
             (org-refile nil nil (list "agenda.org" (expand-file-name "agenda.org" dir) nil nil))))
           (message "Scheduled and moved to agenda."))

          (?p
           ;; The flat project format: a level-1 heading in projects.org
           ;; (the Projects list) with purpose, successful outcome and a
           ;; Project Support heading beneath. Its ONE next action goes to
           ;; tasks.org as NEXT with a :PROJECT_CODE: naming the project's
           ;; :CODE: (P-YYMM-NN, assigned here).
           (org-with-point-at marker
             (org-back-to-heading t)
             (org-todo "")          ; a project has no keyword: its list is its status
             (let* ((here    (point-marker))
                    (heading (replace-regexp-in-string
                              " *\\[[0-9]*[%/][0-9]*\\] *" "" (org-get-heading t t t t)))
                    (end     (save-excursion (org-end-of-subtree t t))))
               (org-edit-headline heading)
               (let ((purpose (read-string "Purpose (why): "))
                     (outcome (read-string "Successful outcome: "))
                     (first-next (read-string "First NEXT action: "))
                     (ctx (my/gtd-ask-context))
                     (code nil))
                 (unless (re-search-forward "^\\*Purpose:" end t)
                   (goto-char end)
                   (insert (format "\n\n*Purpose:* %s\n\n*Successful outcome:* %s\n** Project Support\n"
                                   purpose outcome))
                   (save-buffer))
                 (setq code (my/gtd-next-project-code dir))
                 (org-entry-put (point) "CODE" code)
                 (save-buffer)
                 (with-current-buffer (find-file-noselect
                                       (expand-file-name "tasks.org" dir))
                   (goto-char (point-max))
                   (unless (bolp) (insert "\n"))
                   (insert (format "* NEXT %s%s\n:PROPERTIES:\n:PROJECT_CODE: %s\n:ACTIVATED: %s\n:END:\n/Captured/ from clarify\n\n"
                                   first-next (if ctx (format " :%s:" ctx) "")
                                   code
                                   (format-time-string "[%Y-%m-%d]")))
                   (save-buffer)))
               (goto-char here)
               (org-back-to-heading t)
               (org-refile nil nil
                           (list "projects.org" (expand-file-name "projects.org" dir) nil nil))))
           (message "Expanded to project.")))))

    (org-agenda-redo)
    (goto-char (point-min))
    (forward-line (1- agenda-line))))

(with-eval-after-load 'org-agenda
  (define-key org-agenda-mode-map (kbd "C") #'my/gtd-clarify))

;; One-off tidy for the move to Allen's states: every heading still
;; marked CANCELLED (from before) is filed as reference, with its notes,
;; in the archive file beside it (tasks.org -> tasks.org_archive). Org
;; records where each came from and when. Safe to run again: it only
;; looks for CANCELLED headings, so a second run finds none.
(defun my/gtd-archive-cancelled ()
  "File every CANCELLED heading in every space as reference (*.org_archive)."
  (interactive)
  (let ((n 0))
    (dolist (file (my/org-space-files))
      (with-current-buffer (find-file-noselect file)
        (org-with-wide-buffer
         (goto-char (point-min))
         (while (let ((case-fold-search nil))
                  (re-search-forward "^\\*+ CANCELLED\\b" nil t))
           (beginning-of-line)
           (org-archive-subtree)
           (setq n (1+ n))
           (goto-char (point-min))))
        (save-buffer)))
    (org-save-all-org-buffers)
    (message "Filed %d CANCELLED item%s as reference in *.org_archive" n (if (= n 1) "" "s"))))

;; Weekly review: every finished top-level heading (a DONE action in a
;; flat file, a DONE project with its whole plan) moves into the archive
;; file beside it, with org's record of where it came from and when.
;; C-c a d still shows it. Safe to run again: a second run finds nothing.
(defun my/gtd-archive-done ()
  "Archive every DONE top-level heading in every space (*.org_archive)."
  (interactive)
  (let ((n 0))
    (dolist (file (my/org-space-files))
      (unless (string= (file-name-nondirectory file) "done.org")
        (with-current-buffer (find-file-noselect file)
          (org-with-wide-buffer
           (goto-char (point-min))
           (while (let ((case-fold-search nil))
                    (re-search-forward "^\\* DONE\\b" nil t))
             (beginning-of-line)
             (org-archive-subtree)
             (setq n (1+ n))
             (goto-char (point-min))))
          (save-buffer))))
    (org-save-all-org-buffers)
    (message "Archived %d finished item%s (C-c a d shows them)" n (if (= n 1) "" "s"))))

;; One-off: done.org retires. Its headings move, unchanged, into
;; tasks.org_archive beside it, where C-c a d reads them; then the empty
;; done.org is deleted if I say yes. Safe to run again: with no done.org
;; it does nothing.
(defun my/gtd-retire-done-file ()
  "Move done.org's headings into tasks.org_archive in each space, then offer to delete done.org."
  (interactive)
  (dolist (space (my/org-present-spaces))
    (let ((file (expand-file-name "done.org" (cdr space))))
      (when (file-exists-p file)
        (let ((n 0))
          (with-current-buffer (find-file-noselect file)
            (org-with-wide-buffer
             (let ((org-archive-location "tasks.org_archive::"))
               (goto-char (point-min))
               (while (re-search-forward "^\\* " nil t)
                 (beginning-of-line)
                 (org-archive-subtree)
                 (setq n (1+ n))
                 (goto-char (point-min)))))
            (save-buffer))
          (org-save-all-org-buffers)
          (if (y-or-n-p (format "%s: moved %d heading%s into tasks.org_archive. Delete done.org? "
                                (car space) n (if (= n 1) "" "s")))
              (progn (kill-buffer (find-buffer-visiting file))
                     (delete-file file)
                     (message "%s: done.org deleted; autosync commits the change" (car space)))
            (message "%s: done.org kept (now without headings)" (car space))))))))

(defun my/zet-new-file ()
  "A new zet note in my home space: zet/YYYYMMDDHHMM.org (seconds added if that minute is taken)."
  (let* ((dir (file-name-as-directory (my/org-file "zet")))
         (file (expand-file-name (format-time-string "%Y%m%d%H%M.org") dir)))
    (make-directory dir t)
    (if (file-exists-p file)
        (expand-file-name (format-time-string "%Y%m%d%H%M%S.org") dir)
      file)))

(use-package org-roam
  :ensure t
  :custom
  ;; Roam notes live inside the org root of this machine.
  (org-roam-directory (file-truename (my/org-file "roam")))
  (org-roam-completion-everywhere t)
  (org-roam-capture-templates
   '(("d" "default" plain
      "%?"
      :target (file+head "%<%Y%m%d%H%M%S>-${slug}.org"
                         "#+title: ${title}\n#+filetags: :\n\n")
      :unnarrowed t)))
  :bind
  (("C-c n l" . org-roam-buffer-toggle)
   ("C-c n f" . org-roam-node-find)
   ("C-c n i" . org-roam-node-insert)
   ("C-c n c" . org-roam-capture))
  :config
  (org-roam-db-autosync-mode))

(use-package org-roam-ui
  :ensure t
  :after org-roam
  :custom
  (org-roam-ui-sync-theme t)
  (org-roam-ui-follow t)
  (org-roam-ui-update-on-save t)
  (org-roam-ui-open-on-start nil))

;;; ============================================================
;;; 6. LANGUAGES
;;; ============================================================

;; --- Ruby / Rails ----------------------------------------
;; ruby-lsp: gem install ruby-lsp  (via mise in WSL)
(use-package ruby-mode
  :ensure nil  ;; built-in
  :hook (ruby-mode . rubocop-mode))

(use-package rubocop :after ruby-mode)

(use-package inf-ruby
  :hook (ruby-mode . inf-ruby-minor-mode))

;; --- Terraform -------------------------------------------
(use-package terraform-mode
  :custom (terraform-indent-level 2)
  :hook (terraform-mode . outline-minor-mode))

;; --- Go --------------------------------------------------
(use-package go-mode
  :hook (go-mode . (lambda ()
                     (setq-local tab-width        4
                                 indent-tabs-mode t))))

;; --- Python ----------------------------------------------
(use-package python
  :ensure nil
  :custom (python-shell-interpreter "python3"))

;; --- PowerShell ------------------------------------------
;; Provides powershell-mode; covers .ps1 / .psm1 / .psd1
(use-package powershell
  :mode (("\\.ps1\\'"  . powershell-mode)
         ("\\.psm1\\'" . powershell-mode)
         ("\\.psd1\\'" . powershell-mode)))

;; --- Nushell ---------------------------------------------
(use-package nushell-mode
  :mode ("\\.nu\\'"))

;; --- Terraform template files (*.tftpl) ------------------
;; treesit-auto cannot infer language from double extensions,
;; so we dispatch manually based on the inner extension.

(defun my/tftpl-mode ()
  "Choose a major mode for Terraform template files by inner extension."
  (let ((name (file-name-nondirectory (or buffer-file-name ""))))
    (cond
     ((string-match-p "\\.ps1\\.tftpl\\'"   name) (powershell-mode))
     ((string-match-p "\\.tf\\.tftpl\\'"    name) (terraform-mode))
     ((string-match-p "\\.ya?ml\\.tftpl\\'" name) (yaml-mode))
     ((string-match-p "\\.json\\.tftpl\\'"  name) (json-ts-mode))  ;; built-in on Emacs 29+
     ((string-match-p "\\.sh\\.tftpl\\'"    name) (sh-mode))
     ((string-match-p "\\.rb\\.tftpl\\'"    name) (ruby-mode))
     ((string-match-p "\\.py\\.tftpl\\'"    name) (python-mode))
     ((string-match-p "\\.go\\.tftpl\\'"    name) (go-mode))
     ((string-match-p "\\.nu\\.tftpl\\'"    name) (nushell-mode))
     (t (fundamental-mode)))))

(add-to-list 'auto-mode-alist '("\\.tftpl\\'" . my/tftpl-mode))

;;; ============================================================
;;; 7. LSP
;;;
;;; Each language hooks BOTH the bare mode and its -ts-mode twin.
;;; treesit-auto silently remaps e.g. ruby-mode → ruby-ts-mode
;;; when a grammar is present; without the twin hook, LSP never fires.
;;; ============================================================

(use-package lsp-mode
  :hook ((terraform-mode    . lsp-deferred)   ;; terraform-ls
         (terraform-ts-mode . lsp-deferred)
         (ruby-mode         . lsp-deferred)   ;; ruby-lsp
         (ruby-ts-mode      . lsp-deferred)
         (go-mode           . lsp-deferred)   ;; gopls
         (go-ts-mode        . lsp-deferred)
         (python-mode       . lsp-deferred)   ;; pyright (via lsp-pyright below)
         (python-ts-mode    . lsp-deferred)
         (powershell-mode   . lsp-deferred)   ;; PowerShell Editor Services
         (nushell-mode      . lsp-deferred)   ;; nu --lsp (nushell 0.90+)
         (lsp-mode          . lsp-enable-which-key-integration))
  :custom
  (lsp-keymap-prefix          "C-c l")
  (lsp-completion-provider    :none)   ;; hand suggestions to corfu (section 8)
  (lsp-enable-snippet         nil)
  (lsp-idle-delay             0.5)
  (lsp-log-io                 nil)
  (lsp-enable-file-watchers   nil)
  (lsp-restart               'auto-restart))

(use-package lsp-ui
  :after lsp-mode
  :custom
  (lsp-ui-doc-enable                t)
  (lsp-ui-sideline-enable           t)
  (lsp-ui-sideline-show-diagnostics t))

(use-package lsp-pyright
  :after lsp-mode
  :hook ((python-mode    . (lambda () (require 'lsp-pyright) (lsp-deferred)))
         (python-ts-mode . (lambda () (require 'lsp-pyright) (lsp-deferred)))))

;; Nushell LSP client registration
;; Wires `nu --lsp` (built into nushell 0.90+) to nushell-mode buffers.
(with-eval-after-load 'lsp-mode
  (lsp-register-client
   (make-lsp-client
    :new-connection (lsp-stdio-connection '("nu" "--lsp"))
    :major-modes    '(nushell-mode)
    :server-id      'nushell-lsp)))

(use-package treesit-auto
  :custom
  (treesit-auto-install 'prompt)
  :config
  (treesit-auto-add-to-auto-mode-alist 'all)
  (global-treesit-auto-mode))

;;; ============================================================
;;; 8. IDE
;;;
;;; JetBrains habits with Emacs tools. C-c e opens a menu of every
;;; command below, with what it does: the cheat sheet lives in Emacs.
;;; ============================================================

;; --- Finding ---------------------------------------------
;; vertico shows choices as a vertical list, orderless matches words in
;; any order ("grants s3" finds s3_access_grants), marginalia adds a
;; description beside each choice, consult adds previewing searches.

(use-package vertico
  :config (vertico-mode))

(use-package orderless
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles basic partial-completion)))))

(use-package marginalia
  :config (marginalia-mode))

;; consult-git-grep, not consult-ripgrep: git is on every machine already
(use-package consult
  :bind (("C-x b" . consult-buffer)       ; buffers, recent files, bookmarks
         ("M-y"   . consult-yank-pop)     ; kill ring with preview
         ("M-g g" . consult-goto-line)
         ("M-g i" . consult-imenu)        ; jump to a block in this file
         ("M-s l" . consult-line)         ; search this file
         ("M-s g" . consult-git-grep)))   ; search the project

;; --- Completing ------------------------------------------
;; corfu pops up suggestions while I type, in code only (org stays quiet).
;; TAB or RET accepts, C-g dismisses, M-n / M-p move through the list.

(use-package corfu
  :custom
  (corfu-auto        t)     ; appear without a key
  (corfu-auto-delay  0.2)
  (corfu-auto-prefix 2)     ; after two characters
  :hook (prog-mode . corfu-mode))

;; --- Code: usages, rename, structure ---------------------
;; Usages: lsp-ui-peek-find-references. Structure: consult-imenu (jump)
;; or lsp-ui-imenu (a side pane I can drill into). Both come from section 7.
;;
;; Rename: the language server renames every usage when it can (pyright,
;; gopls). terraform-ls 0.39 cannot (no renameProvider in its reply to
;; `initialize'), so there I am asked hit by hit, with query-replace's
;; own keys: y/SPC replace, n/DEL skip, ! all the rest, q quit.

(defun my--rename-files ()
  "Files a rename may touch.
Terraform: the module's own .tf files, since a module is one folder.
Elsewhere: every file in the project."
  (if (string-suffix-p ".tf" (or buffer-file-name ""))
      (directory-files default-directory t "\\.tf\\'")
    (project-files (project-current t))))

(defun my/rename-symbol ()
  "Rename the symbol at point everywhere it is used."
  (interactive)
  (if (and (bound-and-true-p lsp-mode) (lsp-feature? "textDocument/rename"))
      (call-interactively #'lsp-rename)
    (let* ((old (or (thing-at-point 'symbol t) (user-error "No symbol at point")))
           (new (read-string (format "Rename %s to: " old) old)))
      (save-some-buffers)
      (fileloop-initialize-replace
       (concat "\\_<" (regexp-quote old) "\\_>") new (my--rename-files) 'default)
      (fileloop-continue))))

;; --- Git lens --------------------------------------------
;; GitLens habits: diff-hl marks changed lines in the margin, blamer shows
;; who changed this line and when, in grey after it. Code only: autosync
;; commits org files every 5 minutes, so blame there would say only "me".
;; File history is magit-log-buffer-file; full blame is magit-blame.

(use-package diff-hl
  :hook ((prog-mode          . diff-hl-mode)
         (magit-post-refresh . diff-hl-magit-post-refresh)))

(use-package blamer
  :custom
  (blamer-idle-time  0.5)
  (blamer-min-offset 40)   ; keep the note clear of the code
  :hook (prog-mode . blamer-mode))

;; --- Docs ------------------------------------------------
;; devdocs: offline documentation inside Emacs, searched like any list.
;; Which doc sets belong to which mode is data: a new language is a new
;; row. M-x my/devdocs-install-all downloads them once per machine.
;; Terraform registry doc: my/terraform-doc resolves the exact provider version
;; from .terraform.lock.hcl / required_providers and opens the matching doc,
;; or opens module registry pages. Core language / functions fall back to devdocs.

(defvar my/devdocs-by-mode
  '((terraform-mode   "terraform")
    (python-base-mode "python~3.14")
    (go-mode          "go")
    (go-ts-mode       "go")
    (sh-base-mode     "bash")
    (nushell-mode     "nushell")
    (emacs-lisp-mode  "elisp")
    (magit-mode       "git"))
  "Each row: a major mode, then the devdocs slugs to search there.")

(use-package devdocs
  :commands devdocs-lookup)

(defvar devdocs-current-docs)

;; Looks the mode up when I ask, rather than from a mode hook: treesit-auto
;; switches python-mode to python-ts-mode without the hook seeing it.
(defun my/devdocs-lookup ()
  "Search the doc sets for this buffer's mode (`my/devdocs-by-mode'),
starting from the word at point. With no row for this mode, devdocs
asks which sets to search."
  (interactive)
  (let ((devdocs-current-docs
         (or (seq-some (lambda (row) (and (derived-mode-p (car row)) (cdr row)))
                       my/devdocs-by-mode)
             (bound-and-true-p devdocs-current-docs))))
    (devdocs-lookup nil (thing-at-point 'symbol t))))

(defun my/devdocs-install-all ()
  "Download every doc set in `my/devdocs-by-mode' not yet installed.
Safe to run twice: installed sets are skipped (devdocs would re-download)."
  (interactive)
  (require 'devdocs)
  (let ((have (mapcar (lambda (d) (alist-get 'slug d)) (devdocs--installed-docs))))
    (dolist (slug (delete-dups (apply #'append (mapcar #'cdr my/devdocs-by-mode))))
      (unless (member slug have) (devdocs-install slug)))))

;; --- Terraform documentation lookup ----------------------
;; Opens the Terraform registry documentation for resources, data sources,
;; or modules. Respects the locked provider version in .terraform.lock.hcl
;; or required_providers in .tf files, rather than defaulting to latest.
;; Module blocks open the registry module page or local module directory.

(defun my/terraform--clean-version (ver)
  "Extract the numeric version string (e.g. '5.40.0') from a version constraint VER."
  (when (and ver (string-match "\\([0-9]+\\.[0-9]+\\(?:\\.[0-9]+\\)?\\)" ver))
    (match-string 1 ver)))

(defun my/terraform--find-provider-version-in-lock (provider-source dir)
  "Look for PROVIDER-SOURCE's locked version in .terraform.lock.hcl in DIR or its parents."
  (let ((lock-file (locate-dominating-file dir ".terraform.lock.hcl")))
    (when lock-file
      (let ((path (expand-file-name ".terraform.lock.hcl" lock-file)))
        (with-temp-buffer
          (insert-file-contents path)
          (goto-char (point-min))
          (when (re-search-forward
                 (concat "provider[[:blank:]]+\"registry\\.terraform\\.io/"
                         (regexp-quote provider-source)
                         "\"[[:blank:]]*{[^}]*?version[[:blank:]]*=[[:blank:]]*\"\\([^\"]+\\)\"")
                 nil t)
            (match-string 1)))))))

(defun my/terraform--find-provider-version-in-tf (provider dir)
  "Look for PROVIDER's version constraint in required_providers across .tf files in DIR."
  (let ((files (and dir (directory-files dir t "\\.tf\\'")))
        ver)
    (while (and (not ver) files)
      (let ((f (pop files)))
        (with-temp-buffer
          (insert-file-contents f)
          (goto-char (point-min))
          (when (and (re-search-forward "required_providers[[:blank:]]*{" nil t)
                     (re-search-forward (concat "\\_<" (regexp-quote provider) "\\_>[[:blank:]]*=[[:blank:]]*{[^}]*?version[[:blank:]]*=[[:blank:]]*\"\\([^\"]+\\)\"") nil t))
            (setq ver (my/terraform--clean-version (match-string 1)))))))
    ver))

(defun my/terraform--get-provider-version (provider provider-source dir)
  "Resolve the version string for PROVIDER / PROVIDER-SOURCE in DIR, or 'latest'."
  (or (and dir (my/terraform--find-provider-version-in-lock provider-source dir))
      (and dir (my/terraform--find-provider-version-in-tf provider dir))
      "latest"))

(defun my/terraform--provider-source (provider dir)
  "Find provider source (e.g. 'hashicorp/aws') for PROVIDER in DIR."
  (let ((files (and dir (directory-files dir t "\\.tf\\'")))
        source)
    (while (and (not source) files)
      (let ((f (pop files)))
        (with-temp-buffer
          (insert-file-contents f)
          (goto-char (point-min))
          (when (and (re-search-forward "required_providers[[:blank:]]*{" nil t)
                     (re-search-forward (concat "\\_<" (regexp-quote provider) "\\_>[[:blank:]]*=[[:blank:]]*{[^}]*?source[[:blank:]]*=[[:blank:]]*\"\\([^\"]+\\)\"") nil t))
            (setq source (match-string 1))))))
    (or source (format "hashicorp/%s" provider))))

(defun my/terraform--module-at-point ()
  "If point is in or on a module block, return plist with :source and :version."
  (save-excursion
    (let (block-start block-end)
      (save-excursion
        (goto-char (line-end-position))
        (when (re-search-backward "^[[:blank:]]*module[[:blank:]]+\"[^\"]+\"[[:blank:]]*{" nil t)
          (setq block-start (point))
          (condition-case nil
              (save-excursion
                (search-forward "{")
                (backward-char 1)
                (forward-list 1)
                (setq block-end (point)))
            (error nil))))
      (when (and block-start block-end (<= block-start (point)) (<= (point) block-end))
        (let ((block-text (buffer-substring-no-properties block-start block-end))
              source version)
          (when (string-match "source[[:blank:]]*=[[:blank:]]*\"\\([^\"]+\\)\"" block-text)
            (setq source (match-string 1 block-text)))
          (when (string-match "version[[:blank:]]*=[[:blank:]]*\"\\([^\"]+\\)\"" block-text)
            (setq version (my/terraform--clean-version (match-string 1 block-text))))
          (when source
            (list :source source :version (or version "latest"))))))))

(defun my/terraform--resource-at-point ()
  "Return resource info at point: plist with :kind and :resource-type."
  (save-excursion
    (let (kind res-type block-start block-end)
      (save-excursion
        (goto-char (line-end-position))
        (when (re-search-backward "^[[:blank:]]*\\(resource\\|data\\)[[:blank:]]+\"\\([^\"]+\\)\"[[:blank:]]*\"[^\"]+\"[[:blank:]]*{" nil t)
          (setq block-start (point)
                kind (if (string= (match-string 1) "data") "data-sources" "resources")
                res-type (match-string 2))
          (condition-case nil
              (save-excursion
                (search-forward "{")
                (backward-char 1)
                (forward-list 1)
                (setq block-end (point)))
            (error nil))))
      (if (and block-start block-end (<= block-start (point)) (<= (point) block-end))
          (list :kind kind :resource-type res-type)
        (let ((sym (thing-at-point 'symbol t)))
          (when (and sym (string-match "^\\([a-z0-9]+\\)_\\([a-z0-9_]+\\)$" sym))
            (list :kind "resources" :resource-type sym)))))))

(defun my/terraform-doc-target-at-point ()
  "Determine the documentation target for the module, resource, or data source at point.
Returns either (:url . URL) or (:dir . PATH)."
  (let ((dir (or (and buffer-file-name (file-name-directory buffer-file-name))
                 default-directory)))
    (or
     ;; 1. Module block
     (when-let ((mod (my/terraform--module-at-point)))
       (let ((source (plist-get mod :source))
             (ver (plist-get mod :version)))
         (cond
          ;; Registry module (3 slash-separated parts): "terraform-aws-modules/vpc/aws"
          ((string-match "^\\([a-zA-Z0-9-_]+/[a-zA-Z0-9-_]+/[a-zA-Z0-9-_]+\\)\\(?://.*\\)?$" source)
           (let ((base-source (match-string 1 source)))
             (cons :url (format "https://registry.terraform.io/modules/%s/%s" base-source ver))))
          ;; Git repository
          ((string-match "^git::\\(https?://[^.]+\\(?:\\.git\\)?\\)" source)
           (cons :url (match-string 1 source)))
          ;; Local module directory
          ((string-prefix-p "." source)
           (cons :dir (expand-file-name source dir)))
          (t
           (cons :url (format "https://registry.terraform.io/modules/%s/%s" source ver))))))
     ;; 2. Resource or data source block
     (when-let ((res (my/terraform--resource-at-point)))
       (let* ((kind (plist-get res :kind))
              (full-type (plist-get res :resource-type))
              (parts (split-string full-type "_"))
              (provider (car parts))
              (res-name (mapconcat #'identity (cdr parts) "_"))
              (provider-source (my/terraform--provider-source provider dir))
              (ver (my/terraform--get-provider-version provider provider-source dir)))
         (cons :url (format "https://registry.terraform.io/providers/%s/%s/docs/%s/%s"
                            provider-source ver kind res-name)))))))

(defun my/terraform-doc ()
  "Open documentation for the Terraform module, resource, or data source at point.
Opens the exact provider/module version in the registry, or opens local module directory."
  (interactive)
  (let ((target (my/terraform-doc-target-at-point)))
    (cond
     ((eq (car target) :url)
      (message "Opening doc: %s" (cdr target))
      (browse-url (cdr target)))
     ((eq (car target) :dir)
      (if (file-directory-p (cdr target))
          (dired (cdr target))
        (message "Local module directory not found: %s" (cdr target))))
     (t
      ;; Fallback to devdocs lookup for core language / functions
      (call-interactively #'my/devdocs-lookup)))))

(with-eval-after-load 'terraform-mode
  (define-key terraform-mode-map (kbd "C-c C-d C-w") #'my/terraform-doc))

;; --- Code menu: C-c e ------------------------------------
;; One key shows every command above with what it does, so nothing takes
;; longer than a glance to find. transient is built in (magit's menus).

(require 'transient)

(transient-define-prefix my/code-menu ()
  "Every coding command I chose, with what it does: my cheat sheet."
  [["Find"
    ("f" "file in project"          project-find-file)
    ("b" "switch buffer"            consult-buffer)
    ("s" "search project"           consult-git-grep)
    ("l" "search this file"         consult-line)]
   ["Code"
    ("u" "usages of this"           lsp-ui-peek-find-references)
    ("d" "go to definition"         lsp-find-definition)
    ("r" "rename everywhere"        my/rename-symbol)
    ("o" "outline: jump"            consult-imenu)
    ("O" "outline: side pane"       lsp-ui-imenu)
    ("=" "format file"              lsp-format-buffer)]
   ["Git"
    ("g" "status"                   magit-status)
    ("h" "history of this file"     magit-log-buffer-file)
    ("B" "blame this file"          magit-blame-addition)
    ("t" "toggle line notes"        blamer-mode)
    ("n" "next change"              diff-hl-next-hunk)
    ("p" "previous change"          diff-hl-previous-hunk)]
   ["Docs"
    ("k" "docs for this word"       my/devdocs-lookup)
    ("." "hover doc"                lsp-ui-doc-glance)
    ("w" "registry doc"             my/terraform-doc :if-derived terraform-mode)
    ("?" "my coding sheet"          my/reference-code)]])
(global-set-key (kbd "C-c e") #'my/code-menu)

;;; ============================================================
;;; END OF INIT.EL
;;; ============================================================
