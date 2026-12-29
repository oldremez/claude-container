# base/ — the layer every assembled devcontainer starts from

Copy this directory to the target repo's `.devcontainer/`, resolve the
placeholders, then merge in one workspace type (`../workspaces/`) and whichever
overlays the user chose. Base alone is not a complete config: it has no
`workspaceMount`.

```
base/
  devcontainer.json           JSONC — keep the comments, they are the rationale
  postCreate.sh               runs postCreate.d/*.sh in sorted order; overlays add files, never patch this
  git-doctor.sh               run by hand: identity, signing and SSH agent, no approval prompt
  postCreate.d/
    10-claude-config-dir.sh   fail early if the bind-mounted ~/.claude is unwritable
    20-claude-trust.sh        pre-accept the workspace trust dialog
    30-claude-bypass-alias.sh CLI alias for --dangerously-skip-permissions (skipped as root)
    40-git.sh                 safe.directory, without touching ~/.gitconfig
    50-project-deps.sh        the project's own install command
```

## What base gives you, and why each piece is here

| Decision | Why it is in *base* rather than an overlay |
| --- | --- |
| `claude-code` feature | The whole point of the template. |
| Bind-mounted `~/.claude` | Without it, every rebuild logs you out and erases conversation history. There is no version of this template where you don't want it. |
| `initializeCommand` that creates the host side of that mount | The mount is in base, so its host-side prerequisite belongs in base too. `initializeCommand` is the only hook that runs on the host *before* the container is created; every other hook is too late, and a missing source fails the start outright (gotchas #12). |
| `CLAUDE_CONFIG_DIR` set to that same path | Relocates `.claude.json` *into* the mount. Unset, it lands in `$HOME` and prompt/trust state is lost on rebuild anyway — the mount alone is not enough. |
| Trust pre-accept | An untrusted workspace drops project-scoped permissions silently; an unattended agent then blocks on a dialog. |
| `bypassPermissions` (VS Code settings + shell alias) | The container is the boundary. Needs *both* halves — see below. |
| Pinned `workspaceFolder` | The trust entry and all project-scoped settings are keyed by absolute path. |
| `remoteUser` non-root + `updateRemoteUserUID` | Root breaks `bypassPermissions` and leaves root-owned files on host bind mounts. |
| `--cap-drop=ALL` + `no-new-privileges` | Bypass-permissions is only defensible if the container holds. Without these, the image's passwordless sudo gives any process root (gotchas #26). Costs you `apt-get` after build (gotchas #31). |
| Config mounted read-only at `/opt/devcontainer` | It contains `initializeCommand`, which runs on the host, so the agent must not write it (gotchas #29). A fixed path lets scripts and hooks run from it with either workspace type. |
| `--init` | Agents spawn many short-lived children; without an init they pile up as zombies. |

## Git identity and signing

Inherited, never configured here. VS Code copies the host's `~/.gitconfig` and
forwards the host's SSH agent; the template's only job is not to get in the way
(gotchas #32). Snippets must not run `git config --global`.

Recommended host-side VS Code User settings, all optional:

| Setting | Why |
| --- | --- |
| `dev.containers.copyGitConfig: true` | the copy itself |
| `dev.containers.gitCredentialHelperConfigLocation: "none"` | do not hand the host's HTTPS git credentials to the container |
| `dev.containers.githubCLILoginWithToken: false` | do not hand over the GitHub CLI token |

They only work in the host's User settings, because the extension reads them
there. The template cannot set them for you.

## Numbering convention for `postCreate.d/`

| Range | Owner |
| --- | --- |
| `10`–`59` | base, and the workspace type |
| `60`–`89` | overlays (each overlay ships its own numbered file) |
| `90`–`99` | project-specific, added by hand after setup |

Snippets are **sourced**, not executed, so they share `$SCRIPT_DIR` and
`$WORKSPACE_FOLDER` and a failure aborts container creation loudly instead of
being swallowed by a subshell.

## The two halves of bypass permissions

They are separate mechanisms and you need both:

- `customizations.vscode.settings.claudeCode.allowDangerouslySkipPermissions`
  makes the mode *appear* in the extension's UI; `initialPermissionMode`
  makes new conversations *start* in it. The extension runs its own bundled
  binary and never reads your shell config.
- The `alias claude='claude --dangerously-skip-permissions'` in `~/.bashrc`
  covers the integrated terminal / CLI, which never reads VS Code settings.

Neither works when the container runs as root (gotchas #1). The template never
sets that up.

## Placeholders

Resolved during setup; `tests/structure.test.js` fails on any that survive.

| Placeholder | Example |
| --- | --- |
| `{{PROJECT_NAME}}` | `jenga` |
| `{{BASE_IMAGE}}` | `mcr.microsoft.com/devcontainers/javascript-node:24-bookworm` |
| `{{REMOTE_USER}}` | `node`, `vscode` |
| `{{CLAUDE_CONFIG_HOST_DIR}}` | `volume`: `${localWorkspaceFolder}/claude-data`. `bind`: `${localEnv:HOME}/.claude-containers/acme/jenga`, because the opened folder is the project |
| `{{VOLUME_PREFIX}}` | `acme-jenga`: owner and repo, lowercase. Prefix of every named volume; must be unique on the machine |
| `{{FORWARD_PORTS}}` | `3000, 5432` (or empty) |
| `{{PROJECT_INSTALL_CMD}}` | `npm ci` |
