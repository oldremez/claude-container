# volume — the project is cloned into a Docker volume

You open a folder that contains only a `.devcontainer/`. On first start the
container clones the project into a named volume and VS Code opens it from there.
The host never has the project's files.

This is the default. It is how the claim "the container is the boundary" is made
true for the project's files, instead of being patched for one directory at a time.

## What it closes

With a bind mount, the host runs things the agent can write: git hooks, anything
`.git/config` points at, project scripts. Here there is nothing on the host to run
([gotchas #29, #30](../../docs/gotchas.md)). Hook managers such as husky work
normally, because no host git reads what they write.

It also works for a repo you cannot commit a config to, since the config is not in
the project.

## What is on the host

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
no terminal and no git inside it on the host ([gotchas #36](../../docs/gotchas.md)).
The shipped `.gitignore` and `.vscode/settings.json` cover the accidental cases.

**If the folder you open is a clone of the project itself**, do not put `claude-data/`
in it: a login token has no place there, and the project's own `.gitignore` and VS Code
settings are not yours to replace. Use `~/.claude-containers/<org>/<repo>` for
`{{CLAUDE_CONFIG_HOST_DIR}}`, as with `bind`, and leave those two files out.

### Moving an existing container's data

Close its window and stop the container. Then, in the folder with the `.devcontainer/`,
before opening it with the new config:

```bash
test -e claude-data || mv ~/.claude-containers/acme/jenga claude-data
```

If the container was opened first, `claude-data/` exists and holds a fresh, logged-out
state. The command then does nothing. Look at what is in it, move it aside, and repeat
([gotchas #28](../../docs/gotchas.md)).

## What it costs

- **Unpushed work exists in one place**, and Docker housekeeping can remove it
  ([gotchas #33](../../docs/gotchas.md)). This is the serious one.
- **The login and history sit in a git-ignored folder.** `git clean -fdx`, or deleting
  the clone of the configs repo, deletes them.
- Host tools do not see the project: no Finder, no second editor, no native build.
- The project's files are not in the host's backups.
- A config per project has to live somewhere else, usually a private repo with one
  folder per project.

It does not limit the network, the forwarded SSH agent, or what the agent does
inside the container.

## Public and private repos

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

## The project's own `.devcontainer/`

If the project has one, it arrives with the clone and is ignored: the container was
created from the folder you opened.
