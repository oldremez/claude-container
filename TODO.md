# TODO

Open work on this template. Remove an entry when it is done; if it taught us
something, the lesson goes to [docs/gotchas.md](docs/gotchas.md).

## Rework how devcontainer configs are managed across repos

Today every target repo gets its own assembled copy of the template, and nothing
carries a later fix to the copies that already exist.

**Decided:**

- No agent runs on the host. This repo's container is the workshop: the agent
  clones a target repo inside it, assembles or updates the config, and pushes.
  The developer reviews the diff before opening it, because `devcontainer.json`
  runs on the host (gotchas #29).
- Volume workspaces (gotchas #33) are the direction for all projects, own ones
  included, moved over one at a time as the trial holds up.
- Repos we cannot commit to get theirs from a separate private repo. Separate,
  because this checkout is shared with the host: a config kept here would take
  effect on the host the moment an agent edits it, with no review.
- Every assembled config has a `template.json` with the template commit, overlays
  and answers, so that an update does not have to guess what was customised.

**On trial: volume mode.** The project is cloned into a Docker volume and the
opened folder holds only the config. The host never sees files the agent wrote,
which settles the git hooks question below for every repo that moves. The cost is
that unpushed work exists only in the volume.

**Next:**

1. Open the trial config and see whether it builds and works in VS Code.
2. If it does, add the mode to `base/` and `SETUP.md`, with tests. `SETUP.md` still
   assumes an agent started inside the target repo on the host.
3. Write the "set up", "update" and "audit" procedures, and generate
   `template.json`.
4. Decide where the config of an own repo lives once its code is in a volume. Kept
   in the project, it sits in a volume the agent can write to, and it is unclear
   which copy VS Code reads on a rebuild. Kept in the configs repo, own and external
   repos work the same way. The second looks simpler.
5. Move one own repo built from the old template, then the rest.

## Decide what to do about git hooks everywhere

**State.** `overlays/git-ai-commit` used to write `core.hooksPath=.githooks` into
the repo's `.git/config`. That file is shared with the host, so git on the host
runs `.githooks/`, which the agent can write to (gotchas #30). Since `eca4023`
the overlay writes to a config file inside the container instead.

**Still open:**

- Repos set up earlier keep the old value, this one included. Unsetting it is not
  enough while they carry the old `62-git-hooks.sh`, which writes it back on the
  next rebuild. Update the snippet first, then unset.
- With the old value gone, commits made on the host get no drafted message.
  Decide whether that matters, and if so where a host-side hook would live so
  that the agent cannot edit it.
- For repos that stay on a bind mount, `.git/hooks` read-only is a partial measure: `.git/config` and `.git/commondir`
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

## Deferred: network control and credentials

- Enforce the egress allowlist from outside the container. That would also let
  the firewall overlay stop using `sudo` and keep `no-new-privileges`.
- Decide what to do about the forwarded SSH agent. The container sees every key
  the host agent offers, and can request signatures with any of them.
