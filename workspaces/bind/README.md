# bind — the project is a folder on the host

The classic arrangement: you clone the project yourself, it carries its own
`.devcontainer/`, and the container gets the folder as a bind mount.

## When to choose it

Only if something on the host has to see the project's files: a native app build,
a GUI tool, a second editor. Otherwise use [`volume`](../volume/README.md).

## What it costs

The host and the agent share a directory, and the host executes parts of it.
`.devcontainer/` and `.git/hooks` are mounted read-only, which covers the first
completely and the second only partly: `.git/config` has to stay writable, and it
can make host git run any program ([gotchas #29, #30](../../docs/gotchas.md)).
What remains is a rule for you to follow: no host git, and no project scripts on
the host, in a checkout an agent has worked in.

Smaller costs: slower file access on macOS and Windows, `node_modules` that fits
only one of the two platforms (#17), and `.devcontainer/` that can only be edited
from the host.

## Does not work with

A git worktree. There `.git` is a file, `initializeCommand` cannot create
`.git/hooks` under it, and the container does not start. Open the main checkout.

If the project is not a git repo, drop the `.git/hooks` mount and the
`initializeCommand` entry of the fragment.
