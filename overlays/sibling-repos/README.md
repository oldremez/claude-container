# sibling-repos — mounting a repo the project depends on

For projects whose runtime dependency is another checkout: a data repo, a
shared library you edit in lockstep, a monorepo neighbour outside the
workspace root.

**`bind` workspaces only.** With a volume workspace the opened folder is not next to
your other checkouts, and bind-mounting one would give the host files that the agent
writes again. Clone the neighbour into `/workspaces/` inside the container instead,
next to the project. It is on the same volume.

## The two things that go wrong

**1. A missing source directory stops the container from starting.** The
devcontainer CLI mounts with `--mount`, which refuses to create a source that
isn't there: `bind source path does not exist`, raised at start, after the image
has finished building. Clone the sibling on the host before the first
`devcontainer up`.

Do not answer that error with `mkdir`. Base creates its own Claude config
directory that way — via `initializeCommand` — because an empty config dir is
exactly the correct initial state. A sibling repo is the opposite: an empty
directory in place of a checkout converts a precise start-time error into a
dependency that is present and has no content, and the project then misbehaves
somewhere far away from the cause. If a mounted sibling looks wrong, `ls -la`
the mount target first. See [gotchas #12](../../docs/gotchas.md).

**2. The host path in `.env` is wrong inside the container.** Rather than
maintaining a second env file, set the container path in `containerEnv`:
`.env`-style loaders don't override an already-set variable, so the container
value wins automatically and the host `.env` stays valid on the host.

## Separate git repos means separate commits

A mounted sibling is a full checkout with its own history. An agent working in
the container can commit to both — which is usually what you want for a
data/code split, and is a surprise if you expected one atomic commit. Say so
explicitly in the project's agent instructions (`CLAUDE.md` / `AGENTS.md`).
