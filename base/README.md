# base/ — the layer every assembled devcontainer starts from

Copy this directory to the target repo's `.devcontainer/`, resolve the
placeholders, then merge in whichever overlays the user chose.

```
base/
  devcontainer.json           JSONC — keep the comments, they are the rationale
  postCreate.sh               runs postCreate.d/*.sh in sorted order; overlays add files, never patch this
  postCreate.d/
    10-claude-config-dir.sh   chown the bind-mounted ~/.claude
    20-claude-trust.sh        pre-accept the workspace trust dialog
    30-claude-bypass-alias.sh CLI alias for --dangerously-skip-permissions (skipped as root)
    40-git.sh                 safe.directory + a warning if git identity is unset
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
| Pinned `workspaceFolder` / `workspaceMount` | The trust entry and all project-scoped settings are keyed by absolute path. |
| `remoteUser` non-root + `updateRemoteUserUID` | Root breaks `bypassPermissions` and leaves root-owned files on host bind mounts. |
| `--init` | Agents spawn many short-lived children; without an init they pile up as zombies. |

## Numbering convention for `postCreate.d/`

| Range | Owner |
| --- | --- |
| `10`–`59` | base |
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

Both are disabled when the container runs as root — see
[../overlays/docker-in-docker/README.md](../overlays/docker-in-docker/README.md).

## Placeholders

Resolved during setup; `tests/structure.test.js` fails on any that survive.

| Placeholder | Example |
| --- | --- |
| `{{PROJECT_NAME}}` | `jenga` |
| `{{BASE_IMAGE}}` | `mcr.microsoft.com/devcontainers/javascript-node:24-bookworm` |
| `{{REMOTE_USER}}` | `node`, `vscode` |
| `{{CLAUDE_CONFIG_HOST_DIR}}` | `${localEnv:HOME}/.claude-containers/acme/jenga` |
| `{{FORWARD_PORTS}}` | `3000, 5432` (or empty) |
| `{{PROJECT_INSTALL_CMD}}` | `npm ci` |
