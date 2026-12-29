# claude-container

A composable dev container template for **agent-driven development** — the
configuration that makes a coding agent actually usable inside a container:
persistent auth and history, permission prompts off, optional egress firewall,
AI-drafted commit messages, and the two dozen small traps that make each of
those fail silently.

It is a **base layer, a workspace type and opt-in overlays**, applied by an agent
that interviews you first.

## Use it

No agent has to run on your machine. This repo's own dev container is the workshop:

1. Clone this repo, open it in VS Code, and choose "Reopen in Container". The
   container clones the repo again, into a Docker volume, and works there. Your clone
   on the host only supplies the config: edits to it do not show up inside, and the
   agent cannot change it.
2. Create an empty private repo for your configs, and clone it on your machine.
3. Ask the agent in the container:

   > "Set up a dev container for https://github.com/acme/jenga, following SETUP.md.
   > Configs go to `<your configs repo>`."

4. Review what it pushed. `devcontainer.json` runs on your machine before any
   container exists, so read `initializeCommand`, `mounts` and `runArgs`.
5. Pull, open `github.com/acme/jenga` from the configs repo in VS Code, and choose
   "Reopen in Container". The project is cloned inside.

The same agent brings an existing config up to date, or lists which ones have fallen
behind. [SETUP.md](SETUP.md) is the whole contract — it is written to be executed,
not skimmed.

## Where the project's files live

| | [`workspaces/volume`](workspaces/volume/) (default) | [`workspaces/bind`](workspaces/bind/) |
| --- | --- | --- |
| Project files | in a Docker volume, cloned by the container | in a folder on the host |
| Host can execute what the agent writes | no | yes, partly prevented |
| Unpushed work survives losing the Docker VM's data | **no** | yes |
| Config lives in | a separate configs repo | the project |

## Where Claude's login and history live

With a volume workspace, in `claude-data/` next to the `.devcontainer/`, git-ignored.
Containers set up before that keep them in `~/.claude-containers/<org>/<repo>`; how to
move them is in [`workspaces/volume`](workspaces/volume/README.md). With `bind` they stay
in the home directory, because the folder you open is the project.

The containers never use the host's own `~/.claude`, and need no Claude Code on the host.

## Migrating from `~/claude-configs`

For `bind` workspaces, the persisted per-container Claude config lives under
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
workspaces/<type>/    volume or bind: where the project's files live. Exactly one is chosen.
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
no working `sudo`; the config read-only at `/opt/devcontainer`; `--init`; and a
`postCreate.d/` runner overlays extend by dropping in a file.

Two of those will surprise you. System packages can only be installed at build
time ([gotchas #31](docs/gotchas.md)), and the container cannot edit its own
config ([#29](docs/gotchas.md)).

Details and rationale: [base/README.md](base/README.md).

## Overlays

| Overlay | What it adds | Default |
| --- | --- | --- |
| [`firewall`](overlays/firewall/) | Default-deny egress with an allowlist, applied on every start | no |
| [`git-ai-commit`](overlays/git-ai-commit/) | `prepare-commit-msg` hook that drafts messages from the staged diff | **yes** |
| [`sibling-repos`](overlays/sibling-repos/) | Mount a neighbouring repo the project depends on (`bind` only) | no |
| [`persist-caches`](overlays/persist-caches/) | Shell history + package cache across rebuilds | **yes** |
| [`mcp-servers`](overlays/mcp-servers/) | Project MCP servers, actually *enabled* | no |
| [`project-files`](overlays/project-files/) | Keep `.env`, other untracked files and build output on the host, linked into the project (`volume` only) | no |
| [`codex`](overlays/codex/) | OpenAI Codex as a second agent, with a persisted login | no |
| [`host-secrets`](overlays/host-secrets/) | Forward host env vars without committing them | no |
| [`uv-python`](overlays/uv-python/) | `uv`/`uvx` toolchain, with a pre-warm step | no |
| [`browser-testing`](overlays/browser-testing/) | Headless browser so the agent can run e2e tests | no |

`node tests/build-variant.js --list` prints the same list from the manifests.

## The opinion behind it

**The container is the security boundary, so the agent shouldn't be asked to
justify every `ls`.** Bypass-permissions is on by default. That position is
only honest if the container is actually bounded — which is why base mounts a
*separate* `~/.claude` rather than your host one, why the firewall overlay
exists, why the project lives in a volume by default ([#30](docs/gotchas.md)), why there is
no Docker overlay ([#24](docs/gotchas.md)), and why [docs/gotchas.md](docs/gotchas.md) says plainly which controls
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
