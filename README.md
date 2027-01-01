# agnostic-llm

[![Emacs 28.1+](https://img.shields.io/badge/Emacs-28.1%2B-7F5AB6.svg)](agnostic-llm.el)
[![Version](https://img.shields.io/badge/version-0.19.0.0.20270101.0-176B62.svg)](CHANGELOG.md)

Agentic CLI integration for Emacs.

Drives an agentic CLI from Emacs (the
[`claude`](https://docs.anthropic.com/en/docs/claude-cli) CLI by default):
per-project terminal sessions, a prompt buffer with `@file` completion, an
inline streaming "bubble", a response viewer, and a FIXME/TODO annotation
system — all under a [`transient`](https://github.com/magit/transient) menu.

Provider-agnostic: the executable, commands, session-store layout, response
parser, and model/effort catalog live in `agnostic-llm-providers`, keyed by
`agnostic-llm-provider`. The built-in providers are Claude Code, OpenAI
Codex, Google Antigravity, and Gemini Web Companion. Claude Code is the default. Roadmap in
[`docs/multi-backend-design.org`](docs/multi-backend-design.org).

## Features

- **Project sessions** — `M-x agnostic-llm` opens a dedicated
  `*llm:PROJECT*` [`vterm`](https://github.com/akermu/emacs-libvterm)
  running the provider's CLI (`claude` by default), one per project root. It
  reuses a live session. Claude Code and Codex can continue a recorded session
  when no live buffer is available.
- **Named sessions** — `-n worker` opens an independent
  `*llm:PROJECT-worker*` conversation and introduces `worker` as the model's
  role on its first turn. Claude starts with `--name`. Codex receives
  `/rename` before the introduction. Antigravity receives the introduction
  through `--prompt-interactive`. Use `/rename` inside Antigravity to set a
  saved conversation title.
- **Prompt buffer** — `agnostic-llm-prompt` composes a multi-line prompt with
  `@file` completion (project-relative), auto-prepending file/region context,
  and hands it to the session. Prompts are saved to per-project history.
- **Inline bubble** — a throwaway one-shot conversation that streams the
  reply inline, pinned to its own session id, without disturbing the main
  vterm. Promote it (`C-c C-m`) to a full `*llm:PROJECT*` vterm that resumes
  the same session.
- **Response viewer** — `agnostic-llm-show-last-response` renders the latest
  assistant turn from Claude Code or Codex session JSONL into a read-only
  buffer.
- **Annotations** — drop `FIXME`/`TODO` comments at point, persisted and
  listable per project, and hand the whole set back to the LLM to resolve.
- **Model / effort switches** — `-m` selects a provider and model for one
  invocation; `-e` selects its reasoning effort. Use `provider/model` for an
  unlisted model, or save a default with `M`.
- **Native Codex integration** — interactive sessions use `codex resume
  --last`, bubbles use resumable `codex exec --json` threads, and the response
  viewer reads Codex rollout JSONL by project.
- **Google Antigravity integration** — interactive sessions run `agy`.
  Bubbles stream responses with `--output-format stream-json`, and follow-ups
  and promotion pass the exact `--conversation` ID. New terminal launches
  start a fresh conversation. Use Antigravity's `/resume` to reopen a saved
  conversation. [Antigravity CLI reference](https://antigravity.google/docs/cli/reference/)
- **Failure recovery** — a provider lists its known breakages in
  `:recovery-rules`; a session or bubble that hits one clears it and retries
  once, and `agnostic-llm-doctor` runs the same checks on demand. See
  [docs/invariants.org](docs/invariants.org).

## Requirements

- Emacs 28.1+ (built `--with-modules`, for `vterm`)
- [`vterm`](https://github.com/akermu/emacs-libvterm) and
  [`transient`](https://github.com/magit/transient)
- The active provider's CLI on `PATH`, authenticated. The default uses
  [Claude Code](https://docs.anthropic.com/en/docs/claude-cli), `codex` uses the
  [Codex CLI](https://learn.chatgpt.com/docs/codex/cli), and `antigravity` uses
  [Google Antigravity CLI](https://antigravity.google/docs/install/?tab=cli)
  (`agy` 1.5.30 or later).

Gemini Web Companion uses a signed-in Gemini browser tab through a local bridge.
Choose `gemini-web` with `-m`. See [Gemini web setup](docs/gemini-web-provider.md).

## Installation

### With `use-package` and `:vc`

`agnostic-llm` binds no global keys itself — bind the entry points from your
own config:

```elisp
(use-package agnostic-llm
  :vc (:url "https://github.com/rails-to-cosmos/agnostic-llm.git"
       :branch "master" :rev :newest)
  :bind (("C-x y e" . agnostic-llm-menu)
         ("C-S-j"   . agnostic-llm-next-buffer)
         ("C-S-k"   . agnostic-llm-previous-buffer)
         ("C-x C-x" . agnostic-llm-toggle-vterm-session))
  :config
  (with-eval-after-load 'vterm
    (define-key vterm-mode-map (kbd "C-c C-r")
                #'agnostic-llm-show-last-response)))
```

### Manual

Clone `agnostic-llm` along with its `vterm` and `transient` dependencies, then
add it to your `load-path`:

```elisp
(add-to-list 'load-path "/path/to/agnostic-llm")
(require 'agnostic-llm)
```

## Usage

`M-x agnostic-llm-menu` (the transient) is the hub. Its highlights:

| Key | Action                              |
|-----|-------------------------------------|
| `c` | Open the LLM session in the project vterm |
| `v` | Vterm in project                    |
| `p` | Prompt buffer (`-i` for an inline conversation) |
| `-P` | Choose a profile for a new Codex session |
| `r` | Resume last prompt                  |
| `H` | Prompt history                      |
| `B` | Select and persist provider         |
| `R` | Show last response                  |
| `?` | Describe symbol/region at point     |
| `f` / `t` | Add FIXME / TODO at point     |
| `F` / `T` | List FIXMEs / TODOs           |
| `S` / `D` | Send FIXMEs / TODOs to the LLM |
| `G` | Grep TODO/FIXME/HACK/XXX            |

The `-m` (model), `-e` (effort), `-n` (session name), `-d` (skip
permissions), `-c` (current dir), and `-b` (`/btw` prefix) switches apply to
the launched command. Named sessions coexist under one project root. Claude
Code and Codex can resume a saved named session by its provider ID.
The menu exports one provider-neutral option vocabulary. Each provider's
`:option-vocabulary` derives its native argv from those semantic options—for
example, `-d` becomes `--dangerously-skip-permissions` for Claude and
Antigravity, and `--yolo` for Codex. Antigravity bubbles use the CLI's
request-review mode unless `-d` is set.
[Antigravity execution modes](https://antigravity.google/docs/cli/modes/)

### Prompt and bubble keys

| Key       | Action                                      |
|-----------|---------------------------------------------|
| `C-c C-c` | Send                                        |
| `C-c C-k` | Cancel (kills the bubble subprocess if any) |
| `C-c C-m` | Promote bubble → `*llm:PROJECT*` vterm |

## Commands

| Command                          | Purpose                                        |
|----------------------------------|------------------------------------------------|
| `agnostic-llm`                   | Open / reuse the project's session vterm       |
| `agnostic-llm-menu`              | Transient menu of all commands                 |
| `agnostic-llm-prompt`            | Multi-line prompt buffer (`C-u`: bubble)       |
| `agnostic-llm-prompt-bubble`     | Inline streaming bubble                        |
| `agnostic-llm-prompt-history`    | Browse saved prompts                           |
| `agnostic-llm-prompt-resume`     | Re-open the most recent prompt                 |
| `agnostic-llm-show-last-response`| Render the latest assistant turn               |
| `agnostic-llm-describe-at-point` | Ask the LLM about the symbol/region at point   |
| `agnostic-llm-switch-buffer`     | Switch between LLM buffers                      |
| `agnostic-llm-next/previous-buffer` | Cycle LLM buffers                           |
| `agnostic-llm-toggle-vterm-session` | Toggle `*vterm:*` ↔ `*llm:*`       |
| `agnostic-llm-set-default-model` | Persist the default model                      |
| `agnostic-llm-add-fixme` / `-todo`  | Annotate at point                           |
| `agnostic-llm-doctor`            | Check the provider's health and clear it       |

## Configuration

```elisp
;; Default model (nil = the CLI picks). Set from the menu with M, or:
(setq agnostic-llm-model "claude-sonnet-4-6")

;; Pick one of the built-in providers (also available as menu command B).
(setq agnostic-llm-provider 'codex) ; or 'claude or 'antigravity

;; Codex defaults to the model configured by the CLI. Optional overrides:
(setq agnostic-llm-model "gpt-6.3-astra")
(setq agnostic-llm-effort "medium")

;; CLI-specific settings live in a provider plist; `claude' is the default.
;; Native option spellings are declared once in :option-vocabulary. A "%s"
;; token is replaced by the selected value.
;; Add a custom native name to completion; nil keeps the CLI's effort default.
(push '("my-private-model" :efforts nil)
      (plist-get (alist-get 'claude agnostic-llm-providers) :models))

;; Files/dirs that mark a project root.
(setq agnostic-llm-project-root-markers
      '(".git" ".claude" "CLAUDE.md" ".codex" "AGENTS.md"))

;; Where prompt history and annotations live:
;;   'project -> .agnostic-llm/ inside the repo (.gitignore auto-appended)
;;   'user    -> ~/.cache/agnostic-llm/<repo-id>/
(setq agnostic-llm-persistence-strategy 'project)
```

With Codex selected, use `-P` in `agnostic-llm-menu` to choose a profile,
then press `c` to open a fresh session. Choose `default` to use the base
Codex configuration. Named profiles come from `<name>.config.toml` files
in `CODEX_HOME` (default `~/.codex`). With a profile selected, `-m` and
`-e` show `default` for options supplied by Codex. Set either option to
override it for the same launch.

`M-x customize-group RET agnostic-llm RET` lists everything.

The 2026-11-28 catalog includes Fable 5.2/5.1/5, Opus 5.5 through 4.5,
Sonnet 5.5/5/4.6/4.5, Haiku 5.5/4.5, and Mythos 5.2/5.1/5/preview.
Availability follows [Anthropic's model lifecycle](https://platform.claude.com/docs/en/about-claude/model-deprecations)
and your account. Effort choices follow the [Claude Code model configuration](https://code.claude.com/docs/en/model-config);
models without documented CLI effort controls defer to the CLI.
The model picker follows the visible entries in the Codex CLI 0.176.0
catalog from 2026-12-13. GPT-6.3 Astra adds the `persistent` reasoning
effort. GPT-5.6 Sol and Terra retain their effort choices when set
explicitly.

The Antigravity model picker shows `gemini-pro-orchestrator-neon` and
`gemini-pro-orchestrator-carbon`. Selecting Carbon passes
`--model gemini-pro-orchestrator` to Antigravity.
Run `agy models` to see the choices available to your account.
[Antigravity model and effort flags](https://antigravity.google/docs/cli/headless/#select-a-model-effort-or-agent)

Native model names can also be set directly or entered at `M` (Set default model).
Dated snapshots and `[1m]` variants inherit known base-model efforts; other custom
names retain their exact spelling and have no guessed effort options.

## Development

```sh
make lint     # package-lint + checkdoc (auto-installs package-lint from MELPA)
make compile  # byte-compile with warnings as errors
make test     # run the ERT suite in batch mode
make          # lint + compile + test (mirrors CI)
make patch    # cut a release: bump Package-Version and promote CHANGELOG.md
              # (also: major, minor, build, rev)
```

Byte-compiling needs `transient` and `vterm` available; `make compile` runs
`package-initialize` so installed packages are on `load-path`.

Record user-visible changes in [CHANGELOG.md](CHANGELOG.md) under `Unreleased`
as `Added`, `Changed`, `Fixed`, or `Removed` entries. A version target requires
at least one entry, promotes the section to a dated release, and opens a fresh
`Unreleased` section. It changes files only; commit and push separately.

## License

GPLv3. See file headers and `LICENSE`.

## Local package installation

With the sibling `elpa` checkout available, `make package` builds the declared
release, `make install-emacs` installs it into `~/.emacs.d`, and `make check-emacs`
checks its build receipt. Override `ELPA_TOOLS`, `EMACS`, or `EMACS_CONFIG` as needed.
Normal installs require a clean checkout. `DEV=1` permits working changes and
same-version replacements. Restart Emacs after updates.

The Lisp header owns the version and dependencies; `packages.json` selects files.
Local installation and publication use the same shared artifact builder.
