;;; test-agnostic-llm.el --- Tests for agnostic-llm -*- lexical-binding: t; -*-

(require 'ert)
(require 'agnostic-llm)

;; ---------------------------------------------------------------------------
;; agnostic-llm--project-root
;; ---------------------------------------------------------------------------

(ert-deftest test-project-root-falls-back-to-dir ()
  "When no marker files exist, return the directory itself."
  (let ((dir (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (let ((default-directory (file-name-as-directory dir))
              (agnostic-llm-project-root-markers '(".marker-that-does-not-exist")))
          (should (equal (agnostic-llm--project-root) (file-name-as-directory dir))))
      (delete-directory dir t))))

(ert-deftest test-project-root-finds-git ()
  "Should find root containing .git directory."
  (let ((dir (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (progn
          (make-directory (expand-file-name ".git" dir))
          (let ((sub (expand-file-name "src/" dir)))
            (make-directory sub t)
            (let ((default-directory sub))
              (should (equal (agnostic-llm--project-root) (file-name-as-directory dir))))))
      (delete-directory dir t))))

(ert-deftest test-project-root-honors-override ()
  "A buffer-local `agnostic-llm--root-override' wins over marker search.
Even with a .git ancestor, the pinned directory is returned verbatim so a
session keeps its persistence anchored to the directory it launched in."
  (let ((dir (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (progn
          (make-directory (expand-file-name ".git" dir))
          (let ((sub (expand-file-name "src/deep/" dir)))
            (make-directory sub t)
            (with-temp-buffer
              (setq-local agnostic-llm--root-override sub)
              ;; default-directory is the git root; the override must still win.
              (let ((default-directory dir))
                (should (equal (agnostic-llm--project-root)
                               (file-name-as-directory (expand-file-name sub))))))))
      (delete-directory dir t))))

;; ---------------------------------------------------------------------------
;; agnostic-llm--write-context-file
;; ---------------------------------------------------------------------------

(ert-deftest test-write-context-file ()
  "Should write text to a temp file and return its path."
  (let ((file (agnostic-llm--write-context-file "hello world")))
    (unwind-protect
        (progn
          (should (file-exists-p file))
          (should (equal "hello world"
                         (with-temp-buffer
                           (insert-file-contents file)
                           (buffer-string)))))
      (ignore-errors (delete-file file)))))

;; ---------------------------------------------------------------------------
;; agnostic-llm--diff-added-lines
;; ---------------------------------------------------------------------------

(ert-deftest test-diff-added-lines-no-change ()
  "No changes should return empty list."
  (should (null (agnostic-llm--diff-added-lines "foo\nbar\n" "foo\nbar\n"))))

(ert-deftest test-diff-added-lines-detects-additions ()
  "Should detect added lines."
  (let ((lines (agnostic-llm--diff-added-lines "a\nb\n" "a\nx\nb\n")))
    (should (equal '(2) lines))))

(ert-deftest test-diff-added-lines-handles-multiple-hunks ()
  "Report new line numbers across separate additions and replacements."
  (should (equal '(2 5)
                 (agnostic-llm--diff-added-lines
                  "a\nb\nc\nd\n" "a\nx\nb\nc\ny\nd\n")))
  (should (equal '(2)
                 (agnostic-llm--diff-added-lines
                  "a\nb\nc\n" "a\nx\nc\n"))))

;; ---------------------------------------------------------------------------
;; Model / effort resolution
;; ---------------------------------------------------------------------------

(defconst test-agnostic-llm--models
  '(("claude-fable-5"   . (:efforts ("default" "low" "medium" "high" "max" "ultracode")))
    ("claude-sonnet-5"  . (:efforts ("default" "low" "medium" "high" "max" "ultracode")))
    ("claude-opus-5"    . (:efforts ("default" "low" "medium" "high" "max" "ultracode")))
    ("claude-opus-4-8"  . (:efforts ("default" "low" "medium" "high" "max" "ultracode")))
    ("claude-opus-4-7"  . (:efforts ("default" "low" "medium" "high" "max")))
    ("claude-opus-4-6"  . (:efforts ("default" "low" "medium" "high" "max")))
    ("claude-sonnet-4-6" . (:efforts ("default" "low" "medium" "high" "max")))
    ("claude-haiku-4-5" . (:efforts ("default" "low" "medium" "high" "max"))))
  "Fixture table for model-version and effort resolution.
Every entry declares its own `:efforts'; there is no fallback.")

(defmacro test-agnostic-llm--with-models (models &rest body)
  "Evaluate BODY with the active provider's catalog bound to MODELS.
Installs a throwaway provider carrying MODELS and the \"claude-\" model
prefix, so model/effort resolution reads MODELS instead of the shipped
default."
  (declare (indent 1))
  `(let ((agnostic-llm-provider 'test)
         (agnostic-llm-providers
          (list (cons 'test (list :model-prefix "claude-" :models ,models)))))
     ,@body))

(ert-deftest test-model-split-alias ()
  "A bare alias splits to (FAMILY ()) with no version."
  (should (equal (agnostic-llm--model-split "opus") '("opus" ()))))

(ert-deftest test-model-split-versioned ()
  "A full name splits into family and its version integers."
  (should (equal (agnostic-llm--model-split "claude-opus-4-8") '("opus" (4 8)))))

(ert-deftest test-model-split-date-suffix ()
  "A trailing date component is ignored when splitting.
The date drops for both two-integer versions (haiku-4-5) and
single-integer ones (sonnet-5), where it must not be mistaken for a
minor version."
  (should (equal (agnostic-llm--model-split "claude-haiku-4-5-20251001")
                 '("haiku" (4 5))))
  (should (equal (agnostic-llm--model-split "claude-sonnet-5-20260301")
                 '("sonnet" (5)))))

(ert-deftest test-effort-exact-name-has-ultracode ()
  "An exact name with declared efforts offers `ultracode'."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (should (member "ultracode"
                    (agnostic-llm-effort-choices-for-model "claude-opus-4-8")))))

(ert-deftest test-effort-per-model-explicit ()
  "A model returns its own declared efforts; a non-ultracode model omits it."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (let ((choices (agnostic-llm-effort-choices-for-model "claude-opus-4-6")))
      (should-not (member "ultracode" choices))
      (should (equal choices '("default" "low" "medium" "high" "max"))))))

(ert-deftest test-effort-bare-alias-newest ()
  "A bare alias resolves to the newest version in its family."
  (test-agnostic-llm--with-models
      '(("claude-opus-5" . (:efforts ("new")))
        ("claude-opus-4-8" . (:efforts ("old"))))
    (should (equal (agnostic-llm-effort-choices-for-model "opus") '("new")))))

(ert-deftest test-effort-bare-alias-lower-versions-explicit ()
  "A bare alias resolves to its family's newest entry and its declared efforts."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (should (equal (agnostic-llm-effort-choices-for-model "haiku")
                   '("default" "low" "medium" "high" "max")))))

(ert-deftest test-effort-date-suffix-resolves ()
  "A date-suffixed id resolves to its base entry and its declared efforts."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (should (equal (agnostic-llm-effort-choices-for-model
                    "claude-haiku-4-5-20251001")
                   '("default" "low" "medium" "high" "max")))))

(ert-deftest test-effort-date-suffix-single-integer-version ()
  "A dated snapshot of a single-integer-version model keeps its efforts.
The date must not be read as a minor version, else \"claude-sonnet-5-20260301\"
would fail to match \"claude-sonnet-5\" and silently lose \"ultracode\"."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (should (member "ultracode"
                    (agnostic-llm-effort-choices-for-model
                     "claude-sonnet-5-20260301")))))

(ert-deftest test-effort-nil-model-is-first-entry ()
  "Nil model resolves to the first table entry."
  (test-agnostic-llm--with-models
      '(("claude-first-1" . (:efforts ("first")))
        ("claude-second-2" . (:efforts ("second"))))
    (should (equal (agnostic-llm-effort-choices-for-model nil) '("first")))))

(ert-deftest test-effort-unknown-model-nil ()
  "An unknown model has no declared efforts, so lookup returns nil."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (should-not (agnostic-llm-effort-choices-for-model "claude-mystery-9"))))

(ert-deftest test-effort-entry-without-efforts-nil ()
  "A known entry that declares no `:efforts' yields nil; there is no fallback."
  (test-agnostic-llm--with-models '(("claude-bare-1"))
    (should-not (agnostic-llm-effort-choices-for-model "claude-bare-1"))))

(ert-deftest test-model-choices-order ()
  "Model choices append the Gemini web route after the provider catalog."
  (test-agnostic-llm--with-models test-agnostic-llm--models
    (should (equal (agnostic-llm-model-choices)
                   '("test-claude-fable-5" "test-claude-sonnet-5" "test-claude-opus-5"
                     "test-claude-opus-4-8" "test-claude-opus-4-7" "test-claude-opus-4-6"
                     "test-claude-sonnet-4-6" "test-claude-haiku-4-5" "gemini-web")))))

(ert-deftest test-model-picker-resolves-provider-without-changing-default ()
  "Menu labels and qualified custom names retain their native CLI IDs."
  (let ((agnostic-llm-provider 'claude)
        (agnostic-llm-providers
         '((claude :models (("claude-sonnet-5")))
           (codex :models (("gpt-6-sol" :efforts ("high"))))))
        selection)
    (should (equal (agnostic-llm-model-choices)
                   '("claude-sonnet-5" "codex-gpt-6-sol" "gemini-web")))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt choices _predicate require-match &rest _)
                 (should-not require-match)
                 (should (member "gemini-web" choices))
                 selection)))
      (setq selection "codex-gpt-6-sol")
      (should (equal (agnostic-llm--read-model "Model: " nil nil) selection))
      (should (equal (agnostic-llm--model-selection selection)
                     '(codex . "gpt-6-sol")))
      (should (equal (agnostic-llm-effort-choices-for-model selection)
                     '("high")))
      (setq selection "codex/gpt-private")
      (should (equal (agnostic-llm--model-selection
                      (agnostic-llm--read-model "Model: " nil nil))
                     '(codex . "gpt-private")))
      (should-error (agnostic-llm--model-selection "codex/") :type 'user-error)
      (should (eq agnostic-llm-provider 'claude)))))

;; ---------------------------------------------------------------------------
;; Provider abstraction
;; ---------------------------------------------------------------------------

(defmacro test-agnostic-llm--with-provider (plist &rest body)
  "Evaluate BODY with a throwaway active provider carrying PLIST."
  (declare (indent 1))
  `(let ((agnostic-llm-provider 'test)
         (agnostic-llm-providers (list (cons 'test ,plist))))
     ,@body))

(ert-deftest test-default-provider-is-claude ()
  "The shipped default provider drives the claude CLI."
  (should (eq agnostic-llm-provider 'claude))
  (should (equal (agnostic-llm--provider-get :executable) "claude")))

(ert-deftest test-gemini-web-provider-uses-bridge-cli ()
  "Gemini web sessions and bubbles call the companion CLI."
  (let ((agnostic-llm-provider 'gemini-web)
        (agnostic-llm-model nil)
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil)
        (agnostic-llm--bubble-session-id "chat-1"))
    (should (equal (agnostic-llm--session-shell-command default-directory)
                   "gemini-web"))
    (should (equal (agnostic-llm--bubble-command "hello")
                   '("gemini-web" "--session-id" "chat-1" "--print" "hello")))
    (should (string-match-p
             "--initial-prompt"
             (agnostic-llm--session-shell-command
              default-directory nil nil "research" "Act as researcher")))))

(ert-deftest test-gemini-web-works-with-older-saved-provider-registry ()
  "The new model route works when saved provider settings predate it."
  (let ((agnostic-llm-provider 'gemini-web)
        (agnostic-llm-providers '((claude :executable "claude"))))
    (should (equal (agnostic-llm--provider-get :executable) "gemini-web"))))

(ert-deftest test-gemini-web-model-routes-menu-actions ()
  "Choosing Gemini web with -m routes sessions and bubbles to its CLI."
  (let ((agnostic-llm-provider 'claude)
        (agnostic-llm-model nil)
        (current-prefix-arg nil)
        launches)
    (cl-letf (((symbol-function 'transient-args)
               (lambda (&rest _) '("--model=gemini-web" "--inline")))
              ((symbol-function 'transient-scope)
               (lambda (&rest _) nil))
              ((symbol-function 'agnostic-llm)
               (lambda (&rest _)
                 (push (list agnostic-llm-provider agnostic-llm-model) launches)))
              ((symbol-function 'agnostic-llm-prompt-bubble)
               (lambda ()
                 (push (list agnostic-llm-provider agnostic-llm-model) launches))))
      (agnostic-llm--menu-open-session)
      (agnostic-llm--menu-prompt)
      (should (equal launches
                     '((gemini-web "gemini-web")
                       (gemini-web "gemini-web")))))))

(ert-deftest test-gemini-web-model-survives-prompt-buffer ()
  "A regular prompt keeps the chosen Gemini route until it is sent."
  (let ((agnostic-llm-provider 'claude)
        (agnostic-llm-model nil)
        sent)
    (cl-letf (((symbol-function 'transient-args)
               (lambda (&rest _) '("--model=gemini-web")))
              ((symbol-function 'transient-scope)
               (lambda (&rest _) nil))
              ((symbol-function 'pop-to-buffer) #'ignore)
              ((symbol-function 'agnostic-llm--send-prompt)
               (lambda (&rest _)
                 (setq sent (list agnostic-llm-provider agnostic-llm-model)))))
      (agnostic-llm--menu-prompt)
      (with-current-buffer "*agnostic-llm-prompt*"
        (insert "hello")
        (agnostic-llm-prompt-send))
      (should (equal sent '(gemini-web "gemini-web"))))))

(ert-deftest test-gemini-web-default-model-routes-direct-session ()
  "A saved Gemini web model selects the companion CLI on direct launch."
  (let ((agnostic-llm-provider 'claude)
        (agnostic-llm-model "gemini-web")
        (current-prefix-arg nil)
        command)
    (cl-letf (((symbol-function 'agnostic-llm--open-vterm)
               (lambda (_name launch &rest _) (setq command launch))))
      (agnostic-llm)
      (should (equal command "gemini-web")))))

(ert-deftest test-gemini-web-bubble-has-a-session-from-antigravity ()
  "Model routing gives a Gemini bubble its own session ID."
  (let ((agnostic-llm-provider 'antigravity)
        (agnostic-llm-model "gemini-web"))
    (cl-letf (((symbol-function 'pop-to-buffer) #'ignore))
      (agnostic-llm-prompt '(4))
      (let ((buffer (get-buffer "*agnostic-llm-bubble*")))
        (unwind-protect
            (with-current-buffer buffer
              (should (eq agnostic-llm--bubble-provider 'gemini-web))
              (should (stringp agnostic-llm--bubble-session-id)))
          (kill-buffer buffer))))))

(ert-deftest test-provider-get-reads-active-entry ()
  "`agnostic-llm--provider-get' reads a field from the active provider."
  (test-agnostic-llm--with-provider '(:executable "codex" :print-flag "-q")
    (should (equal (agnostic-llm--provider-get :executable) "codex"))
    (should (equal (agnostic-llm--provider-get :print-flag) "-q"))))

(ert-deftest test-provider-option-vocabulary-derives-native-argv ()
  "Semantic transient options derive each provider's native argv."
  (let ((agnostic-llm-provider 'claude))
    (should (equal (agnostic-llm--provider-options-args "opus" "high" t)
                   '("--model" "opus" "--effort" "high"
                     "--dangerously-skip-permissions"))))
  (let ((agnostic-llm-provider 'codex))
    (should (equal (agnostic-llm--provider-options-args
                    "gpt-5.6-terra" "high" t)
                   '("--model" "gpt-5.6-terra"
                     "-c" "model_reasoning_effort=high" "--yolo")))))

(ert-deftest test-transient-vocabulary-parses-all-options ()
  "All transient arguments are parsed through the semantic UI vocabulary."
  (cl-letf (((symbol-function 'transient-args)
             (lambda (_prefix)
               '("--btw" "-c" "--dangerously-skip-permissions"
                 "--model=gpt-6-astra" "--effort=medium"
                 "--session-name=worker"))))
    (should (agnostic-llm--menu-switch-p 'btw))
    (should (agnostic-llm--menu-use-cwd-p))
    (should (agnostic-llm--menu-dangerous-p))
    (should (equal (agnostic-llm--menu-option-value 'model) "gpt-6-astra"))
    (should (equal (agnostic-llm--menu-option-value 'effort) "medium"))
    (should (equal (agnostic-llm--menu-option-value 'session-name) "worker"))))

(ert-deftest test-transient-model-and-effort-labels-show-selected-values ()
  "Model and effort labels reflect live menu overrides and defaults."
  (let ((agnostic-llm-model "saved-model")
        (agnostic-llm-effort "low")
        (arguments '("--model=gpt-6-astra" "--effort=high")))
    (cl-letf (((symbol-function 'transient-get-value)
               (lambda () arguments)))
      (should (equal (agnostic-llm--menu-model-description)
                     "Model [gpt-6-astra]"))
      (should (equal (agnostic-llm--menu-effort-description)
                     "Effort [high]"))
      (setq arguments '("--model=default" "--effort=default"))
      (should (equal (agnostic-llm--menu-model-description)
                     "Model [saved-model]"))
      (should (equal (agnostic-llm--menu-effort-description)
                     "Effort [low]"))
      (setq agnostic-llm-model nil
            agnostic-llm-effort nil)
      (should (equal (agnostic-llm--menu-model-description)
                     "Model [default]"))
      (should (equal (agnostic-llm--menu-effort-description)
                     "Effort [default]")))))

(ert-deftest test-codex-profile-effort-choices ()
  "Offer efforts for the session model, ignoring a saved model with a profile."
  (let* ((agnostic-llm-provider 'codex)
         (agnostic-llm-providers
          '((codex :models (("first" :efforts ("high"))
                            ("saved" :efforts ("low"))
                            ("chosen" :efforts ("medium"))))))
         (agnostic-llm-model "saved")
         (option (get 'agnostic-llm--menu-effort-option 'transient--suffix))
         (choices (oref option choices))
         arguments)
    (cl-letf (((symbol-function 'transient-get-value) (lambda () arguments))
              ((symbol-function 'transient-args) (lambda (_) arguments)))
      (should (equal (funcall choices) '("low")))
      (setq arguments '("--profile=work" "--model=chosen"))
      (should (equal (funcall choices) '("medium")))
      (dolist (profile '("--profile=work" "--profile=default"))
        (setq arguments (list profile))
        (should (equal (funcall choices) '("high")))))))

(ert-deftest test-codex-profile-menu-labels ()
  "Display explicit overrides and hide saved defaults for profile launches."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-model "saved-model")
        (agnostic-llm-effort "low")
        (arguments '("--profile=work" "--model=chosen" "--effort=high")))
    (cl-letf (((symbol-function 'transient-get-value) (lambda () arguments)))
      (should (equal (agnostic-llm--menu-model-description) "Model [chosen]"))
      (should (equal (agnostic-llm--menu-effort-description) "Effort [high]"))
      (dolist (profile '("--profile=work" "--profile=default"))
        (setq arguments (list profile))
        (should (equal (list (agnostic-llm--menu-model-description)
                             (agnostic-llm--menu-effort-description))
                       '("Model [default]" "Effort [default]")))))))

(ert-deftest test-transient-header-shows-live-session-name ()
  "The pinned buffer name reflects the live session-name infix."
  (let (arguments)
    (cl-letf (((symbol-function 'transient-scope)
               (lambda () '(:label "org-glance")))
              ((symbol-function 'transient-get-value)
               (lambda () arguments)))
      (should (equal (substring-no-properties (agnostic-llm--menu-header))
                     "Session override → buffer=*llm:org-glance*"))
      (setq arguments '("--session-name=Worker One"))
      (should (equal (substring-no-properties (agnostic-llm--menu-header))
                     "Session override → buffer=*llm:org-glance-worker-one*"))
      (setq arguments nil)
      (should (equal (substring-no-properties (agnostic-llm--menu-header))
                     "Session override → buffer=*llm:org-glance*")))))

(ert-deftest test-transient-infixes-use-canonical-vocabulary ()
  "The menu's infixes are generated from its canonical vocabulary."
  (dolist (pair '((btw . agnostic-llm--menu-btw-option)
                  (cwd . agnostic-llm--menu-cwd-option)
                  (dangerous . agnostic-llm--menu-dangerous-option)
                  (inline . agnostic-llm--menu-inline-option)
                  (model . agnostic-llm--menu-model-option)
                  (profile . agnostic-llm--menu-profile-option)
                  (effort . agnostic-llm--menu-effort-option)
                  (session-name . agnostic-llm--menu-session-name-option)))
    (should
     (equal (slot-value (get (cdr pair) 'transient--suffix) 'argument)
            (agnostic-llm--transient-option (car pair))))))

(ert-deftest test-provider-unknown-signals ()
  "An unknown active provider signals an error."
  (let ((agnostic-llm-provider 'nope)
        (agnostic-llm-providers nil))
    (should-error (agnostic-llm--provider))))

(ert-deftest test-bubble-command-uses-provider-flags ()
  "The bubble argv is built from the provider's executable and flags."
  (test-agnostic-llm--with-provider
      (list :executable "codex" :session-id-flag "--sid"
            :option-vocabulary '((model "--model" "%s")
                                 (dangerous "--yolo"))
            :print-flag "-q")
    (let ((agnostic-llm--bubble-session-id "ABC")
          (agnostic-llm--bubble-model nil)
          (agnostic-llm--bubble-dangerous nil)
          (agnostic-llm-bubble-prompt-prefix ""))
      (should (equal (agnostic-llm--bubble-command "hi")
                     '("codex" "--sid" "ABC" "-q" "hi"))))))

(ert-deftest test-session-shell-command-uses-provider-executable ()
  "Session commands continue existing sessions unless requested fresh."
  (let ((dir (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (test-agnostic-llm--with-provider
            (list :executable "codex" :continue-flag "-c"
                  :option-vocabulary '((model "--model" "%s")
                                       (effort "--effort" "%s")
                                       (dangerous "--yolo"))
                  :session-dir (file-name-as-directory dir)
                  :session-file-regexp "\\.jsonl\\'")
          (let ((default-directory (file-name-as-directory dir))
                (agnostic-llm-model nil)
                (agnostic-llm-effort nil)
                (agnostic-llm-dangerously-skip-permissions nil))
            (let ((session-dir (agnostic-llm--session-dir dir)))
              (make-directory session-dir t)
              (with-temp-file (expand-file-name "session.jsonl" session-dir)))
            (should (equal (agnostic-llm--session-shell-command dir) "codex -c"))
            (should (equal (agnostic-llm--session-shell-command dir t) "codex"))
            (let ((agnostic-llm-model "m")
                  (agnostic-llm-dangerously-skip-permissions t))
              (should (equal (agnostic-llm--session-shell-command dir)
                             "codex -c --model m --yolo")))))
      (delete-directory dir t))))

(ert-deftest test-claude-named-session-command-creates-with-role-context ()
  "A fresh Claude session receives its native name and role introduction."
  (let ((agnostic-llm-provider 'claude)
        (agnostic-llm-model nil)
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil))
    (should
     (equal (agnostic-llm--session-shell-command
             "/project" nil nil "org-glance-worker"
             "This session is named worker.")
            "claude --name org-glance-worker This\\ session\\ is\\ named\\ worker\."))))

(ert-deftest test-fresh-named-session-does-not-continue-unnamed-session ()
  "A new name wins over an existing unnamed transcript in the same root."
  (let ((store (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (test-agnostic-llm--with-provider
            (list :executable "claude" :continue-flag "-c"
                  :session-name-flag "--name"
                  :session-dir (file-name-as-directory store)
                  :session-file-regexp "\\.jsonl\\'")
          (let ((agnostic-llm-model nil)
                (agnostic-llm-effort nil)
                (agnostic-llm-dangerously-skip-permissions nil)
                (dir (agnostic-llm--session-dir "/project")))
            (make-directory dir t)
            (with-temp-file (expand-file-name "unnamed.jsonl" dir))
            (should (equal
                     (agnostic-llm--session-shell-command
                      "/project" nil nil "project--worker" "role")
                     "claude --name project--worker role"))))
      (delete-directory store t))))

(ert-deftest test-claude-named-session-finds-custom-title ()
  "Claude's newest matching custom title resolves to its transcript id."
  (let ((store (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (test-agnostic-llm--with-provider
            (list :session-dir (file-name-as-directory store))
          (let ((dir (agnostic-llm--session-dir "/project")))
            (make-directory dir t)
            (with-temp-file (expand-file-name "session-id.jsonl" dir)
              (insert "{\"type\":\"custom-title\",\"customTitle\":\"org-glance-worker\"}\n"))
            (should (equal "session-id"
                           (agnostic-llm--claude-named-session
                            "/project" "org-glance-worker")))))
      (delete-directory store t))))

(ert-deftest test-codex-named-session-finds-index-entry ()
  "Codex resolves a name to the matching project rollout id."
  (let ((home (make-temp-file "agnostic-llm-test-" t)))
    (unwind-protect
        (let ((sessions (expand-file-name "sessions/" home))
              (project (expand-file-name "project/" home)))
          (make-directory sessions)
          (make-directory project)
          (with-temp-file (expand-file-name "session_index.jsonl" home)
            (insert "{\"id\":\"new\",\"thread_name\":\"worker\"}\n"))
          (with-temp-file (expand-file-name "rollout-new.jsonl" sessions)
            (insert (format "{\"type\":\"session_meta\",\"payload\":{\"id\":\"new\",\"cwd\":%S,\"originator\":\"codex-tui\"}}\n"
                            (directory-file-name project))))
          (test-agnostic-llm--with-provider
              (list :session-dir sessions
                    :session-file-regexp "rollout-.*\\.jsonl\\'")
            (should (equal "new"
                           (agnostic-llm--codex-named-session
                            project "worker")))))
      (delete-directory home t))))

(ert-deftest test-session-name-slug-normalizes-buffer-component ()
  "Session role names become stable lowercase buffer-name components."
  (should (equal "review-worker-2"
                 (agnostic-llm--session-name-slug " Review / Worker 2 "))))

(ert-deftest test-named-session-builds-independent-buffer-and-provider-identity ()
  "A role name drives buffer identity, provider identity, and first input."
  (let ((agnostic-llm-provider 'codex)
        (current-prefix-arg nil)
        opened command-args)
    (cl-letf (((symbol-function 'agnostic-llm--named-session)
               (lambda (_root _name) nil))
              ((symbol-function 'agnostic-llm--provider-get)
               (lambda (key) (when (eq key :session-rename-command)
                               "/rename %s")))
              ((symbol-function 'agnostic-llm--session-shell-command)
               (lambda (&rest args) (setq command-args args) "codex"))
              ((symbol-function 'agnostic-llm--open-vterm)
               (lambda (&rest args) (setq opened args))))
      (agnostic-llm "/project/" "org-glance" "Worker"))
    (should (equal (car opened) "*llm:org-glance-worker*"))
    (should (equal (nth 3 command-args) "org-glance--worker"))
    (should (equal (nth 4 opened) "org-glance--worker"))
    (should (equal (nth 5 opened)
                   '("/rename org-glance--worker"
                     "This session is named worker. Treat that name as your role in this project.")))))

(ert-deftest test-named-session-resumes-provider-id-without-reintroduction ()
  "A recorded named session resumes exactly and receives no startup input."
  (let ((agnostic-llm-provider 'codex)
        (current-prefix-arg nil)
        opened command-args)
    (cl-letf (((symbol-function 'agnostic-llm--named-session)
               (lambda (_root name)
                 (and (equal name "org-glance--worker") "thread-id")))
              ((symbol-function 'agnostic-llm--provider-get) (lambda (_key) nil))
              ((symbol-function 'agnostic-llm--session-shell-command)
               (lambda (&rest args) (setq command-args args) "codex resume thread-id"))
              ((symbol-function 'agnostic-llm--open-vterm)
               (lambda (&rest args) (setq opened args))))
      (agnostic-llm "/project/" "org-glance" "worker"))
    (should (equal (nth 2 command-args) "thread-id"))
    (should-not (nth 3 command-args))
    (should-not (nth 5 opened))))

(ert-deftest fresh-named-session-introduces-role-with-existing-record ()
  "A forced fresh launch introduces the role even when its name already exists."
  (dolist (provider '(claude codex))
    (let ((agnostic-llm-provider provider)
          (agnostic-llm-model nil)
          (agnostic-llm-effort nil)
          (agnostic-llm-dangerously-skip-permissions nil)
          (current-prefix-arg '(16))
          opened)
      (cl-letf (((symbol-function 'agnostic-llm--named-session)
                 (lambda (_root _name) "existing-id"))
                ((symbol-function 'agnostic-llm--open-vterm)
                 (lambda (&rest args) (setq opened args))))
        (agnostic-llm default-directory "project" "Worker"))
      (should-not (string-match-p "existing-id" (nth 1 opened)))
      (let ((expected (agnostic-llm--session-introduction "worker")))
        (pcase provider
          ('claude (should (member expected (split-string-shell-command (nth 1 opened)))))
          ('codex (should (member expected (nth 5 opened)))))))))

(ert-deftest test-shell-argv-execs-through-user-shell ()
  "The CLI command is exec'd through `agnostic-llm-shell' with its args."
  (let ((agnostic-llm-shell "/bin/zsh")
        (agnostic-llm-shell-args '("-l" "-i" "-c")))
    (should (equal (agnostic-llm--shell-argv "codex -c")
                   '("/bin/zsh" "-l" "-i" "-c" "exec codex -c")))
    (should (equal (agnostic-llm--shell-wrap "codex -c")
                   "/bin/zsh -l -i -c exec\\ codex\\ -c"))))

(ert-deftest test-shell-argv-nil-shell-runs-plain ()
  "With `agnostic-llm-shell' nil the command runs under plain `sh -c'."
  (let ((agnostic-llm-shell nil))
    (should (equal (agnostic-llm--shell-argv "codex") '("sh" "-c" "codex")))))

(ert-deftest test-session-dir-encodes-under-provider-root ()
  "`agnostic-llm--session-dir' encodes the project dir under `:session-dir'."
  (test-agnostic-llm--with-provider '(:session-dir "/store/")
    (should (equal (agnostic-llm--session-dir "/home/u/proj")
                   (expand-file-name "-home-u-proj" "/store/")))))

(ert-deftest test-codex-provider-is-shipped ()
  "Codex is a built-in provider with its native executable and models."
  (let ((agnostic-llm-provider 'codex))
    (should (equal (agnostic-llm--provider-get :executable) "codex"))
    (should (member "codex-gpt-6-astra" (agnostic-llm-model-choices)))
    (should (member "xhigh"
                    (agnostic-llm-effort-choices-for-model "gpt-5.6-terra")))))

(ert-deftest test-codex-session-command-native-flags ()
  "Codex session commands use resume and model-reasoning config syntax."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-model "gpt-5.6-terra")
        (agnostic-llm-effort "high")
        (agnostic-llm-dangerously-skip-permissions t))
    (should
     (equal (agnostic-llm--session-shell-command "/project" t)
            "codex --model gpt-5.6-terra -c model_reasoning_effort\\=high --yolo"))
    (should
     (equal (agnostic-llm--session-shell-command "/project" nil "session-id")
            "codex resume session-id --model gpt-5.6-terra -c model_reasoning_effort\\=high --yolo"))))

(ert-deftest test-codex-new-name-does-not-resume-last-session ()
  "A fresh Codex name starts independently before its rename command."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-model nil)
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil))
    (cl-letf (((symbol-function 'agnostic-llm--codex-session-file)
               (lambda (&rest _) "/recorded.jsonl")))
      (should (equal (agnostic-llm--session-shell-command
                      "/project" nil nil "project--worker" "role")
                     "codex")))))

(ert-deftest test-menu-model-selection-refreshes-available-options ()
  "Choosing a model rebuilds the open menu and preserves its other options."
  (let ((transient-show-menu t)
        (agnostic-llm-model nil))
    (save-window-excursion
      (with-temp-buffer
        (switch-to-buffer (current-buffer))
        (setq-local agnostic-llm-provider 'claude)
        (cl-labels ((profile-visible-p ()
                      (with-current-buffer transient--buffer
                        (string-match-p "Codex profile for a new session"
                                        (buffer-string)))))
          (cl-letf (((symbol-function 'completing-read)
                     (lambda (_prompt collection _predicate require-match &rest _)
                       (should-not require-match)
                       (should (member "codex-gpt-6-luna" collection))
                       "codex-gpt-6-luna")))
            (unwind-protect
                (progn
                  (agnostic-llm-menu default-directory "demo")
                  (should-not (profile-visible-p))
                  (execute-kbd-macro (kbd "-d"))
                  (execute-kbd-macro (kbd "-m"))
                  (should (profile-visible-p))
                  (should (member "--model=codex-gpt-6-luna" (transient-get-value)))
                  (should (member "--dangerously-skip-permissions" (transient-get-value)))
                  (should (equal (plist-get (transient-scope) :label) "demo")))
              (when transient--prefix (execute-kbd-macro (kbd "C-g"))))))))))

(ert-deftest test-codex-profile-completion-requires-a-match ()
  "The profile infix offers the base configuration and named profile files."
  (let ((option (get 'agnostic-llm--menu-profile-option 'transient--suffix))
        (directory (make-temp-file "agnostic-llm-codex-profiles" t)))
    (unwind-protect
        (progn
          (dolist (file '("wrike.config.toml" "config.toml"))
            (with-temp-file (expand-file-name file directory)))
          (make-directory (expand-file-name "folder.config.toml" directory))
          (cl-letf (((symbol-function 'transient--show) #'ignore)
                    ((symbol-function 'transient-scope)
                     (lambda (&rest _) '(:root "/project/")))
                    ((symbol-function 'agnostic-llm--shell-output)
                     (lambda (_)
                       (should (equal default-directory "/project/"))
                       directory))
                    ((symbol-function 'completing-read)
                     (lambda (_prompt collection _predicate require-match &rest _)
                       (should require-match)
                       (should (equal collection '("default" "wrike")))
                       "default")))
            (should (equal (transient-infix-read option) "default"))))
      (delete-directory directory t))))

(ert-deftest test-legacy-provider-options-preserve-overrides ()
  "Fill missing built-in options while keeping the configured templates."
  (dolist (agnostic-llm-provider '(claude antigravity))
    (let ((agnostic-llm-providers
           (list (list agnostic-llm-provider :option-vocabulary
                       '((model "--custom=%s"))))))
      (should (equal (agnostic-llm--provider-options-args "private" "high" t)
                     '("--custom=private" "--effort" "high"
                       "--dangerously-skip-permissions"))))))

(ert-deftest test-legacy-provider-options-codex-bubble ()
  "A retained Codex entry can predate the entire option vocabulary."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-providers
         '((codex :executable "codex" :bubble-command-function
                  agnostic-llm--codex-bubble-command)))
        (agnostic-llm--bubble-session-id "thread")
        (agnostic-llm--bubble-model "private")
        (agnostic-llm--bubble-effort "high")
        (agnostic-llm--bubble-dangerous t)
        (agnostic-llm-bubble-prompt-prefix ""))
    (should (equal (agnostic-llm--bubble-command "again")
                   '("codex" "exec" "resume" "thread" "--model" "private"
                     "-c" "model_reasoning_effort=high" "--yolo"
                     "--skip-git-repo-check" "--json" "again")))))

(ert-deftest test-legacy-provider-options-codex-session ()
  "A fresh session keeps its selected profile even without a custom builder."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-providers
         '((codex :executable "wrapper" :option-vocabulary
                  ((profile "--config=%s")))))
        (agnostic-llm--codex-profile "work")
        (agnostic-llm-model "private")
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil))
    (should (equal (agnostic-llm--session-shell-command "/project" t)
                   (agnostic-llm--shell-command-from-argv
                    '("wrapper" "--model" "private" "--config=work"))))))

(ert-deftest test-codex-profile-respects-disabled-routing ()
  "Reject named profiles when routing is disabled and allow base launches."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-model nil)
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil))
    (dolist (settings '((:session-command-function nil)
                        (:option-vocabulary ((profile)))))
      (let ((agnostic-llm-providers
             (list (append '(codex :executable "wrapper") settings))))
        (let ((agnostic-llm--codex-profile "work"))
          (should-error (agnostic-llm--session-shell-command "/project" t)
                        :type 'user-error))
        (dolist (agnostic-llm--codex-profile '(nil "default"))
          (should (equal (agnostic-llm--session-shell-command "/project" t)
                         "wrapper")))))))

(ert-deftest test-codex-profile-survives-legacy-provider-options ()
  "An older provider list must not silently route a session to the base profile."
  (let* ((agnostic-llm-provider 'codex)
         (agnostic-llm-providers (copy-tree agnostic-llm-providers))
         (agnostic-llm--codex-profile "wrike")
         (options (agnostic-llm--provider-get :option-vocabulary)))
    (plist-put (agnostic-llm--provider) :option-vocabulary
               (assq-delete-all 'profile options))
    (should (equal (agnostic-llm--codex-session-command
                    "/project" t nil nil nil nil)
                   "codex --profile wrike"))))

(ert-deftest test-menu-opens-a-fresh-codex-session-with-selected-profile ()
  "A chosen profile opens a fresh session and supplies its launch defaults."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-model "gpt-6.3-astra")
        (agnostic-llm-effort "persistent")
        (agnostic-llm-dangerously-skip-permissions nil)
        (arguments '("--profile=default" "--session-name=Review"))
        opened)
    (cl-letf (((symbol-function 'transient-scope)
               (lambda (&rest _) '(:root "/project/" :label "demo")))
              ((symbol-function 'transient-args)
               (lambda (&rest _) arguments))
              ((symbol-function 'agnostic-llm--named-session)
               (lambda (&rest _) (ert-fail "Fresh launch looked up a saved session")))
              ((symbol-function 'agnostic-llm--open-vterm)
               (lambda (&rest args) (setq opened args))))
      (agnostic-llm--menu-open-session)
      (should (equal (car opened) "*llm:demo-review*"))
      (should (equal (cadr opened) "codex"))
      (setq arguments
            '("--profile=wrike" "--session-name=Review"
              "--model=gpt-6-luna" "--effort=low"))
      (agnostic-llm--menu-open-session)
      (should (equal (cadr opened)
                     (agnostic-llm--shell-command-from-argv
                      '("codex" "--model" "gpt-6-luna" "-c"
                        "model_reasoning_effort=low" "--profile" "wrike")))))
    (should-not agnostic-llm--codex-profile)))

(ert-deftest test-codex-bubble-command-starts-and-resumes ()
  "Codex bubbles start with exec and continue with exec resume."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm--bubble-model "gpt-6-astra")
        (agnostic-llm--bubble-effort "medium")
        (agnostic-llm--bubble-dangerous nil)
        (agnostic-llm-bubble-prompt-prefix ""))
    (let ((agnostic-llm--bubble-session-id nil))
      (should (equal (agnostic-llm--bubble-command "hello")
                     '("codex" "exec" "--model" "gpt-6-astra"
                       "-c" "model_reasoning_effort=medium"
                       "--skip-git-repo-check" "--json" "hello"))))
    (let ((agnostic-llm--bubble-session-id "thread-id")
          (agnostic-llm--bubble-dangerous t))
      (should (equal (agnostic-llm--bubble-command "again")
                     '("codex" "exec" "resume" "thread-id"
                       "--model" "gpt-6-astra" "-c"
                       "model_reasoning_effort=medium" "--yolo"
                       "--skip-git-repo-check" "--json" "again"))))))

(ert-deftest test-codex-extract-last-response ()
  "Codex response extraction returns the newest assistant output text."
  (let ((records
         '(((type . "response_item")
            (payload (type . "message") (role . "assistant")
                     (content ((type . "output_text") (text . "older")))))
           ((type . "response_item")
            (payload (type . "message") (role . "user")
                     (content ((type . "input_text") (text . "question")))))
           ((type . "response_item")
            (payload (type . "message") (role . "assistant")
                     (content ((type . "output_text") (text . "latest"))))))))
    (should (equal (agnostic-llm--codex-extract-last-response records)
                   "latest"))))

(ert-deftest test-codex-json-filter-captures-thread-and-message ()
  "Codex JSONL events pin the bubble thread and render agent prose."
  (let ((buffer (generate-new-buffer " *agnostic-llm-json-test*"))
        process)
    (unwind-protect
        (with-current-buffer buffer
          (setq process (make-pipe-process
                         :name "agnostic-llm-json-test" :buffer buffer :noquery t))
          (setq-local agnostic-llm--bubble-process process)
          (agnostic-llm--bubble-json-filter
           process
           "{\"type\":\"thread.started\",\"thread_id\":\"thread-1\"}\n{\"type\":\"item.com")
          (agnostic-llm--bubble-json-filter
           process
           "pleted\",\"item\":{\"type\":\"agent_message\",\"text\":\"hello\"}}\n")
          (should (equal agnostic-llm--bubble-session-id "thread-1"))
          (should (equal (buffer-string) "hello")))
      (when (process-live-p process) (delete-process process))
      (when (buffer-live-p buffer) (kill-buffer buffer)))))

(ert-deftest test-antigravity-session-uses-exact-resume-and-no-transcript-store ()
  "Antigravity opens fresh unless the caller supplies a conversation ID."
  (let ((agnostic-llm-provider 'antigravity)
        (agnostic-llm-model "Orchestrator (Neon)")
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil))
    (should-not (agnostic-llm--session-dir default-directory))
    (should-not (agnostic-llm--session-file default-directory))
    (dolist (name '(nil "project--worker"))
      (should (equal (split-string-and-unquote
                      (agnostic-llm--session-shell-command
                       default-directory nil nil name) " ")
                     (split-string-and-unquote
                      (agnostic-llm--session-shell-command
                       default-directory t nil name) " "))))
    (should (equal (agnostic-llm--session-shell-command default-directory nil "abc")
                   (agnostic-llm--shell-command-from-argv
                    '("agy" "--conversation" "abc" "--model" "Orchestrator (Neon)"))))
    (dolist (selection '(("gemini-pro-orchestrator-neon" . "gemini-pro-orchestrator-neon")
                         ("gemini-pro-orchestrator-carbon" . "gemini-pro-orchestrator")))
      (should (member (concat "antigravity-" (car selection))
                      (agnostic-llm-model-choices)))
      (let ((agnostic-llm-model (car selection)))
        (should (equal (agnostic-llm--session-shell-command default-directory nil "abc")
                       (format "agy --conversation abc --model %s" (cdr selection)))))
      (should (equal (cadr (member "--model" (agnostic-llm--antigravity-bubble-command
                                            "hi" nil (car selection) nil nil)))
                     (cdr selection))))))

(ert-deftest test-antigravity-named-launch-waits-for-provider-input ()
  "A named launch passes its role to AGY without typing into its startup UI."
  (let ((agnostic-llm-provider 'antigravity)
        (agnostic-llm-model nil)
        (agnostic-llm-effort nil)
        (agnostic-llm-dangerously-skip-permissions nil)
        (current-prefix-arg nil)
        opened)
    (cl-letf (((symbol-function 'agnostic-llm--open-vterm)
               (lambda (&rest args) (setq opened args))))
      (agnostic-llm default-directory "project" "Worker"))
    (should (equal "worker" (nth 3 opened)))
    (should-not (nth 5 opened))
    (should (string-match-p
             (regexp-quote (agnostic-llm--session-introduction "worker"))
             (string-join (split-string-shell-command (nth 1 opened)) " ")))))

(ert-deftest test-menu-model-override-validates-saved-effort ()
  "Launching Luna through either menu suffix drops Astra's saved persistent tier."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-model "gpt-6.3-astra")
        (agnostic-llm-effort "persistent")
        launches)
    (cl-letf (((symbol-function 'transient-scope)
               (lambda () (list :root default-directory)))
              ((symbol-function 'transient-args)
               (lambda (&rest _) '("--model=gpt-6-luna" "--inline")))
              ((symbol-function 'agnostic-llm)
               (lambda (&rest _) (push (list agnostic-llm-model agnostic-llm-effort) launches)))
              ((symbol-function 'agnostic-llm-prompt-bubble)
               (lambda () (push (list agnostic-llm-model agnostic-llm-effort) launches))))
      (agnostic-llm--menu-open-session)
      (agnostic-llm--menu-prompt)
      (should (equal launches '(("gpt-6-luna" nil) ("gpt-6-luna" nil)))))))

(ert-deftest test-menu-prompt-defaults-to-the-session-prompt ()
  "Prompt opens the regular prompt unless inline mode is selected."
  (let ((current-prefix-arg nil)
        launched)
    (cl-letf (((symbol-function 'transient-args) (lambda (&rest _) nil))
              ((symbol-function 'agnostic-llm-prompt)
               (lambda () (setq launched 'regular)))
              ((symbol-function 'agnostic-llm-prompt-bubble)
               (lambda () (setq launched 'inline))))
      (agnostic-llm--menu-prompt)
      (should (eq launched 'regular)))))

(ert-deftest test-stale-bubble-callbacks-leave-new-turn-intact ()
  "Late output and exit from an old turn preserve the next turn's state."
  (with-temp-buffer
    (let ((old (make-process :name "old-turn" :command '("true")
                             :buffer (current-buffer) :sentinel #'ignore))
          (new (make-pipe-process :name "new-turn" :noquery t)))
      (unwind-protect
          (progn
            (while (process-live-p old) (accept-process-output old 0.1))
            (setq-local agnostic-llm--bubble-process new)
            (setq-local agnostic-llm--bubble-json-remainder "{")
            (agnostic-llm--bubble-json-filter old "}")
            (agnostic-llm--bubble-sentinel old "finished")
            (should (eq agnostic-llm--bubble-process new))
            (should (equal agnostic-llm--bubble-json-remainder "{"))
            (should (string-empty-p (buffer-string))))
        (delete-process new)))))

(ert-deftest test-antigravity-same-label-keeps-workspaces-independent ()
  "An existing Antigravity role in another workspace is never reused."
  (let* ((agnostic-llm-provider 'antigravity)
         (agnostic-llm-model nil)
         (agnostic-llm-effort nil)
         (agnostic-llm-dangerously-skip-permissions nil)
         (current-prefix-arg nil)
         (other-root (make-temp-file "llm-other-project-" t))
         (root (make-temp-file "llm-project-" t))
         (label (file-name-nondirectory root))
         (base (agnostic-llm--session-buffer-name (concat label "-worker")))
         (existing (get-buffer-create base))
         opened
         process)
    (unwind-protect
        (progn
          (with-current-buffer existing
            (setq-local default-directory (file-name-as-directory other-root))
            (setq-local agnostic-llm-provider 'antigravity)
            (setq-local agnostic-llm-session-name "worker")
            (setq process (make-pipe-process :name "llm-other-role"
                                             :buffer existing :noquery t)))
          (cl-letf (((symbol-function 'pop-to-buffer)
                     (lambda (&rest _) (ert-fail "Reused a different workspace")))
                    ((symbol-function 'agnostic-llm--open-vterm)
                     (lambda (&rest args) (setq opened args))))
            (agnostic-llm (file-name-as-directory root) label "worker"))
          (should (equal (split-string-shell-command (cadr opened))
                         (list "agy" (concat "--prompt-interactive="
                                             (agnostic-llm--session-introduction "worker")))))
          (should-not (equal (car opened) base))
          (should-not (nth 5 opened)))
      (when (process-live-p process) (delete-process process))
      (when (buffer-live-p existing) (kill-buffer existing))
      (delete-directory root)
      (delete-directory other-root))))

(ert-deftest test-antigravity-reuses-pinned-root-after-vterm-changes-directory ()
  "Changing directories inside vterm preserves a named session's pinned root."
  (let* ((agnostic-llm-provider 'antigravity)
         (current-prefix-arg nil)
         (root (make-temp-file "llm-pinned-" t))
         (child (expand-file-name "src" root))
         (buffer (generate-new-buffer "*llm:pinned-worker*"))
         process shown)
    (unwind-protect
        (progn
          (make-directory child)
          (with-current-buffer buffer
            (setq-local default-directory (file-name-as-directory child))
            (setq-local agnostic-llm--root-override root)
            (setq-local agnostic-llm-provider 'antigravity)
            (setq-local agnostic-llm-session-name "worker")
            (setq process (make-pipe-process :name "pinned-worker" :buffer buffer :noquery t)))
          (cl-letf (((symbol-function 'pop-to-buffer) (lambda (target &rest _) (setq shown target)))
                    ((symbol-function 'agnostic-llm--open-vterm)
                     (lambda (&rest _) (ert-fail "Opened a duplicate pinned session"))))
            (agnostic-llm root "pinned" "worker"))
          (should (eq shown buffer)))
      (when (process-live-p process) (delete-process process))
      (kill-buffer buffer)
      (delete-directory root t))))

(ert-deftest test-antigravity-bubble-uses-pinned-conversation-and-posture ()
  "An AGY bubble pins headless resumption and translates optional flags."
  (let ((agnostic-llm-provider 'antigravity)
        (agnostic-llm--bubble-model "gemini-4-neon-medium")
        (agnostic-llm--bubble-effort "xhigh")
        (agnostic-llm--bubble-dangerous nil)
        (agnostic-llm--bubble-session-id nil)
        (agnostic-llm-bubble-prompt-prefix ""))
    (should (equal (agnostic-llm--bubble-command "--hello")
                   '("agy" "--output-format" "stream-json"
                     "--settings" "{\"agentMode\":\"\"}"
                     "--model" "gemini-4-neon-medium" "--effort" "xhigh"
                     "--print=--hello")))
    (setq agnostic-llm--bubble-dangerous t
          agnostic-llm--bubble-session-id "abc")
    (should (equal (agnostic-llm--bubble-command "continue")
                   '("agy" "--output-format" "stream-json"
                     "--model" "gemini-4-neon-medium" "--effort" "xhigh"
                     "--dangerously-skip-permissions"
                     "--conversation" "abc" "--print=continue")))))

(ert-deftest test-antigravity-bubble-streams-and-keeps-conversation-identity ()
  "Split stream events render assistant deltas once and preserve the ID."
  (with-temp-buffer
    (let ((process (make-pipe-process
                    :name "agnostic-llm-agy-test" :buffer (current-buffer) :noquery t)))
      (unwind-protect
          (progn
            (setq-local agnostic-llm--bubble-process process)
            (process-put process 'agnostic-llm-bubble-event-function
                         #'agnostic-llm--antigravity-bubble-event)
            (agnostic-llm--bubble-json-filter
             process
             (concat "not JSON\n[1]\n"
                     "{\"event\":\"init\",\"conversation_id\":\"abc\"}\n"
                     "{\"event\":\"step_update\",\"step_update\":{\"conversation_id\":\"abc\","))
            (agnostic-llm--bubble-json-filter
             process
             (concat "\"step_type\":\"agent_response\",\"text_delta\":\"hello\"}}\n"
                     "{\"event\":\"step_update\",\"step_update\":{\"step_type\":\"tool\",\"text_delta\":\"hidden\"}}\n"
                     "{\"event\":\"result\",\"result\":{\"conversation_id\":\"abc\",\"status\":\"SUCCESS\",\"response\":\"hello\"}}\n"))
            (should (equal (buffer-string) "hello"))
            (should (equal agnostic-llm--bubble-session-id "abc"))
            (agnostic-llm--bubble-json-filter
             process
             "{\"event\":\"result\",\"result\":{\"conversation_id\":\"other\",\"status\":\"SUCCESS\",\"response\":\"unrelated\"}}\n")
            (should (equal agnostic-llm--bubble-session-id "abc"))
            (should agnostic-llm--bubble-last-error)
            (should-not (string-match-p "unrelated" (buffer-string))))
        (when (process-live-p process) (delete-process process))))))

(ert-deftest test-antigravity-bubble-reads-final-envelope-and-stderr ()
  "An AGY subprocess can emit a final fragment and keep stderr separate."
  (let ((agnostic-llm-shell nil))
    (dolist (test '(("printf '%s' '{\"event\":\"result\",\"result\":{\"status\":\"SUCCESS\",\"response\":\"only answer\",\"conversation_id\":\"abc\"}}'; printf 'notice' >&2"
                     "only answer" "abc")
                    ("printf 'authentication required' >&2; exit 1"
                     "authentication required" nil)))
      (cl-letf (((symbol-function 'agnostic-llm--bubble-command)
                 (lambda (_prompt) (list "sh" "-c" (car test)))))
        (with-temp-buffer
          (setq-local agnostic-llm--bubble-provider 'antigravity)
          (agnostic-llm--bubble-spawn-turn "first turn")
          (let* ((process agnostic-llm--bubble-process)
                 (stderr (process-get process 'agnostic-llm-bubble-stderr))
                 (deadline (time-add (current-time) 5)))
            (unwind-protect
                (progn
                  (while (and agnostic-llm--bubble-process
                              (time-less-p (current-time) deadline))
                    (accept-process-output process 0.1))
                  (should-not agnostic-llm--bubble-process)
                  (should-not (buffer-live-p stderr))
                  (should-not (string-match-p "notice" (buffer-string)))
                  (should (string-match-p (nth 1 test) (buffer-string)))
                  (should (equal agnostic-llm--bubble-session-id (nth 2 test)))
                  (should (markerp agnostic-llm--bubble-input-start)))
              (when (process-live-p process) (delete-process process)))))))))

;; ---------------------------------------------------------------------------
;; Session buffer naming
;; ---------------------------------------------------------------------------

(ert-deftest test-session-buffer-name-neutral-prefix ()
  "The session buffer name uses the backend-neutral prefix."
  (should (equal (agnostic-llm--session-buffer-name "foo")
                 "*llm:foo*")))

(ert-deftest test-buffer-p-recognizes-session-name ()
  "`agnostic-llm-buffer-p' recognizes a session-prefixed buffer.
A plain `*vterm:…*' buffer is not recognized."
  (let ((buf (get-buffer-create (agnostic-llm--session-buffer-name "foo"))))
    (unwind-protect
        (progn
          (should (equal (buffer-name buf) "*llm:foo*"))
          (should (agnostic-llm-buffer-p buf))
          (should-not (agnostic-llm-buffer-p (get-buffer-create "*vterm:foo*"))))
      (kill-buffer buf)
      (when (get-buffer "*vterm:foo*") (kill-buffer "*vterm:foo*")))))

(ert-deftest test-cycle-buffer-discovers-unregistered-session-buffers ()
  "Cycling visits every live session-prefixed buffer without a registry."
  (let ((first (get-buffer-create "*llm:cycle-a*"))
        (second (get-buffer-create "*llm:cycle-b*"))
        (response (get-buffer-create "*llm-response:cycle-a*")))
    (unwind-protect
        (save-window-excursion
          (switch-to-buffer first)
          (agnostic-llm-next-buffer)
          (should (eq (current-buffer) second))
          (agnostic-llm-next-buffer)
          (should (eq (current-buffer) first))
          (agnostic-llm-previous-buffer)
          (should (eq (current-buffer) second)))
      (mapc #'kill-buffer (list first second response)))))

(ert-deftest test-autoloads-stub-transient-menu ()
  "Generated autoloads stub `agnostic-llm-menu' instead of copying it.
A copied `transient-define-prefix' defines the menu without loading its
infixes, so opening it signals \"Suffix command ... is not defined\"."
  (let* ((dir (make-temp-file "agnostic-llm-autoloads-" t))
         (out (expand-file-name "autoloads.el" dir))
         forms)
    (unwind-protect
        (progn
          (let ((inhibit-message t))
            (loaddefs-generate (file-name-directory
                                (locate-library "agnostic-llm.el"))
                               out))
          (with-temp-buffer
            (insert-file-contents out)
            (condition-case nil
                (while t (push (read (current-buffer)) forms))
              (end-of-file nil))))
      (delete-directory dir t))
    (should-not (seq-find (lambda (form)
                            (string-prefix-p "transient-define-"
                                             (symbol-name (car-safe form))))
                          forms))
    (should (member '(autoload 'agnostic-llm-menu "agnostic-llm" nil t)
                    forms))))

(ert-deftest test-codex-catalog-matches-selectable-cli-models ()
  "Offer each selectable Codex CLI model with its advertised efforts."
  (let ((agnostic-llm-provider 'codex))
    (dolist (entry '(("gpt-6.3-astra" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra" "persistent")))
                     ("gpt-6.2-sol" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra")))
                     ("gpt-6.2-astra" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra")))
                     ("gpt-6.1-terra" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra")))
                     ("gpt-6.1-sol" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra")))
                     ("gpt-6-astra" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra")))
                     ("gpt-6-sol" . (:efforts ("default" "low" "medium" "high" "xhigh" "max" "ultra")))
                     ("gpt-6-luna" . (:efforts ("default" "low" "medium" "high" "xhigh" "max")))
                     ("gpt-5.6-luna" . (:efforts ("default" "low" "medium" "high" "xhigh" "max")))))
      (should (member (concat "codex-" (car entry))
                      (agnostic-llm-model-choices)))
      (should (equal (plist-get (cdr entry) :efforts)
                     (agnostic-llm-effort-choices-for-model (car entry)))))
    (dolist (name '("gpt-5.6-sol" "gpt-5.6-terra"))
      (should-not (member name (agnostic-llm-model-choices)))
      (should (member "ultra" (agnostic-llm-effort-choices-for-model name))))
    (should (member "codex-gpt-6.3-astra" (agnostic-llm-model-choices)))
    (should-not (member "persistent" (agnostic-llm-effort-choices-for-model "gpt-6.2-astra")))))

(ert-deftest test-model-variants-keep-independent-efforts ()
  "Resolve dotted versions and dated variants without matching custom IDs."
  (let ((agnostic-llm-provider 'codex))
    (should (equal (agnostic-llm--model-split "gpt-6.2-sol") '("gpt-sol" (6 2))))
    (should (member "ultra" (agnostic-llm-effort-choices-for-model "gpt-6.2-sol")))
    (should-not (member "ultra" (agnostic-llm-effort-choices-for-model "gpt-6-luna")))
    (should-not (agnostic-llm-effort-choices-for-model "gpt-6.2-custom"))
    (should-not (agnostic-llm-effort-choices-for-model "gpt-6.2-sol-custom"))
    (should (equal (agnostic-llm-effort-choices-for-model "gpt-6.2-sol-20261128")
                   (agnostic-llm-effort-choices-for-model "gpt-6.2-sol"))))
  (let ((agnostic-llm-provider 'claude))
    (should (equal (agnostic-llm-effort-choices-for-model "claude-opus-4-6[1m]")
                   (agnostic-llm-effort-choices-for-model "claude-opus-4-6")))
    (dolist (model '("claude-fable-5-2" "claude-fable-5-1" "claude-opus-5-5"
                     "claude-sonnet-5-5" "claude-haiku-5-5"))
      (should (member model (agnostic-llm-model-choices)))
      (should (member "xhigh" (agnostic-llm-effort-choices-for-model model))))))

;; ---------------------------------------------------------------------------
;; Failure recovery
;; ---------------------------------------------------------------------------

(defconst test-agnostic-llm--stale-daemon-error
  "model/list failed during TUI bootstrap: model/list failed: This chat uses \
model provider \"wrike-aiproxy\", which is no longer configured. Restore this \
provider's configuration to continue. (code -32600), data: \
{\"type\":\"modelProviderNotConfigured\",\"modelProvider\":\"wrike-aiproxy\"}"
  "The real Codex error this recovery path was written for.")

(ert-deftest test-codex-recovery-rule-matches-stale-daemon ()
  "The shipped Codex rule recognizes the stale-daemon error and its fix."
  (let* ((agnostic-llm-provider 'codex)
         (rule (agnostic-llm--recovery-match
                test-agnostic-llm--stale-daemon-error)))
    (should rule)
    (should (eq (plist-get rule :id) 'stale-daemon))
    (should (equal (plist-get rule :command)
                   '("codex" "remote-control" "stop")))
    (should (eq rule (agnostic-llm--recovery-rule 'stale-daemon)))))

(ert-deftest test-recovery-ignores-unrelated-and-unarmed-providers ()
  "Ordinary output matches nothing; a provider without rules recovers nothing."
  (let ((agnostic-llm-provider 'codex))
    (should-not (agnostic-llm--recovery-match "tokens used 21,198"))
    (should-not (agnostic-llm--recovery-match nil)))
  (let ((agnostic-llm-provider 'claude))
    (should-not (agnostic-llm--recovery-match
                 test-agnostic-llm--stale-daemon-error))))

(ert-deftest test-recovery-honors-auto-recover-switch ()
  "`agnostic-llm-auto-recover' nil suppresses matching."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-auto-recover nil))
    (should-not (agnostic-llm--recovery-match
                 test-agnostic-llm--stale-daemon-error))))

(ert-deftest test-codex-daemon-versions-read-release-paths ()
  "Daemon versions come from the release path of app-server processes only."
  (let ((listing (concat
                  "/Users/u/.codex/packages/app-server-daemon/releases/"
                  "0.173.0-aarch64-apple-darwin/bin/codex app-server --managed-daemon\n"
                  "/Users/u/.codex/packages/app-server-daemon/releases/"
                  "0.173.0-aarch64-apple-darwin/bin/codex app-server daemon pid-update-loop\n"
                  "codex --yolo\n"
                  "emacs\n")))
    (should (equal (agnostic-llm--codex-daemon-versions listing) '("0.173.0")))
    (should-not (agnostic-llm--codex-daemon-versions "codex --yolo\nemacs\n"))))

(ert-deftest test-codex-preflight-flags-version-drift ()
  "A daemon older than the CLI is stale; a matching one is healthy."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm--codex-cli-version "0.174.0"))
    (cl-letf (((symbol-function 'agnostic-llm--codex-daemon-versions)
               (lambda (&rest _) '("0.173.0"))))
      (should (eq (plist-get (agnostic-llm--codex-preflight) :id) 'stale-daemon)))
    (cl-letf (((symbol-function 'agnostic-llm--codex-daemon-versions)
               (lambda (&rest _) '("0.174.0"))))
      (should-not (agnostic-llm--codex-preflight)))
    (cl-letf (((symbol-function 'agnostic-llm--codex-daemon-versions)
               (lambda (&rest _) nil)))
      (should-not (agnostic-llm--codex-preflight)))))

(ert-deftest test-codex-preflight-accepts-a-newer-daemon ()
  "Only a daemon that predates the CLI is stale.
A CLI upgrade inside a running Emacs leaves the cached
`agnostic-llm--codex-cli-version' behind, so the fresh daemon reads as
newer; stopping it on every launch kills a healthy daemon."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm--codex-cli-version "0.174.0"))
    (cl-letf (((symbol-function 'agnostic-llm--codex-daemon-versions)
               (lambda (&rest _) '("0.175.0"))))
      (should-not (agnostic-llm--codex-preflight)))))

(ert-deftest test-version-string-extracts-dotted-version ()
  "Version parsing accepts the CLI's banner and rejects text without one."
  (should (equal (agnostic-llm--version-string "codex-cli 0.174.0\n") "0.174.0"))
  (should-not (agnostic-llm--version-string "codex-cli\n"))
  (should-not (agnostic-llm--version-string nil)))

(ert-deftest test-recovery-runs-command-through-the-login-shell ()
  "A rule's command reaches the shell quoted, and its exit status is reported."
  (let ((agnostic-llm-provider 'codex)
        (agnostic-llm-shell "/bin/sh")
        (agnostic-llm-shell-args '("-c"))
        (calls nil))
    (cl-letf (((symbol-function 'call-process)
               (lambda (program &rest args)
                 (push (cons program args) calls)
                 0)))
      (should (agnostic-llm--recovery-run
               (agnostic-llm--recovery-rule 'stale-daemon))))
    (should (equal (car calls)
                   '("/bin/sh" nil nil nil "-c"
                     "exec codex remote-control stop")))))

(ert-deftest test-recovery-run-reports-a-failed-command ()
  "A recovery command that exits non-zero returns nil."
  (let ((agnostic-llm-provider 'codex))
    (cl-letf (((symbol-function 'call-process) (lambda (&rest _) 1)))
      (should-not (agnostic-llm--recovery-run
                   (agnostic-llm--recovery-rule 'stale-daemon))))))

(ert-deftest test-bubble-recovers-once-per-turn ()
  "A matching bubble error resends the turn once, then defers to the user."
  (let ((agnostic-llm-provider 'codex)
        (resends 0))
    (cl-letf (((symbol-function 'agnostic-llm--recovery-run) (lambda (_rule) t))
              ((symbol-function 'agnostic-llm--bubble-spawn-turn)
               (lambda (&rest _)
                 (cl-incf resends)
                 (setq-local agnostic-llm--bubble-recovery-attempted nil))))
      (with-temp-buffer
        (setq-local agnostic-llm--bubble-provider 'codex)
        (setq-local agnostic-llm--bubble-last-prompt "hello")
        (setq-local agnostic-llm--bubble-last-error
                    test-agnostic-llm--stale-daemon-error)
        (should (agnostic-llm--bubble-recover))
        (should (equal resends 1))
        (should agnostic-llm--bubble-recovery-attempted)
        ;; The same failure again in the same turn draws no second attempt.
        (should-not (agnostic-llm--bubble-recover))
        (should (equal resends 1))))))

(ert-deftest test-bubble-recovery-skips-unrelated-failures ()
  "A bubble that failed for another reason keeps its normal exit handling."
  (let ((agnostic-llm-provider 'codex))
    (cl-letf (((symbol-function 'agnostic-llm--recovery-run)
               (lambda (_rule) (error "Recovery must not run"))))
      (with-temp-buffer
        (setq-local agnostic-llm--bubble-provider 'codex)
        (setq-local agnostic-llm--bubble-last-prompt "hello")
        (should-not (agnostic-llm--bubble-recover))
        (setq-local agnostic-llm--bubble-last-error "rate limit reached")
        (should-not (agnostic-llm--bubble-recover))))))

(ert-deftest test-vterm-exit-recovers-a-session-once ()
  "A session vterm that died with a known failure is cleared and reopened."
  (let ((agnostic-llm-provider 'codex)
        (relaunches nil))
    (cl-letf (((symbol-function 'agnostic-llm--recovery-run) (lambda (_rule) t))
              ((symbol-function 'run-at-time)
               (lambda (_time _repeat function &rest args)
                 (push (cons function args) relaunches))))
      (with-temp-buffer
        (insert test-agnostic-llm--stale-daemon-error)
        (setq-local agnostic-llm-provider 'codex)
        (setq-local agnostic-llm--launch-spec '("*llm:proj*" "codex" nil nil nil nil))
        (agnostic-llm--vterm-exit-recover (current-buffer) "exited abnormally")
        (should (equal (length relaunches) 1))
        (should (eq (caar relaunches) #'agnostic-llm--relaunch-session))
        (should agnostic-llm--recovery-attempted)
        ;; The reopened session carries the flag, so it fails openly next time.
        (agnostic-llm--vterm-exit-recover (current-buffer) "exited abnormally")
        (should (equal (length relaunches) 1))))))

(ert-deftest test-vterm-exit-ignores-a-clean-exit ()
  "A session the user quit is not relaunched, whatever its scrollback holds.
`vterm-exit-functions' fires on every exit, and the whole scrollback is
matched, so text the session merely printed about a known failure must not
resurrect a session that finished normally."
  (let ((agnostic-llm-provider 'codex)
        (runs 0))
    (cl-letf (((symbol-function 'agnostic-llm--recovery-run)
               (lambda (_rule) (cl-incf runs) nil)))
      (with-temp-buffer
        (insert "$ grep -n " test-agnostic-llm--stale-daemon-error "\n$ exit\n")
        (setq-local agnostic-llm-provider 'codex)
        (setq-local agnostic-llm--launch-spec '("*llm:proj*" "codex" nil nil nil nil))
        (agnostic-llm--vterm-exit-recover (current-buffer) "finished\n")
        (should (equal runs 0))
        (should-not agnostic-llm--recovery-attempted)))))

(ert-deftest test-bubble-recovery-keeps-the-conversation ()
  "Resending the failed turn preserves the turns that came before it."
  (let ((agnostic-llm-provider 'codex))
    (cl-letf (((symbol-function 'agnostic-llm--recovery-run) (lambda (_rule) t))
              ((symbol-function 'agnostic-llm--bubble-start-thinking) #'ignore)
              ((symbol-function 'start-process)
               (lambda (name buffer &rest _)
                 (make-pipe-process :name name :buffer buffer :noquery t))))
      (with-temp-buffer
        (setq-local agnostic-llm--bubble-provider 'codex)
        (setq-local agnostic-llm--bubble-last-prompt "second question")
        (setq-local agnostic-llm--bubble-last-error
                    test-agnostic-llm--stale-daemon-error)
        (insert "— first question\n\nthe earlier answer\n\n— second question\n\n")
        (unwind-protect
            (progn
              (should (agnostic-llm--bubble-recover))
              (should (string-match-p "the earlier answer" (buffer-string))))
          (when (process-live-p agnostic-llm--bubble-process)
            (delete-process agnostic-llm--bubble-process)))))))

(ert-deftest test-vterm-exit-ignores-non-session-buffers ()
  "A vterm without a launch spec is left alone."
  (let ((agnostic-llm-provider 'codex))
    (cl-letf (((symbol-function 'agnostic-llm--recovery-run)
               (lambda (_rule) (error "Recovery must not run"))))
      (with-temp-buffer
        (insert test-agnostic-llm--stale-daemon-error)
        (agnostic-llm--vterm-exit-recover (current-buffer) "finished")
        (should-not agnostic-llm--recovery-attempted)))))

(provide 'test-agnostic-llm)
;;; test-agnostic-llm.el ends here
