;;; gtd-check.el --- Aaron's binder rules, one engine -*- lexical-binding: t; -*-
;;
;; One rule list and one engine. Consumers are views of it:
;;   M-x gtd-check          every broken item, RET jumps to it
;;   init.el dashboard      the flag block (counts per rule)
;;   gtd-check.nu           the same rules in nushell, for autosync's pop-ups
;;
;; The rules describe the flat format (2026-12-20): projects.org is a flat
;; list of projects whose ONE next action lives in tasks.org; someday-maybe
;; holds items, not TODOs; every action carries a legal context.

(defconst gtd-check-contexts
  '("@calls" "@computer" "@email" "@messages" "@errands" "@office" "@home" "@agendas" "@read" "@anywhere")
  "The legal contexts, as in init.el's org-tag-alist.")

(defconst gtd-check-rules
  '((conflict-markers
     :says "A file holds git conflict markers"
     :urgent t)
    (project-with-todo
     :says "projects.org holds a TODO/NEXT/WAITING keyword (actions live in tasks.org)")
    (project-cookie
     :says "projects.org holds a [%] or [/] progress cookie (flat projects have none)")
    (project-structure
     :says "A project's only child heading must be Project Support (flat projects, 2026-12-21)")
    (project-code
     :says "A project has no :CODE: property (P-YYMM-NN)")
    (project-multi-next
     :says "A project has more than one NEXT action in tasks.org (exactly one per project)")
    (someday-todo
     :says "someday-maybe.org holds a TODO item (someday items carry no keyword)")
    (todo-outside-inbox
     :says "A TODO exists outside the in-baskets - clarify it: TODO is a staging state of the in-baskets only")
    (project-without-next
     :says "An active project has no NEXT action in tasks.org")
    (next-without-context
     :says "A NEXT action carries no context tag")
    (illegal-context
     :says "A context tag outside Allen's list is in use"))
  "Each rule: (NAME :says STRING [:urgent t]).")

(defun gtd-check-rule (name &rest props)
  "Rule NAME's property values for PROPS (e.g. :says)."
  (let ((rule (assq name gtd-check-rules)))
    (if (plist-get props :urgent)
        (and rule (plist-get (cdr rule) :urgent))
      (and rule (or (plist-get (cdr rule) (car props)) t)))))

(defun gtd-check--found (dir rule file pos says)
  "One broken instance, as a plist."
  (list :dir dir :rule rule :file file :pos pos
        :says (or says (gtd-check-rule rule :says))))

