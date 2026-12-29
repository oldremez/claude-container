# project-files — `.env` and other untracked files, kept on the host

With a volume workspace the project is a fresh clone, so everything git ignores is
missing: `.env` files, local certificates, small fixtures. This overlay keeps them in
a folder next to the config, laid out like the project:

```
github.com/acme/jenga/
  .devcontainer/          the config, read-only in the container
  files/                  git-ignored, writable in the container
    .env.local            linked to /workspaces/jenga/.env.local
    apps/web/.env         linked to /workspaces/jenga/apps/web/.env
```

The folder is the list. There is nothing to declare per file.

## Build output on the host

The other direction: the project creates files, and an application on the host opens
them, such as a slicer or a browser. Files that appear in the project are not picked up
by the scheme above, so directories are linked as a whole. They are declared, in
`{{LINKED_DIRS}}`: with `build`, the project's `build` is a link to `files/build/`, and
whatever is written there is on the host at once.

- A directory with tracked files, or one that is not empty, is left alone, with a
  warning.
- A tool that deletes and recreates `build` itself, not only its contents, replaces the
  link with a real directory. The next run of the script reports it.
- Every read and write crosses to the host, which is slow for many small files. Do not
  link `node_modules` or a compiler cache.
- The agent decides what is in there. Open the results, do not execute them.

## Day to day

| You | Then |
| --- | --- |
| change a value, on the host or in the container | the other side sees it at once. A dev server may need a restart: file change events from a macOS host may not reach the container (unverified) |
| add or delete a file | it is linked or unlinked the next time VS Code connects (reload or reopen the window), or now with `/opt/devcontainer/link-files.sh` |
| create a file inside the container | put it in `/opt/project-files/<path>` and run the script. A file created only in the project stays in the volume |
| delete the volume or rebuild | the files are untouched and are linked again |

Apart from those directories, only files are linked. Symlinks in `files/` are ignored.

## What it will not do

- **Replace a file that differs.** It keeps both and warns each time it runs. The usual
  cause is a tool that saves by replacing the file, such as `sed -i`: the link becomes
  a real file, and that edit is only in the volume. An identical copy is replaced by
  a link.
- **Replace a file tracked by the project's git.**
- **Leave a linked path visible to git.** A path the project does not ignore is added
  to `.git/info/exclude`, in the volume only.

## What it costs

- **No backup.** `files/` is ignored by the configs repo. `git clean -fdx` there
  deletes it, and so can the agent. Keep the values in a password manager.
- **The agent can read all of it**, and without `firewall` it can send it anywhere.
  Use development keys with minimal rights.
- **It gives the container a writable directory on the host**, which volume
  workspaces otherwise avoid. Nothing on the host runs its contents by itself, with
  one exception: git. A repository planted in `files/` runs a command of its choice
  when git is used inside it ([gotchas #36](../../docs/gotchas.md)). So:
  - do not `cd` into `files/` on the host. Many shell prompts run git;
  - edit the files in the container, or on the host in an editor without git
    integration. The first version is safe to write with anything: no agent has
    been there yet;
  - keep the `.vscode/settings.json` that the volume workspace ships. It turns git off in the VS Code window
    of the config folder. It does not cover a window opened on the whole configs repo.
- Some tools refuse symlinks or copy the link instead of the file, for example a
  Docker build context.
- On first creation the links appear after the project's install command. An install
  script that needs `.env` fails or does without it.

## With 1Password

Optional. Keep a template with references next to `.devcontainer/`, for example
`.env.local.tpl` with `RPC_KEY=op://Dev/jenga-rpc/key`, and fill it in on the host:

```bash
op inject -i .env.local.tpl -o files/.env.local
```

Run it by hand. In `initializeCommand` it would ask for approval at every start. The
result is still a plain-text file on the host. If the agent has already been at
work, check first that the output path is not a symlink: the command would write
wherever it points.

## Not for

One or two variables: [`host-secrets`](../host-secrets/) keeps them out of any file.
Large datasets the agent should not change: add a separate mount ending in
`,readonly`. `bind` workspaces: the project folder on the host already has the files.
