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

## What it costs

- **Unpushed work exists in one place**, and Docker housekeeping can remove it
  ([gotchas #33](../../docs/gotchas.md)). This is the serious one.
- Host tools do not see the project: no Finder, no second editor, no native build.
- The project's files are not in the host's backups.
- A config per project has to live somewhere else, usually a private repo with one
  folder per project.

It does not limit the network, the forwarded SSH agent, or what the agent does
inside the container.

## Public and private repos

A public repo is cloned over HTTPS, so creating the container needs no
credentials and causes no approval prompt. Pushes go over SSH and do.

A private repo needs an SSH `{{CLONE_URL}}`, and the host's agent has to approve
during creation. **Unverified:** whether VS Code already offers the forwarded agent
to `postCreateCommand` at that point. If it does not, the clone fails with a message
that says what to run in the terminal, where the agent is known to work. The first
private repo set up this way will settle it.

## The project's own `.devcontainer/`

If the project has one, it arrives with the clone and is ignored: the container was
created from the folder you opened.
