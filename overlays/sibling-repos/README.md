# sibling-repos — mounting a repo the project depends on

For projects whose runtime dependency is another checkout: a data repo, a
shared library you edit in lockstep, a monorepo neighbour outside the
workspace root.

## The two things that go wrong

**1. A missing source directory silently becomes an empty one.** Docker creates
the bind source if it doesn't exist — root-owned and empty. Nothing errors; the
project just behaves as if the dependency has no content. Clone the sibling on
the host before the first `devcontainer up`, and if a project mysteriously sees
no data, check `ls -la` on the mount target first.

**2. The host path in `.env` is wrong inside the container.** Rather than
maintaining a second env file, set the container path in `containerEnv`:
`.env`-style loaders don't override an already-set variable, so the container
value wins automatically and the host `.env` stays valid on the host.

## Separate git repos means separate commits

A mounted sibling is a full checkout with its own history. An agent working in
the container can commit to both — which is usually what you want for a
data/code split, and is a surprise if you expected one atomic commit. Say so
explicitly in the project's agent instructions (`CLAUDE.md` / `AGENTS.md`).
