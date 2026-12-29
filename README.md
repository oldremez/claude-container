# claude-container

A composable dev container template for **agent-driven development** — the
configuration that makes a coding agent actually usable inside a container:
persistent auth and history, permission prompts off, optional egress firewall,
AI-drafted commit messages, and the small traps that make each of those fail
silently.

It is a **base layer and opt-in overlays**, applied by an agent that interviews you
first.

## Use it

Once this is set up, no agent runs on your machine. One container, the workshop, has a
clone of this repo and an agent that prepares the configs of all other projects.

1. Create an empty private repo for your configs, and clone it on your machine.
2. Set up the workshop, once. It is a config like any other, with this repo as its project,
   so it is made the same way: give an agent this repo and step 3 with this repo's URL.
   That first time there is no workshop yet, so the agent runs wherever you have one.
3. Ask the agent in the workshop:

   > "Set up a dev container for https://github.com/acme/jenga, following SETUP.md.
   > Configs go to `<your configs repo>`."

4. Review what it pushed. `devcontainer.json` runs on your machine before any
   container exists, so read `initializeCommand`, `mounts` and `runArgs`.
5. Pull, open `github.com/acme/jenga` from the configs repo in VS Code, and choose
   "Reopen in Container". The project is cloned inside.

The same agent brings an existing config up to date, or lists which ones have fallen
behind. [SETUP.md](SETUP.md) is the whole contract — it is written to be executed,
not skimmed.

## Where things live

| | Where | Why |
| --- | --- | --- |
| The project | in a Docker volume, cloned by the container | the host never executes what the agent writes ([gotchas #30](docs/gotchas.md)) |
| Its config | in your configs repo, one folder per project | it runs on the host, so you review it first ([#34](docs/gotchas.md)) |
| Claude's login and history | `claude-data/` next to the config, git-ignored | they survive a rebuild and the loss of the Docker VM |

The price is that **unpushed work exists only in the volume** ([#33](docs/gotchas.md)), and
that programs on the host do not see the project. [base/README.md](base/README.md) has the
details, including how to move Claude's data from an older location.

The containers never use the host's own `~/.claude`, and need no Claude Code on the host.

This template used to offer a bind-mounted project folder as well. It was removed because
its protection was only partial. The last commit that has it is `1f5648e`.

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
the project cloned into a
Docker volume; a pinned `workspaceFolder`; non-root user with UID remapping; no capabilities and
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
| [`persist-caches`](overlays/persist-caches/) | Shell history + package cache across rebuilds | **yes** |
| [`mcp-servers`](overlays/mcp-servers/) | Project MCP servers, actually *enabled* | no |
| [`project-files`](overlays/project-files/) | Keep `.env`, other untracked files and build output on the host, linked into the project | no |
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
exists, why the project lives in a volume ([#30](docs/gotchas.md)), why there is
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
npm test
```

Note that `build-variant.js` is the **CI harness**, not the setup path: it
round-trips through a JSON parser and strips every comment. Real setup goes
through SETUP.md.
