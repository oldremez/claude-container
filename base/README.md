# base/ — the layer every assembled devcontainer starts from

Copied into the config folder, with the placeholders resolved. The chosen overlays are
merged on top. Base alone is a complete config.

```
base/
  devcontainer.json           JSONC — keep the comments, they are the rationale
  postCreate.sh               runs postCreate.d/*.sh in sorted order; overlays add files, never patch this
  git-doctor.sh               run by hand: identity, signing and SSH agent, no approval prompt
  postCreate.d/
    10-claude-config-dir.sh   fail early if the bind-mounted ~/.claude is unwritable
    15-clone-repo.sh          clone the project into the volume, the first time only
    20-claude-trust.sh        pre-accept the workspace trust dialog
    30-claude-bypass-alias.sh CLI alias for --dangerously-skip-permissions (skipped as root)
    40-git.sh                 safe.directory, without touching ~/.gitconfig
    50-project-deps.sh        the project's own install command
  features/workspace-volume/  makes the volume writable for the remote user, at build time
  config-folder.gitignore             becomes .gitignore next to .devcontainer/
  config-folder.vscode-settings.json  becomes .vscode/settings.json next to .devcontainer/
```

## What base gives you, and why each piece is here

| Decision | Why it is in *base* rather than an overlay |
| --- | --- |
| `claude-code` feature | The whole point of the template. |
| Project cloned into a Docker volume | What the agent writes never becomes a file the host can execute. See the next section, including what it costs. |
| Bind-mounted `~/.claude` | Without it, every rebuild logs you out and erases conversation history. There is no version of this template where you don't want it. |
| `initializeCommand` that creates the host side of that mount | The mount is in base, so its host-side prerequisite belongs in base too. `initializeCommand` is the only hook that runs on the host *before* the container is created; every other hook is too late, and a missing source fails the start outright (gotchas #12). |
| `CLAUDE_CONFIG_DIR` set to that same path | Relocates `.claude.json` *into* the mount. Unset, it lands in `$HOME` and prompt/trust state is lost on rebuild anyway — the mount alone is not enough. |
| Trust pre-accept | An untrusted workspace drops project-scoped permissions silently; an unattended agent then blocks on a dialog. |
| `bypassPermissions` (VS Code settings + shell alias) | The container is the boundary. Needs *both* halves — see below. |
| Pinned `workspaceFolder` | The trust entry and all project-scoped settings are keyed by absolute path. |
| `remoteUser` non-root + `updateRemoteUserUID` | Root breaks `bypassPermissions`, and on Linux leaves root-owned files in the directories shared with the host. |
| `--cap-drop=ALL` + `no-new-privileges` | Bypass-permissions is only defensible if the container holds. Without these, the image's passwordless sudo gives any process root (gotchas #26). Costs you `apt-get` after build (gotchas #31). |
| Config mounted read-only at `/opt/devcontainer` | It contains `initializeCommand`, which runs on the host, so the agent must not write it (gotchas #29). It is also the only thing the container gets from the opened folder, so scripts and hooks run from it. |
| `--init` | Agents spawn many short-lived children; without an init they pile up as zombies. |

## The project lives in a volume

You open a folder that contains only a `.devcontainer/`. On first start the container
clones the project into a named volume, and VS Code opens it from there. The host never
has the project's files.

If the project were a folder on the host, the host would run things the agent can write:
git hooks, anything `.git/config` points at, project scripts. Here there is nothing on the
host to run ([gotchas #29, #30](../docs/gotchas.md)). Hook managers such as husky work
normally. It also works for a repo you cannot commit a config to.

### What is on the host

```
github.com/acme/jenga/     the folder you open
  .devcontainer/           the config, in git, read-only in the container
  claude-data/             Claude Code's login, transcripts and history; git-ignored
  codex-data/              the same for Codex, only with the codex overlay; git-ignored
  files/                   only with the project-files overlay; git-ignored
```

`claude-data/` is mounted at `~/.claude`. It is not named `.claude`, because Claude
Code on the host would read that as project settings, and those can run commands.

The container writes to `claude-data/`, so the rule for `files/` holds for it too: use
no terminal and no git inside it on the host ([gotchas #36](../docs/gotchas.md)).
The shipped `.gitignore` and `.vscode/settings.json` cover the accidental cases.

**If the folder you open is a clone of the project itself**, do not put `claude-data/`
in it: a login token has no place there, and the project's own `.gitignore` and VS Code
settings are not yours to replace. Use `~/.claude-containers/<org>/<repo>` instead,
in `initializeCommand` and in the mount, leave those two files out, and record it in
`localChanges`. This repo's own `.devcontainer/` does that, because people open their clone.

### Moving an existing container's data

If it has been elsewhere until now, such as `~/.claude-containers/acme/jenga`: close its
window and stop the container. Then, in the folder with the `.devcontainer/`,
before opening it with the new config:

```bash
test -e claude-data || mv <old directory> claude-data
```

If the container was opened first, `claude-data/` exists and holds a fresh, logged-out
state. The command then does nothing. Look at what is in it, move it aside, and repeat
([gotchas #28](../docs/gotchas.md)).

### What it costs

- **Unpushed work exists in one place**, and Docker housekeeping can remove it
  ([gotchas #33](../docs/gotchas.md)). This is the serious one.
- **The login and history sit in a git-ignored folder.** `git clean -fdx`, or deleting
  the clone of the configs repo, deletes them.
- Host tools do not see the project: no Finder, no second editor, no build that needs the host's
  toolchain, such as Xcode. Build *output* can be shown on the host with
  [`project-files`](../overlays/project-files/).
- The project's files are not in the host's backups.
- A config per project has to live somewhere else, usually a private repo with one
  folder per project.

It does not limit the network, the forwarded SSH agent, or what the agent does
inside the container.

### Public and private repos

A public repo is cloned over HTTPS, so creating the container needs no
credentials and causes no approval prompt. Pushes go over SSH and do.

A private repo needs an SSH `{{CLONE_URL}}`, and the host's agent has to approve during
creation. VS Code offers the forwarded agent to `postCreateCommand` (seen on macOS with
Colima and 1Password). What goes wrong is the timing: the request comes at the end of a
long image build, nobody is looking, and after about a minute the clone fails with
`signing failed … communication with agent failed`. That happened on the first try.

Nothing has to be rebuilt then. Unlock the agent and run the command from the log in the
container's terminal; it clones and completes the remaining steps. Later rebuilds find
the checkout in the volume and ask for nothing.

### The project's own `.devcontainer/`

If the project has one, it arrives with the clone and is ignored: the container was
created from the folder you opened.

### Another repo next to the project

Clone it into `/workspaces/` inside the container, by hand or in a `90-*.sh` snippet. It is
on the same volume. Do not bind-mount a checkout from the host: the host would again have
files that the agent writes.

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

Neither works when the container runs as root (gotchas #1). The template never
sets that up.

## Placeholders

Resolved during setup; `tests/structure.test.js` fails on any that survive.

| Placeholder | Example |
| --- | --- |
| `{{PROJECT_NAME}}` | `jenga` |
| `{{BASE_IMAGE}}` | `mcr.microsoft.com/devcontainers/javascript-node:24-bookworm` |
| `{{REMOTE_USER}}` | `node`, `vscode` |
| `{{VOLUME_PREFIX}}` | `acme-jenga`: owner and repo, lowercase. Prefix of every named volume; must be unique on the machine |
| `{{CLONE_URL}}` | `https://github.com/acme/jenga.git`; SSH for a private repo |
| `{{PUSH_URL}}` | `git@github.com:acme/jenga.git` |
| `{{FORWARD_PORTS}}` | `3000, 5432` (or empty) |
| `{{PROJECT_INSTALL_CMD}}` | `npm ci` |
