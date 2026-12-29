# TODO

Open work on this template. Remove an entry when it is done; if it taught us
something, the lesson goes to [docs/gotchas.md](docs/gotchas.md).

## Rework how devcontainer configs are managed across repos

Not designed yet. Today every target repo gets its own assembled copy of the
template, and nothing carries a later fix to the copies that already exist. The
git hooks entry below is an example: the fix is in the template, but each repo
set up earlier still needs a manual change.

The next two entries are inputs to this. Decide them as part of it, not one repo
at a time.

## Decide what to do about git hooks everywhere

**State.** `overlays/git-ai-commit` used to write `core.hooksPath=.githooks` into
the repo's `.git/config`. That file is shared with the host, so git on the host
runs `.githooks/`, which the agent can write to (gotchas #30). Since `eca4023`
the overlay writes to the container's global config instead.

**Still open:**

- Repos set up earlier keep the old value, this one included. Unsetting it is not
  enough while they carry the old `62-git-hooks.sh`, which writes it back on the
  next rebuild. Update the snippet first, then unset.
- With the old value gone, commits made on the host get no drafted message.
  Decide whether that matters, and if so where a host-side hook would live so
  that the agent cannot edit it.
- `.git/hooks` read-only is a partial measure: `.git/config` and `.git/commondir`
  can still redirect host git. Decide whether to accept that, or to stop running
  host git in checkouts an agent works in.

To find affected repos, on the host:

```bash
find <projects dir> -path '*/.git/config' -exec grep -il 'hookspath = .githooks' {} +
```

To fix one, after updating its `.devcontainer/postCreate.d/62-git-hooks.sh`:

```bash
git config --local --unset core.hooksPath
```

## Git identity is missing in the container

**Symptom:** `git commit` fails with "Author identity unknown" in this repo's own
container, before and after a rebuild. `~/.gitconfig` exists there, without
`user.name` or `user.email`.

**Suspected cause, unverified:** VS Code copies the host's `~/.gitconfig` only if
the container has none, and `40-git.sh` creates one first by adding
`safe.directory`. To settle it: rebuild once without that line and see whether
the identity appears.

## Deferred: network control and credentials

- Enforce the egress allowlist from outside the container. That would also let
  the firewall overlay stop using `sudo` and keep `no-new-privileges`.
- Decide what to do about the forwarded SSH agent. The container sees every key
  the host agent offers, and can request signatures with any of them.
