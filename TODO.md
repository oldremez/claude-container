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
- Configs live in a separate private repo, for own projects too. With a volume the
  host has no checkout of the project to open. Separate from this repo, because this
  one is public and the folder names list what the developer works on.
- Every assembled config has a `template.json` with the template commit, overlays
  and answers, so that an update does not have to guess what was customised.

**Done:** volume workspaces. Tried on one external repo, then moved into the
template as `workspaces/volume`, the default. `SETUP.md` describes setup, update and
audit from this container. This repo's own container runs on a volume as well, and its
`.devcontainer/` is that config.

**Next:**

1. Record whether a dev server notices an `.env` edit made on the host
   (`overlays/project-files/README.md`, marked unverified). The rest of the overlay is
   confirmed on macOS with Colima, in the trial config, which is now on the
   template's version.
2. If a second project needs its own image (`SETUP.md` Step 2), turn that procedure into
   an overlay for `volume`. It needs a host-visible directory of its own for the mark,
   because it may not depend on `project-files`.
3. Move the other own repos from `bind` to `volume`, one at a time.

## Decide what to do about git hooks everywhere

**State.** `overlays/git-ai-commit` used to write `core.hooksPath=.githooks` into
the repo's `.git/config`. That file is shared with the host, so git on the host
runs `.githooks/`, which the agent can write to (gotchas #30). Since `eca4023`
the overlay writes to a config file inside the container instead.

**Still open:**

- Repos set up earlier keep the old value, including host clones of this one made
  before it moved to a volume. Unsetting it is not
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
