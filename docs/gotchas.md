# Gotchas — the catalogue this template exists to encode

Every entry is a failure that has actually happened, its symptom (what you see,
which is rarely the cause), and where the template handles it. Read this before
changing anything in `base/`.

Ordered by how much time they cost when you don't know about them.

---

## 1. `--dangerously-skip-permissions` is refused as root

**Symptom:** the VS Code extension offers bypass mode; using it errors. Or
every `claude` invocation in the terminal fails immediately after you aliased
it.

**Cause:** Claude Code refuses to skip permissions when running as uid 0.

**Consequence:** a root container silently loses unattended operation. Since
the usual reason people go root is Docker — and the docker-in-docker feature
adds the *non-root* user to the `docker` group anyway — this is almost always a
self-inflicted wound.

**Where:** `base/postCreate.d/30-claude-bypass-alias.sh` detects uid 0 and skips
itself; `overlays/docker-in-docker/root-container.fragment.json` strips the two
VS Code settings via `$unset`.

---

## 2. `CLAUDE_CONFIG_DIR` unset ⇒ `.claude.json` lands off the mount

**Symptom:** you bind-mounted `~/.claude`, yet prompt history and trust state
still reset on every rebuild. Credentials *do* persist, which makes it look
like the mount works.

**Cause:** Claude Code resolves the config **dir** as
`CLAUDE_CONFIG_DIR ?? join(homedir(), ".claude")` but the config **file** as
`join(CLAUDE_CONFIG_DIR || homedir(), ".claude.json")`. With the var unset, the
file goes to `$HOME/.claude.json` — a sibling of the mount, not inside it.

**Where:** `base/devcontainer.json` sets `CLAUDE_CONFIG_DIR` to the same path
the mount targets. Both are needed; neither alone is enough.

---

## 3. The config mount must be the real `$HOME/.claude`

**Symptom:** the interactive session is authenticated, but a subprocess the
agent spawns (a nested `claude -p`, a git hook, a sandboxed tool run) is not.

**Cause:** subprocesses are commonly launched with a minimal environment —
often just `{PATH, HOME}`. They resolve credentials from `$HOME/.claude` and
never see `CLAUDE_CONFIG_DIR`.

**Where:** `base/devcontainer.json`'s mount targets
`/home/{{REMOTE_USER}}/.claude`, not an arbitrary path.

---

## 4. Host bind vs named volume for the config dir

**Symptom:** the config volume is gone — login, history, everything — after
changing a Docker/colima VM setting.

**Cause:** a named volume survives container rebuilds but lives on the Docker
VM's disk image. `colima delete` (required for e.g. a `--vm-type` change), a
Docker Desktop factory reset, or `docker volume prune` destroys it.

**Rule:** irreplaceable data → host bind (accept the slower I/O). Regenerable
data → named volume (take the speed).

**Where:** base uses a bind for `~/.claude`; `overlays/persist-caches` uses
volumes for history and package caches. The asymmetry is deliberate.

---

## 5. Untrusted workspace ⇒ project permissions silently dropped

**Symptom:** `.claude/settings.local.json` allow-entries have no effect; an
unattended run blocks on a dialog nobody sees.

**Cause:** Claude Code ignores project-scoped settings until the workspace is
trusted.

**Where:** `base/postCreate.d/20-claude-trust.sh` pre-accepts it. Note the
entry is keyed by **absolute path**, which is why `workspaceFolder` is pinned
rather than derived.

---

## 6. VS Code extensions are not inherited from the host

**Symptom:** you open the container and the Claude Code extension isn't there.

**Cause:** extensions come from `customizations.vscode.extensions`, plus
whatever the user has configured to auto-install. Nothing is carried over
implicitly.

**Where:** `base/devcontainer.json` lists `anthropic.claude-code`.

---

## 7. Bypass permissions needs *two* independent settings

The extension runs its own bundled binary and never reads your shell config;
the CLI never reads VS Code settings.

- `claudeCode.allowDangerouslySkipPermissions` — makes the mode appear in the UI
- `claudeCode.initialPermissionMode: "bypassPermissions"` — makes conversations *start* in it
- `alias claude='claude --dangerously-skip-permissions'` in `~/.bashrc` — the terminal

Set one and you'll conclude the feature is broken in whichever half you didn't set.

---

## 8. Firewall at create time blocks the container's own setup

**Symptom:** features fail to install; container creation fails in a way that
looks like a network outage.

**Cause:** the firewall was applied in `postCreateCommand`, before/while
features download.

**Also:** iptables rules live in the network namespace and are **lost on every
container stop**. A create-time-only firewall is silently absent after the
first restart — the worst outcome, since you believe you're protected.

**Where:** `overlays/firewall` uses `postStartCommand`, and installs its apt
dependencies at create time (while the network is still open) precisely because
a postStart apt-get would deadlock against the firewall it's installing.

---

## 9. A domain allowlist is an A-record snapshot

**Symptom:** the firewall works, then hours later a request to an allowed host
intermittently times out.

**Cause:** CDN-backed hosts rotate IPs. `ipset` holds the addresses resolved at
start.