(defun gtd-check-run (dir)
  "Run every rule against the org files in DIR; return plists of what breaks."
  (let ((found nil)
        (files (and dir (file-directory-p dir)
                    (directory-files dir t "\\.org\\'" t))))
    (dolist (file files)
      (when (file-readable-p file)
        (with-current-buffer (find-file-noselect file)
          (org-with-wide-buffer
           (goto-char (point-min))
           ;; conflict markers
           (while (re-search-forward "^<<<<<<<\\|^=======$\\|^>>>>>>>" nil t)
             (push (gtd-check--found dir 'conflict-markers
                                     buffer-file-name (line-beginning-position) nil)
                   found))
           (goto-char (point-min))
           (cond
            ((string-suffix-p "projects.org" buffer-file-name)
             ;; no todo keywords on any heading
             (while (re-search-forward "^\\*+ \\(?:TODO\\|NEXT\\|WAITING\\)\\b" nil t)
               (push (gtd-check--found dir 'project-with-todo
                                       buffer-file-name (line-beginning-position) nil)
                     found))
             (goto-char (point-min))
             (while (re-search-forward "\\[[0-9]*\\([%/]\\)[0-9]*\\]" nil t)
               (push (gtd-check--found dir 'project-cookie
                                       buffer-file-name (line-beginning-position) nil)
                     found))
             ;; Project Support is the only legal child heading.
             (goto-char (point-min))
             (while (re-search-forward "^\\*\\* " nil t)
               (unless (string= (org-get-heading t t t t) "Project Support")
                 (push (gtd-check--found dir 'project-structure
                                         buffer-file-name (line-beginning-position) nil)
                       found)))
             ;; Every active project carries a :CODE:.
             (goto-char (point-min))
             (while (re-search-forward "^\\* " nil t)
               (unless (or (org-entry-is-done-p)
                           (org-entry-get (point) "CODE"))
                 (push (gtd-check--found dir 'project-code
                                         buffer-file-name (line-beginning-position) nil)
                       found))))
            ((string-suffix-p "someday-maybe.org" buffer-file-name)
             (while (re-search-forward "^\\*+ \\(?:TODO\\|NEXT\\|WAITING\\)\\b" nil t)
               (push (gtd-check--found dir 'someday-todo
                                       buffer-file-name (line-beginning-position) nil)
                     found)))
            ((string-suffix-p "tasks.org" buffer-file-name)
             ;; NEXT without a context tag
             (while (re-search-forward "^\\* NEXT\\b" nil t)
               (let* ((tags (org-get-tags-string))
                      (has-ctx (seq-some
                                (lambda (c) (string-match-p (regexp-quote c) tags))
                                gtd-check-contexts)))
                 (unless has-ctx
                   (push (gtd-check--found dir 'next-without-context
                                           buffer-file-name (line-beginning-position) nil)
                         found))))
             ;; illegal context tags
             (goto-char (point-min))
             (while (re-search-forward ":@\\([a-z]+\\):" nil t)
               (let ((tag (concat "@" (match-string 1))))
                 (unless (member tag gtd-check-contexts)
                   (push (gtd-check--found dir 'illegal-context
                                           buffer-file-name (line-beginning-position) nil)
                         found)))))
            (t
             ;; Every other top-level org file: a TODO heading is illegal.
             ;; TODO is a staging state of the in-baskets only. The in-baskets
             ;; and calendar.org are exempt: there TODO means to-be-processed.
             ;; So is :routine:: a scheduled repeat waits for its date, not
             ;; for clarify.
             (unless (member (file-name-nondirectory buffer-file-name)
                             '("inbox.org" "inbox-mobile.org" "calendar.org"))
               (goto-char (point-min))
               (while (re-search-forward "^\\*+ TODO\\b" nil t)
                 (unless (member "routine" (org-get-tags))
                   (push (gtd-check--found dir 'todo-outside-inbox
                                           buffer-file-name (line-beginning-position) nil)
                         found))))))))))
    ;; project-without-next / project-multi-next: each active project in
    ;; projects.org has its ONE NEXT in tasks.org, joined by :PROJECT_CODE:
    ;; matching the project's :CODE: (fallback: the old :PROJECT: name match).
    (let ((projects-file (expand-file-name "projects.org" dir))
          (tasks-file (expand-file-name "tasks.org" dir)))
      (when (and (file-exists-p projects-file) (file-exists-p tasks-file))
        (with-current-buffer (find-file-noselect projects-file)
          (org-with-wide-buffer
           (goto-char (point-min))
           (while (re-search-forward "^\\* " nil t)
             (unless (org-entry-is-done-p)
               (let* ((project (org-get-heading t t t t))
                      (code (org-entry-get (point) "CODE"))
                      (nexts 0)
                      (matched 0))
                 (with-current-buffer (find-file-noselect tasks-file)
                   (org-with-wide-buffer
                    (goto-char (point-min))
                    (while (re-search-forward "^\\* NEXT\\b" nil t)
                      (setq nexts (1+ nexts))
                      (let ((pc (org-entry-get (point) "PROJECT_CODE" t))
                            (po (org-entry-get (point) "PROJECT" t)))
                        (when (or (and code pc (string= pc code))
                                  (and po (string= po project)))
                          (setq matched (1+ matched)))))))
                 (cond
                  ((= matched 0)
                   (push (gtd-check--found dir 'project-without-next
                                           buffer-file-name (line-beginning-position) nil)
                         found))
                  ((> matched 1)
                   (push (gtd-check--found dir 'project-multi-next
                                           buffer-file-name (line-beginning-position) nil)
                         found))))))))))
    (nreverse found)))

(defun gtd-check-summary (found)
  "FOUND items grouped per rule, as ((rule . count) ...), in rule order."
  (let (summary)
    (dolist (f found)
      (let* ((rule (plist-get f :rule))
             (cell (assq rule summary)))
        (if cell (setcdr cell (1+ (cdr cell)))
          (push (cons rule 1) summary))))
    (nreverse summary)))

(defvar gtd-check-directories-function nil
  "Function returning the org directories to check; nil means org-directory.")

;;;###autoload
(defun gtd-check ()
  "List every item breaking a binder rule; RET jumps to it."
  (interactive)
  (let ((found (mapcan #'gtd-check-run
                       (funcall (or gtd-check-directories-function
                                    (lambda () (list org-directory)))))))
    (if (not found)
        (message "Every binder rule holds.")
      (with-current-buffer (get-buffer-create "*GTD checks*")
        (let ((inhibit-read-only t))
          (erase-buffer)
          (dolist (f found)
            (let ((map (make-sparse-keymap)))
              (define-key map [mouse-1]
                          `(lambda () (interactive)
                             (find-file ,(plist-get f :file))
                             (goto-char ,(plist-get f :pos))))
              (insert (propertize
                       (format "%s:%d  %s\n"
                               (file-name-nondirectory (plist-get f :file))
                               (line-number-at-pos (plist-get f :pos))
                               (plist-get f :says))
                       'keymap map))))
          (goto-char (point-min)))
        (special-mode)
        (pop-to-buffer "*GTD checks*")
        (message "%d items break a binder rule." (length found))))))

(provide 'gtd-check)
;;; gtd-check.el ends here
