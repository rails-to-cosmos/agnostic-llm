# Provider options after an upgrade

Suppose your saved Codex entry in `agnostic-llm-providers` runs an executable
named `wrapper` and defines the profile template as `("--config=%s")`.
The entry predates some other CLI options and contains no interactive session
builder. Choose the `work` profile and model `private` in the session menu and
open a fresh session. Emacs launches `wrapper --model private --config=work`.

The session menu passes the selected profile and model to the interactive
launch. The session command resolves the builder from the saved entry first.
The installed package supplies the Codex builder when that field is absent.
The builder reads the executable from the saved entry. For each semantic
option, the package looks up the configured template first and falls back
to the shipped definition for a missing key. In this example, the model uses
the shipped template and the profile uses the saved template. The builder
shell-quotes each resulting argument before handing the command to the
configured shell.

The shipped definitions are loaded with the package. Option and builder
lookup happen for each command and leave the saved configuration intact.
An older entry that also lacks a profile template gets the shipped
`--profile work` arguments. Choosing `default` passes no profile arguments.

An explicitly empty profile template causes the shipped Codex builder to
report an error before launching a named profile. An explicitly nil builder
keeps generic session handling for launches using the base configuration.
Selecting a named profile in that configuration reports that a session
command builder is required. Updating the saved settings or choosing the base
configuration lets the next launch proceed. A configured builder controls
its own command.

Bubble launches use the same per-option lookup for model, effort, and
permissions. For example, an older Codex entry that has its bubble callback
but lacks the entire option vocabulary still passes the selected model, high
effort, and the requested permission override to `codex exec resume`.
Third-party providers resolve options and builders from their configured entry.

## What the menu displays for a profile launch

If you save a model and effort in Emacs, then choose the `work` profile
with `-P`, the menu shows `Model [default]` and `Effort [default]`.
Select a model with `-m` or an effort with `-e` to show and pass that
override. The menu and the session launch resolve those options from the
same argument values. For a profile launch the selected Codex configuration
supplies any option left at `default`. Choosing the `default` profile
uses the base Codex configuration under the same rules.

The effort picker uses the catalog for an explicitly selected model. When
Codex supplies the model, the picker uses the first model in the provider's
catalog. Emacs uses the catalog for completion and leaves profile TOML
interpretation to Codex.

Clearing the profile selection brings back the saved Emacs defaults.
The menu's prompt bubble still uses its ordinary model and effort settings.

- [Provider registry and launch implementation](../../agnostic-llm.el)
- [Session and bubble regressions](../../test/test-agnostic-llm.el)
- [Multi-backend design](../multi-backend-design.org)