**Mitigation:** prefer published CIDR ranges (that's why GitHub is imported
from `api.github.com/meta`); restart to re-resolve; or re-run the script.

---

## 10. A firewall must be verified in both directions

A policy that blocks everything and a policy that blocks nothing both look
"fine" from the outside. `init-firewall.sh` asserts `example.com` is
unreachable **and** `api.anthropic.com` is reachable, and exits non-zero
otherwise. A 401 counts as success — the handshake is what's being tested.

---

## 11. `${localEnv:FOO}` resolves to empty string when unset

**Symptom:** a 401 from some vendor API deep inside an agent run.

**Cause:** no error is raised for a missing host variable. Note also that
GUI-launched VS Code on macOS may not inherit your shell profile at all, so a
variable set in `.zshrc` can be legitimately absent.

**Where:** `overlays/host-secrets/postCreate.d/64-secrets-check.sh` reports
set/unset **by name only** at create time — never the value, since that log
lands in scrollback and screen shares.

---

## 12. A missing bind-mount source: `-v` invents it, `--mount` refuses

**Symptom:** the image builds to completion, and then the container never
starts:

```
docker: Error response from daemon: invalid mount config for type "bind":
bind source path does not exist: /Users/you/.claude-containers/acme/jenga
```

**Cause:** the two Docker mount flags disagree about a source that isn't there.
`-v /host:/ctr` creates it — an empty, root-owned directory, no error. `--mount
type=bind,source=…` refuses and fails the run. The devcontainer CLI emits
`--mount` (`generateMountCommand` in `devcontainers/cli`), so the hard failure
is what you get. The exception is the `wslc` CLI variant, which rewrites mounts
to `-v` and therefore lands you in the silent-empty-directory case instead.

Failing loudly is the better half of this, but it fails *late*: everything
expensive — image pull, feature installs — has already run by then, so it reads
like a broken image rather than a missing directory on your host.

