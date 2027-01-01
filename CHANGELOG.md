# Changelog

Notable user-facing changes to agnostic-llm are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions use
`MAJOR.MINOR.PATCH.BUILD.YYYYMMDD.REV`.

## Unreleased

## 0.19.0.0.20270101.0 - 2027-01-01

### Added

- Add README badges for the minimum Emacs version and the current release.
  Version bumps update the release badge.

## 0.19.0.0.20261229.0 - 2026-12-29

### Added

- Add `gemini-web` for sessions and prompts through a signed-in Chrome tab.

### Changed

- Let `-m` select a provider and model together for each invocation, including custom `provider/model` names. Remove the separate provider action from the menu.

## 0.18.1.0.20261221.0 - 2026-12-21

### Fixed

- Restore missing built-in CLI options and the Codex session builder when Emacs retains older provider settings. Keep custom templates and honor the selected Codex profile.
- Show the model and effort overrides for profile launches in the session menu. Display `default` for options supplied by the selected Codex configuration and offer effort choices from the provider's default catalog entry when the configuration supplies the model.

## 0.18.0.0.20261215.0 - 2026-12-15

### Added

- Add named Codex profiles to the session menu and pass the chosen profile to new sessions.

### Changed

- Use `p` for prompts, with an `-i` switch for inline conversations.
- `make major`, `minor`, `patch`, `build`, and `rev` now cut a release from this changelog and open a fresh `Unreleased` section.

## 0.16.1.0.20261213.0 - 2026-12-13

### Changed

- Show explicit Antigravity Orchestrator model names in the model picker.

## 0.16.0.0.20261213.0 - 2026-12-13

### Added

- Add Antigravity as a provider and update the Codex model catalog.

## 0.15.0.0.20261209.0 - 2026-12-09

### Added

- Recover known provider failures once per session or bubble turn, and add `agnostic-llm-doctor`.

### Fixed

- Run version bump regressions from `make test` and support macOS `diff` when highlighting added lines.

Earlier changes are available in the Git history.
