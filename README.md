# claude-container

A composable dev container template for **agent-driven development** — the
configuration that makes a coding agent actually usable inside a container:
persistent auth and history, permission prompts off, optional egress firewall,
AI-drafted commit messages, and the two dozen small traps that make each of
those fail silently.

It is a **base layer plus opt-in overlays**, applied by an agent that
interviews you first.

## Use it

From the repo you want to containerize:

> "Set up a dev container for this repo based on the template at
> https://github.com/oldremez/claude-container. Follow its `SETUP.md`."

The agent clones the template somewhere outside the target repo, surveys the repo, asks what it can't infer, assembles
`.devcontainer/`, validates the result, and reports what's left for you to do
by hand. [SETUP.md](SETUP.md) is the whole contract — it is written to be
executed, not skimmed.

## Migrating from `~/claude-configs`

The persisted per-container Claude config now lives under
`~/.claude-containers/<org>/<repo>`; it used to be `~/claude-configs/<org>/<repo>`.
Hidden, one root instead of a document-looking folder at the top of `$HOME` —
and not under `~/.claude`, which Claude Code manages itself.

If you set up a container before this change, move the directory. It holds live
OAuth credentials, so leaving it behind logs you out of every existing
container:

```bash
mv ~/claude-configs ~/.claude-containers
```

**Only run that if `~/.claude-containers` does not exist yet.** If it does, `mv`
nests the old directory inside it instead of merging the two, and still exits 0
([gotchas #28](docs/gotchas.md)). In that case move the entries across one at a
time, checking each destination is free first.

Then update the mount `source=` and the `initializeCommand` path in each
existing `.devcontainer/devcontainer.json` — they must stay identical — and
rebuild. Containers already built against the old path keep working until you
do; nothing is deleted by the rename.

## Layout

```
SETUP.md              THE prompt template. Point an agent here.
CLAUDE.md             Instructions for maintaining THIS repo (not for using the template).
base/                 What every assembled container gets. See base/README.md.
overlays/<id>/
  overlay.json        Manifest: the question to ask, files to copy, fragment to merge
  devcontainer.fragment.json   Merged into devcontainer.json
  postCreate.d/NN-*.sh         Dropped into .devcontainer/postCreate.d/
  README.md           Why this overlay exists and what it costs
docs/gotchas.md       The catalogue of failure modes. The real payload of this repo.
docs/troubleshooting.md  Symptom → cause, for when a container is already misbehaving.
tests/                Drift guards, merge-rule unit tests, in-container smoke test.
.github/workflows/    Lint + build every variant for real.
```

## What base always gives you

Persistent Claude config (auth, history, trust) on a host bind mount, created on
the host by `initializeCommand` before the container exists;
`CLAUDE_CONFIG_DIR` set so `.claude.json` lands inside it; the workspace trust
dialog pre-accepted; bypass-permissions wired in **both** places it has to be;
a pinned `workspaceFolder`; non-root user with UID remapping; no capabilities and
no working `sudo`; `.devcontainer/` and `.git/hooks` read-only; `--init`; and a
`postCreate.d/` runner overlays extend by dropping in a file.

Two of those will surprise you. System packages can only be installed at build
time ([gotchas #31](docs/gotchas.md)), and `.devcontainer/` can only be edited
from the host ([#29](docs/gotchas.md)).

Details and rationale: [base/README.md](base/README.md).

## Overlays

| Overlay | What it adds | Default |
| --- | --- | --- |
| [`firewall`](overlays/firewall/) | Default-deny egress with an allowlist, applied on every start | no |
| [`git-ai-commit`](overlays/git-ai-commit/) | `prepare-commit-msg` hook that drafts messages from the staged diff | **yes** |
| [`sibling-repos`](overlays/sibling-repos/) | Mount a neighbouring repo the project depends on | no |
| [`persist-caches`](overlays/persist-caches/) | Shell history + package cache across rebuilds | **yes** |
| [`mcp-servers`](overlays/mcp-servers/) | Project MCP servers, actually *enabled* | no |
| [`host-secrets`](overlays/host-secrets/) | Forward host env vars without committing them | no |
| [`uv-python`](overlays/uv-python/) | `uv`/`uvx` toolchain, with a pre-warm step | no |
| [`browser-testing`](overlays/browser-testing/) | Headless browser so the agent can run e2e tests | no |

`node tests/build-variant.js --list` prints the same list from the manifests.

## The opinion behind it

**The container is the security boundary, so the agent shouldn't be asked to
justify every `ls`.** Bypass-permissions is on by default. That position is
only honest if the container is actually bounded — which is why base mounts a
*separate* `~/.claude` rather than your host one, why the firewall overlay
exists, why there is no Docker overlay ([#24](docs/gotchas.md)), and why [docs/gotchas.md](docs/gotchas.md) says plainly which controls
stop being meaningful the moment you mount your home directory or hand over the
host Docker socket.

**Every non-obvious line carries its reason.** The comments in
`base/devcontainer.json` aren't decoration; they're the difference between a
future rebuild that keeps working and one that quietly drops a behaviour nobody
remembers asking for. SETUP.md tells the assembling agent to preserve them
verbatim.

## Try it without a target repo

```bash
git clone --depth 1 https://github.com/oldremez/claude-container
cd claude-container
node tests/build-variant.js --out /tmp/demo --overlays firewall,git-ai-commit
cat /tmp/demo/.devcontainer/devcontainer.json
node --test tests/
```

Note that `build-variant.js` is the **CI harness**, not the setup path: it
round-trips through a JSON parser and strips every comment. Real setup goes
through SETUP.md.