**Where:** base declares `initializeCommand: ["mkdir","-p", <config dir>]`,
which is the only hook that runs on the host before creation (#13), so the
config dir is never the missing source — on any host where that array can be
exec'd, which excludes native Windows (see the caveat on the key itself).
`base/postCreate.d/10-claude-config-dir.sh` still chowns, for a directory some
earlier run left root-owned.

**Where it must NOT be applied:** `overlays/sibling-repos` deliberately does not
`mkdir` its source. Creating an empty directory where a clone belongs
manufactures by hand exactly the failure `-v` causes — a dependency that is
present and empty, which surfaces as broken project behaviour far from its
cause. A missing sibling should fail, loudly, saying what to clone.

---

## 13. `postCreate` runs once; `postStart` runs every start

| Hook | When | Use for |
| --- | --- | --- |
| `initializeCommand` | **on the host**, before the container is created | host-side prerequisites: creating or asserting bind-mount sources |
| `onCreateCommand` | once, earliest, before user config | rarely needed here |
| `updateContentCommand` | on create and on prebuild content updates | dependency install in prebuild setups |
| `postCreateCommand` | once after create | installs, one-time config |
| `postStartCommand` | **every** start | anything in the network namespace or process state — the firewall |
| `postAttachCommand` | every attach | UI-side niceties |

Putting a start-scoped thing in `postCreate` produces the nastiest class of bug
in this list, because it works right up until the first restart.

`initializeCommand` is the odd one out: it is the only row that does not run
inside the container, and the only one available before the container exists.
Anything the *creation* depends on has to live there or it is prose in a setup
document instead of configuration — which is how #12 stayed a manual step here
for as long as it did. It also runs on every `up`, not only on create, so
whatever it does must be idempotent.

---

## 14. `bypassPermissions` is a container-scoped decision

Enabling it says "the container is the security boundary". That's a coherent
position — and it stops being true the moment the container mounts your whole
home directory, shares the host Docker socket, or has unrestricted egress with
credentials in the environment.

If you enable bypass, the honest configuration also: mounts only what the
project needs, keeps a **separate** `~/.claude` from the host's, prefers
docker-in-docker over the host socket, and considers the firewall overlay.

---

## 15. Absolute host paths in `.claude/settings.json` hooks

**Symptom:** every tool call fails, or a hook silently no-ops, for a teammate or
inside the container.

**Cause:** a hook command like `/home/node/.local/bin/thing` — correct in one
environment, absent in the next. Same for `.mcp.json` `command` entries.

**Fix:** bare command names resolved from PATH, or workspace-relative paths.
`overlays/mcp-servers/postCreate.d/65-mcp-check.sh` verifies MCP commands
resolve inside the container at create time.

---

## 16. Declaring an MCP server is not enabling it

`.mcp.json` declares; `enabledMcpjsonServers` in `.claude/settings.json`
enables. Without the second, approval is interactive — so an unattended agent
simply never gets those tools, with no error.

---

## 17. Host-installed `node_modules` on a bind mount

**Symptom:** native module errors, or a test suite that fails only in the
container.

**Cause:** the workspace is bind-mounted, so a `node_modules/` built on the
host's platform comes along with it.

**Where:** `base/postCreate.d/50-project-deps.sh` installs inside the container.
For heavier stacks, consider a named volume over `node_modules/` as well.

---

## 18. Git in a container: ownership and identity

- **`safe.directory`** — a uid mismatch on a bind-mounted repo makes git refuse
  to operate ("detected dubious ownership"), and every git call an agent makes
  fails with a message that reads like a bug in the code.
- **Identity** — `user.name`/`user.email` are usually copied from the host by
  the devcontainer CLI, but not in Codespaces/CI/fresh-volume-home setups. A
  commit then fails outright.
- **Credentials** — the devcontainer CLI forwards git credentials and the SSH
  agent for push/pull. `GITHUB_TOKEN` is only needed for *API* access (`gh`,
  rate limits), not for git itself.

**Where:** `base/postCreate.d/40-git.sh` sets `safe.directory` and warns on a
missing identity.

---

## 19. VS Code's Commit button bypasses `prepare-commit-msg` output

**Symptom:** the AI commit hook works in the terminal, not in the UI.

**Cause:** the Commit button passes its text as `-m`, git reports
`source=message`, and any well-behaved hook bails out rather than clobber an
explicit message.

**Where:** `overlays/git-ai-commit` sets `git.useEditorAsCommitInput: true`.

---

## 20. A commit hook that can fail closed will get disabled

Every bail-out in `prepare-commit-msg` is `exit 0` without touching the message
file, with no `set -e` anywhere. Missing CLI, no network, timeout, empty
response → you get a normal editor. Also note `--no-verify` does **not** skip
`prepare-commit-msg`, which is why a dedicated `NO_AI_COMMIT=1` escape hatch
exists.

---

## 21. Browsers aren't npm packages, and `/dev/shm` is 64MB

**Symptom A:** "Executable doesn't exist at …" — `npm ci` installed the
library, not the browser. An agent reads this as a broken test suite.

**Symptom B:** "Target closed" / "Browser has disconnected" mid-run — Chromium
outgrew Docker's default `/dev/shm`. Presents as flakiness.

**Where:** `overlays/browser-testing` — install step plus `--shm-size=1g`.

---

## 22. First `uvx <tool>` downloads an interpreter

**Symptom:** a tool times out the first time it's used and works ever after —
an unreproducible bug report.

**Where:** `overlays/uv-python/postCreate.d/66-uv-prewarm.sh`, best-effort
(`|| true`) because the tool is optional and a build-time network hiccup must
not fail container creation.

---

## 23. `--init` and zombie processes

Agents spawn a lot of short-lived children. Without an init as PID 1 they
accumulate as defunct processes. Base sets `--init` in `runArgs`; the
docker-in-docker feature sets it independently.

---

## 24. `docker-outside-of-docker` and the bind-mount path trap

Sharing the host's `/var/run/docker.sock` means `-v $PWD:/app` is resolved
against the **host** filesystem. `/workspaces/foo` exists in the devcontainer
and (usually) not on the host, so the volume mounts empty. This is why the
template defaults to docker-in-docker.

---

## 25. Pin your features

`ghcr.io/…/feature:1` floats. Commit `.devcontainer/devcontainer-lock.json` so
a rebuild months later resolves the same feature build. The base image tag
deserves the same discipline — `:24-bookworm`, not `:latest`.

---

## 26. The remote user already has passwordless sudo

**Symptom:** none — which is the problem. It's easy to reason about the
firewall (or any in-container hardening) as if the agent couldn't undo it.

**Cause:** most devcontainer base images ship an `/etc/sudoers.d/<user>` entry
granting the remote user `NOPASSWD: ALL`. Every hardening measure applied
*inside* the container is therefore advisory with respect to a process that
specifically targets it.

**What this means:** in-container controls are guards against accident and
opportunism — a compromised dependency, a mistaken `curl | sh`, an agent
wandering somewhere it shouldn't. Controls that must hold against deliberate
subversion have to live *outside*: the Docker network config, the host
firewall, what you choose to mount.

---

## 27. `claude auth login` cannot be scripted

It's an interactive OAuth flow. `postCreate` can prepare everything else, but
not this. It survives rebuilds only because `~/.claude` is bind-mounted — that
is the whole reason the mount is in `base/` and not an overlay. Its corollary:
a headless/CI container needs `ANTHROPIC_API_KEY` (or a token from
`claude setup-token`) instead, since nobody is there to complete the flow.

---

## 28. `mv old new` nests when `new` already exists

**Symptom:** you ran the documented `mv ~/claude-configs ~/.claude-containers`,
it succeeded, and the container is still logged out once its mount points at the
new location.

**Cause:** `mv` onto an existing directory moves the source *inside* it. The
result is `~/.claude-containers/claude-configs/<org>/<repo>`, a path no mount
references, and the exit code is 0. Setting up any container with the current
template creates `~/.claude-containers`, because `initializeCommand` runs
`mkdir -p` (#12), so anyone who does that before migrating hits this.

**Recovery:** nothing is lost. The old tree is intact one level too deep; move
its entries up individually. Where a destination already exists, look at both
before choosing: each may hold its own live login and history.

**Where:** not handled automatically. The migration notes in `README.md` and
`SETUP.md` state the precondition; nothing checks it for you.
