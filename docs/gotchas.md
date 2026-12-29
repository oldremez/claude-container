# Gotchas — the catalogue this template exists to encode

Most entries are failures that have actually happened: the symptom (what you see,
which is rarely the cause), the cause, and where the template handles it. A few
are ways out of the container that nobody has been hit by yet; those say
"Symptom: none visible". Read this before changing anything in `base/`.

Numbers are stable identifiers, referenced from code and other docs. They are not
a ranking, and a new entry goes at the end.

## Where the project's files live decides which of these apply

There are two ways to give a container its workspace. Several entries below exist
only because of the first one.

| | **Bind mount** | **Volume** |
| --- | --- | --- |
| The project is | a folder on the host, shared with the container | cloned into a Docker volume; the host has no copy |
| You open in VS Code | the project folder | a folder holding only the config |
| In the template | `workspaces/bind` | `workspaces/volume`, the default |
| Host executes agent-written files (#29, #30) | possible, only partly prevented | no path for it: the host never sees them. `project-files` opens a narrow one (#36) |
| Untracked files such as `.env` (#36) | already there | not in the clone |
| Host-built `node_modules` (#17), foreign ownership (#18), missing or root-owned source (#12) | apply | do not apply to the project; #12 still applies to the Claude config mount |
| Unpushed work after losing the Docker VM's data (#33) | safe on the host | **gone** |
| Host tools (Finder, another editor, host git) | work | do not see the project |

Everything else applies to both. In particular neither one limits what the agent
can send over the network, sign or push (#14, #18), and in both the config itself
runs on the host when you open it (#34).

---

## 1. `--dangerously-skip-permissions` is refused as root

**Symptom:** the VS Code extension offers bypass mode; using it errors. Or
every `claude` invocation in the terminal fails immediately after you aliased
it.

**Cause:** Claude Code refuses to skip permissions when running as uid 0.

**Consequence:** a root container silently loses unattended operation. Since
the usual reasons people go root (Docker, installing packages) both have
alternatives (#24, #31), this is almost always a self-inflicted wound.

**Where:** `base/postCreate.d/30-claude-bypass-alias.sh` detects uid 0 and skips
itself. No variant sets `remoteUser` to root. If you do it by hand, also delete
the two `claudeCode.*` settings, or the UI offers a mode that errors on use.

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

**Cause:** a named volume survives container rebuilds but lives with the Docker
VM's data. What destroys it:

- `docker volume prune -a`, if no container uses the volume at that moment.
  Without `-a`, only anonymous volumes go (since API 1.42; older versions removed
  named ones too).
- `colima delete --data`. Plain `colima delete` is documented to keep container
  data since v0.9.0; before that it did not. Not tested here.
- A Docker Desktop factory reset.

**Rule:** data that exists nowhere else → host bind (accept the slower I/O).
Data with another copy → named volume (take the speed). A package cache has
another copy in the registry. A project checkout has one on the forge, but only
up to the last push (#33).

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
`base/postCreate.d/10-claude-config-dir.sh` stops creation if the directory is
unwritable, which is what an earlier root-owned one looks like. It cannot repair
it: there is no sudo in the container (#26), so the `chown` is yours to run on the
host.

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
| `postAttachCommand` | every time VS Code connects, also to a container that was never stopped | anything that should follow a window reload — the `project-files` links |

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
project needs, keeps a **separate** `~/.claude` from the host's, gives the
container no Docker access of either kind (#24), drops capabilities and setuid
(#26), keeps host-executed files read-only (#29), and considers the firewall
overlay.

What remains open even then: the kernel is shared with the host (or with
Docker's VM), project files you run on the host are agent-controlled (#30) unless
the workspace is a volume, and VS Code forwards your SSH agent (#18, #35).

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
host's platform comes along with it. The reverse happens too: after the container
installs, the same directory is broken for the host. With a volume workspace
there is only ever one platform.

**Where:** `base/postCreate.d/50-project-deps.sh` installs inside the container.
For heavier stacks, consider a named volume over `node_modules/` as well.

---

## 18. Git in a container: ownership and identity

- **`safe.directory`** — a uid mismatch on a bind-mounted repo makes git refuse
  to operate ("detected dubious ownership"), and every git call an agent makes
  fails with a message that reads like a bug in the code.
- **Identity** — the VS Code extension copies the host's `~/.gitconfig` into the
  container, unless something created one there first (#32). The standalone
  `devcontainer` CLI has no such step, so in CI there is no identity and a commit
  fails outright.
- **Credentials** — the VS Code extension forwards the SSH agent, and by default
  also installs a helper that hands over the host's HTTPS git credentials. The
  agent in the container can use both. To keep the SSH agent only, set
  `"dev.containers.gitCredentialHelperConfigLocation": "none"` in the host's User
  settings. `GITHUB_TOKEN` is only needed for *API* access (`gh`,
  rate limits), not for git itself.

**Where:** `base/postCreate.d/40-git.sh` sets `safe.directory`.
`/opt/devcontainer/git-doctor.sh` reports on identity, signing and the agent.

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
accumulate as defunct processes. Base sets `--init` in `runArgs`.

---

## 24. Docker access from the container is host access

**Symptom:** none, until something in the container uses it. The test suite
needs `docker`, adding it works, and the container quietly stops being a
boundary.

**Cause:** both ways of providing it give the boundary away.

- **`docker-in-docker`** needs `--privileged`: every capability, no default
  seccomp or AppArmor profile, and access to host devices. Root in such a
  container has a realistic route to the host, or to Docker's VM on macOS and
  Windows.
- **`docker-outside-of-docker`** mounts the host's `/var/run/docker.sock`.
  Anything that can reach it can start a container that mounts the host's `/`.
  It also has a path trap: `-v $PWD:/app` is resolved against the **host**
  filesystem, where `/workspaces/foo` usually does not exist, so the volume
  mounts empty.

**Where:** the template offers neither. It had a `docker-in-docker` overlay,
removed because it cannot coexist with bypass-permissions and the claim that the
container is the boundary (#14).

**What to do instead:** run the compose stack on the host yourself and connect
to it over the network, or give the project its own VM and use Docker freely
inside that.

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
granting the remote user `NOPASSWD: ALL`. On a Linux host without user-namespace
remapping, root in the container is also uid 0 on the host, held back only by
the container's restrictions.

**Where:** base sets `securityOpt: ["no-new-privileges"]`, under which setuid
binaries no longer raise privileges. The sudoers entry is still in the image and
has no effect:

```
sudo: The "no new privileges" flag is set, which prevents sudo from running as root.
```

Base also sets `--cap-drop=ALL`, so a process that did reach uid 0 would have no
capabilities to use.

**The exception:** the `firewall` overlay needs sudo to apply its rules, so it
removes `no-new-privileges`, adds some capabilities back, and deletes the blanket
sudoers entry in favour of one that names a single script.

**What this does not cover:** a kernel vulnerability, or anything the agent can
do without root — which includes reading the workspace, using the Claude login,
and sending data out.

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

**Where:** the migration notes in `README.md` and `SETUP.md` state the precondition;
nothing checks it for you. The command for `claude-data/`, in `workspaces/volume`,
tests for the target first.

---

## 29. `.devcontainer/` is code that runs on the host

**Symptom:** none visible. An agent edits `devcontainer.json`, and the next time
you open the container something runs on your machine, as you.

**Cause:** `initializeCommand` executes on the **host**, on every start (#13),
and the workspace is a writable bind mount. `mounts` and `runArgs` in the same
file are as bad: they can mount your home directory or ask for `--privileged` on
the next rebuild.

**Where:** base mounts the config read-only at `/opt/devcontainer`, and everything
runs from there. `workspaces/bind` also mounts it read-only over the workspace's own
`.devcontainer/`. Being a mount point, that cannot be renamed away and replaced: it
fails with "Device or resource busy".

**What it costs with a bind mount:** `.devcontainer/` can only be changed from the
host. In the container an edit fails with "Read-only file system", and so does a `git
checkout`, `git pull` or `git stash` that touches those files. Do that operation
on the host. An agent that maintains configs works on a separate clone inside its
own container and pushes the result; it does not need the host, or this mount.

**What it does not cover:**

- The agent can commit a change to `.devcontainer/` without touching the working
  tree, or push one to a branch. Review diffs to this directory before you check
  them out and reopen the container (#34).
- A `.devcontainer.json` in the project root is a valid config location as well,
  and the root is writable. The CLI prefers `.devcontainer/devcontainer.json` when
  both exist (checked with 0.93.0), so it has no effect while that file is there.
  It does take effect in a project whose config lives elsewhere, even if you mount
  an empty read-only `.devcontainer/` over it. That is one reason not to pair an
  external config with a bind-mounted project.

**With a volume workspace** the opened folder contains only the config, and it is
mounted read-only. The agent has no writable path to anything the host reads.

---

## 30. Host git runs code the agent can write

**Symptom:** none visible. You run `git status` or `git commit` on the host, in a
checkout an agent has worked in, and a program from that checkout runs as you.

**Cause:** `.git/` is shared over the bind mount, and git treats much of it as
trusted configuration. Each of these was checked with git 2.56:

| Written by the agent | What host git does |
| --- | --- |
| `.git/hooks/*` | runs it on commit, push, checkout |
| `core.hooksPath` in `.git/config` | runs hooks from any directory, ignoring `.git/hooks` |
| `core.fsmonitor` in `.git/config` | runs a program on a plain `git status` |
| `.git/commondir` | reads config and hooks from another directory, with `.git/config` untouched |

An editor that runs git in the background triggers the `git status` case without
you typing anything.

**Where:** `workspaces/bind` mounts `.git/hooks` read-only. **That blocks the first row only.**
It stops hooks from being installed there by accident or by a simple attack, not
by one aimed at git. Making all of `.git/` read-only would close the rest, and
would also stop the agent from committing.

`overlays/git-ai-commit` used to write `core.hooksPath=.githooks` into
`.git/config`, which made host git execute an agent-writable directory. It now
writes to `~/.config/git/config` in the container (#32), and the hook itself ships in
the read-only config. A checkout set up before that change
still has the old value: run `git config --local --unset core.hooksPath` on the
host.

**What the hooks mount costs:** tools that install into `.git/hooks`
(`pre-commit install`, lefthook) fail inside the container. Run them on the host.

**What actually closes it:** a volume workspace. The host has no `.git` to run git
in, hook managers can write their config freely, and nobody has to remember a
rule. The price is #33.

With a bind mount it takes discipline instead: no git on the host in that
checkout. Commit in the container, and review and merge from a separate clone or
on the forge. The same reasoning covers anything else you run on the host from
the workspace: `package.json` scripts, a `Makefile`, `.vscode/tasks.json`.

---

## 31. `apt-get install` has to happen at build time

**Symptom:** `sudo: The "no new privileges" flag is set`, from a `postCreate`
snippet, from `npx playwright install --with-deps`, or from an agent that wants a
missing tool. As root through `docker exec -u root`, apt fails as well, on
`setgroups` or `chown`: there are no capabilities to do it with.

**Cause:** base disables privilege escalation and drops all capabilities (#26).
Both apply to the running container. Image builds are unaffected.

**Fix:** put system packages in a feature. Either a published one, or a local one
in the repo:

```
.devcontainer/features/<id>/devcontainer-feature.json   { "id": "<id>", "version": "1.0.0", "name": "…" }
.devcontainer/features/<id>/install.sh                  runs as root, at build time
```

and reference it as `"./features/<id>": {}` under `features`. The directory name
and the `id` have to match. The workspace is not mounted during a build, so
`install.sh` cannot read project files.

Ownership has the same constraint: a named volume mounted over a directory that
is missing from the image comes up root-owned, and `chown` is no longer available
to fix it. Create the directory in the image, as the remote user, under its home.
Docker copies the ownership only into an **empty** volume, so correcting the image
later does not repair a volume that already has content.

**Where:** `overlays/browser-testing/features/browser-deps`,
`overlays/persist-caches/features/cache-dirs`,
`workspaces/volume/features/workspace-volume`.

---

## 32. `git config --global` in `postCreate` costs you the host's git identity

**Symptom:** `git commit` fails with "Author identity unknown" in a freshly built
container, although the host is configured and
`dev.containers.copyGitConfig` is on. Rebuilding does not help. If you sign
commits, that configuration is missing too, so once someone "fixes" the identity
by hand, commits go out unsigned.

**Cause:** the VS Code extension copies the host's `~/.gitconfig` after
`postCreateCommand`, and skips the copy if the file already exists
([vscode-remote-release#11023](https://github.com/microsoft/vscode-remote-release/issues/11023),
open; the container log says `/home/node/.gitconfig exists`). Any
`git config --global` during creation creates that file. This template did it
itself, to set `safe.directory`, and then again for `core.hooksPath`.

**Where:** snippets write to `~/.config/git/config` with `--file`. Git reads it
as a second user-level file, it does not block the copy, and `~/.gitconfig` wins
where both set a key. A test fails on any other form.

Moving the writes to `postStartCommand` also avoids the skip, but it edits the
developer's inherited file instead of leaving it alone.

**Do not fix it by** setting an identity in the container, passing
`-c user.email=…`, or using `--no-gpg-sign`. Each produces a commit that is not
what the developer's configuration asks for, and hides the cause.

**When the copy happens:**

| Event | `~/.gitconfig` in the container |
| --- | --- |
| First creation, or rebuild | new container, no file; copied from the host after `postCreate` |
| Stop and start, or reconnect | the container's existing file is kept; later host changes do not arrive |
| Host config changed, or the container was built by an older template | stale until you rebuild |

**Signing over SSH** needs more than the config: the forwarded agent has to offer
the key, `user.signingkey` has to mean something in the container (the public key
itself as `key::ssh-ed25519 …`, not a host path), and `gpg.ssh.program` must not
point at a host binary. VS Code copies the allowed signers file as well.
`/opt/devcontainer/git-doctor.sh` checks all of it without requesting a signature.

---

## 33. In a volume workspace, unpushed work exists in one place

**Symptom:** the project is empty, or freshly cloned, after some Docker
housekeeping. Commits, branches and uncommitted changes that were never pushed are
gone.

**Cause:** the checkout lives in a named volume and nowhere else. A container
rebuild keeps it, which makes it feel as durable as a folder. It is not: #4 lists
what removes it. One command can take the work of every project at once.

This inverts the rule in #4 on purpose. A checkout is only "data with another
copy" up to the last push, and the volume is worth it because it closes #30.

**What to do:** push work-in-progress branches, daily if need be. Check for
unpushed work before any Docker cleanup:

```bash
git status --short; git stash list; git log --branches --not --remotes --oneline
```

**Also:** volume names are global to the Docker host. Two configs that use the
same name share one checkout, silently. Include the owner, not just the project:
`<owner>-<repo>-workspaces`.

**Where:** `workspaces/volume/postCreate.d/15-clone-repo.sh` clones only into an empty
directory, and never fetches or resets a checkout that is there. Nothing backs the
volume up for you.

---

## 34. A config written in a container still runs on the host

**Symptom:** none visible. It is tempting to conclude that the agent which writes
your dev container configs is contained, because it runs in one.

**Cause:** its output is not. `devcontainer.json` is read on the host before any
container exists. `initializeCommand` executes there, `mounts` decides which host
directories are handed over, and `runArgs` can ask for `--privileged`. Whoever
influences the file influences the host, and that includes the target repo: its
README and agent instructions are input to the agent that surveys it.

**What to do:**

- Put a review between the agent and the host. The agent pushes; you read the diff,
  then pull. `initializeCommand`, `mounts`, `runArgs`, `features` and
  `securityOpt` are the lines that matter. A new `install.sh` runs as root, but in
  the image build, not on the host.
- Do not keep live configs in a checkout that the agent's container mounts
  writable. An edit would reach the host with no step in between. This is why
  external configs have a repo of their own.
- When surveying someone else's repo, read it. Do not install its dependencies or
  run its scripts in the container that writes your configs.

**Where:** a working rule; nothing enforces it.

---

## 35. A closed or waiting SSH agent looks like something else

**Symptom:** one of two, both seen from inside a container that worked an hour ago:

- `Permission denied (publickey)`, sometimes after `signing failed … communication
  with agent failed`. Reads like lost access to the repo.
- `git push` or `git commit` hangs with no output. Reads like a network problem.

**Cause:** the container has no keys. Every signature is made by the agent on the
host, through a forwarded socket. In the first case that agent (1Password) is
closed or locked. The socket still exists in the container, so checking for
`SSH_AUTH_SOCK` proves nothing. In the second it is waiting for an approval that
nobody has noticed, and git prints nothing while it waits.

**What to do:** `ssh-add -l`. An error means the host's agent is down: open and
unlock it. A list of keys means it is up, so look for the approval prompt on the
host. Listing keys did not ask for approval with 1Password.

For an agent working unattended: say that an approval is coming before you commit
or push, use a timeout, and stop after a failed attempt. A retry loop trains the
person to approve prompts without reading them, and that prompt is the only thing
between the container and your GitHub account.

**Where:** `/opt/devcontainer/git-doctor.sh` distinguishes a missing, unreachable,
empty and working agent.

---

## 36. A volume workspace has no `.env`, and sharing one opens a way back to the host

**Symptom:** the project worked in a bind-mounted container, and in a volume one it
starts without its configuration. Or `.env` was mounted into the container by itself,
and now saving it fails with "Device or resource busy", or an edit on the host never
shows up inside.

**Cause:** a clone has only what git tracks. As for the mount: a bind mount of a
single file is bound to that file, not to its name. Many tools save by writing a new
file and renaming it over the old one. In the container that rename is refused; on
the host it succeeds, and the container keeps the old file.

**What to do:** mount a directory and link the files from it.

**What it opens:** the directory is writable from the container, so the agent can put
anything there, including a git repository. A repository's config can name a command
(`core.fsmonitor`) that git runs on a plain `git status`. Checked with git: `git
status` in the *enclosing* repo runs nothing as long as the directory is ignored; in
the directory itself it runs the command. You do not have to type it: shell prompts
do, and VS Code by default looks for repositories in subfolders and around open files.

The same holds for `claude-data/`, Claude Code's own directory, which the container has
to write to. Only its place changed: under `~/.claude-containers` it was equally
writable, but not below a folder you open in VS Code.

**Where:** `workspaces/volume` ignores both directories in a `.gitignore` the container
cannot write to, and turns VS Code's git off for the config folder's window.
`overlays/project-files` mounts `files/` and links from it. The rest is a rule for the
person: do not work inside `files/` or `claude-data/` on the host.

---

## 37. Codex cannot start its own sandbox in a hardened container

**Symptom:** Codex starts and answers, but the commands it runs fail:

```
bwrap: No permissions to create new namespace, likely because the kernel does not
allow non-privileged user namespaces.
```

**Cause:** Codex wraps commands in a sandbox built with `bwrap`, which needs a new user
namespace. Creating one is refused in a container that has no capabilities; `unshare -U`
fails the same way. The kernel setting the message suggests is not the reason:
`kernel.unprivileged_userns_clone` was 1 where this was observed.

**What to do:** switch the inner sandbox off (`sandbox_mode = "danger-full-access"`) and
rely on the container. The name sounds worse than it is here: without the setting there
is no working sandbox either, only failing commands. Giving the container the
capabilities or a looser seccomp profile would trade the outer boundary for the inner
one.

**Where:** `overlays/codex` sets it in `/etc/codex/config.toml`, which the user's own
`~/.codex/config.toml` overrides.

---

## 38. An image can loosen the container that is built on it

**Symptom:** none. The container has a privilege or a host mount that is not in its
`devcontainer.json`.

**Cause:** dev container settings can also come from the image, in a label named
`devcontainer.metadata`. Published images and features use it for harmless things. The
[specification](https://containers.dev/implementors/spec/) allows `privileged`, `capAdd`,
`securityOpt` and `mounts` in it too, and they are added to yours: `privileged` is on if
either side turns it on, lists are joined. `--cap-drop=ALL` in your config does not
protect against that. `initializeCommand` cannot come from the label.

It matters when an agent can edit the `Dockerfile` the image is built from. The build
itself does not show the host to the commands it runs; the label is what reaches further.

**What to do:** inspect the built image, not the `Dockerfile`. The label can be inherited
from the base image, and text can be written to avoid a search. Refuse the image if
`docker image inspect --format '{{json .Config}}'` shows the label. Refuse `OnBuild`
entries as well, since they run in the build on top and could add it there.

This does not make the image trustworthy, only no more dangerous than the agent already
is inside the container. Taken from the specification, not tried with a hostile image.

**Where:** `SETUP.md` Step 2, "When the project needs its own image". No overlay ships it.
