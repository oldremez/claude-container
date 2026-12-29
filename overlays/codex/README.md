# codex — OpenAI Codex next to Claude Code

Installs the Codex CLI at a pinned version and the VS Code extension, and keeps the
login and history on the host: in `codex-data/` next to the config with a volume
workspace, in `~/.codex-containers/<org>/<repo>` with `bind`.

## The failure this exists for

Codex runs commands in a sandbox of its own, built with `bwrap`. In this container
that fails, because base takes away what it needs
([gotchas #37](../../docs/gotchas.md)):

```
bwrap: No permissions to create new namespace
```

So the sandbox has to be off, and the container is the boundary. The overlay sets that
in `/etc/codex/config.toml`, the lowest configuration layer. Your own
`~/.codex/config.toml` is not touched and wins over it. `codex doctor` shows the values
in effect.

Do not make the sandbox work by adding capabilities or relaxing seccomp. That weakens
the outer boundary to get an inner one.

## Logging in

```bash
codex login --device-auth
```

Enable device code login in the ChatGPT security settings first. A workspace admin may
have to allow it.

## What it costs

- **Two agents, one user.** Each can read the other's login token and history.
- **No approval prompts**, as with Claude Code. If you declined bypass mode there, set
  `approval_policy = "on-request"` in `features/codex/install.sh` too. Leave
  `sandbox_mode` alone.
- **A project can still set its own values** in a `.codex/config.toml`: the project is
  marked as trusted, and that layer wins over the system one.
- **The CLI does not update itself**, because it is installed as root. Change the
  version and rebuild. The extension has its own copy of the CLI and updates
  separately, so the two can differ.
- About 400 MB in the image.
- With `firewall`, Codex cannot reach its servers until you add them to
  `allowed-domains.txt`: `chatgpt.com`, `auth.openai.com` and, for API keys,
  `api.openai.com`. Unverified as a complete list; blocked lookups during a login show
  what is missing.

Unverified: that the extension follows `approval_policy` and `sandbox_mode` from
`/etc/codex/config.toml`. The documentation says it shares the CLI's configuration.
Asking it to run a command in a new container settles it.

## Instructions for the agent

Codex reads `AGENTS.md`, Claude Code reads `CLAUDE.md`. To keep one set, make
`CLAUDE.md` a single line, `@AGENTS.md`.
