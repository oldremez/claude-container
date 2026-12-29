# Troubleshooting — symptom → cause

For a container that already exists and is misbehaving. Each row points at the
[gotchas](gotchas.md) entry with the full explanation.

## Auth and history

| Symptom | Likely cause | See |
| --- | --- | --- |
| Logged out after every rebuild | `~/.claude` isn't mounted, or the config dir moved (old `~/claude-configs` vs `~/.claude-containers`) and the new one is a fresh, unauthenticated directory | #4, #12 |
| Logged out after updating a volume config | Claude's data moved to `claude-data/`, and the container was opened before the old directory was moved there | `workspaces/volume` README |
| Logged out after running the `~/claude-configs` migration | `~/.claude-containers` already existed, so `mv` nested the old directory at `~/.claude-containers/claude-configs` | #28 |
| Logged in, but prompt history and trust reset every rebuild | `CLAUDE_CONFIG_DIR` unset — `.claude.json` is landing beside the mount, not in it | #2 |
| Everything vanished after a Docker/colima settings change | config was on a named volume, not a host bind | #4 |
| Interactive session authenticated, spawned subprocess isn't | mount target isn't the real `$HOME/.claude` | #3 |
| `claude` can't log in at all in CI | `claude auth login` is interactive; headless needs `ANTHROPIC_API_KEY` or `claude setup-token` | #27 |

## Permissions and prompts

| Symptom | Likely cause | See |
| --- | --- | --- |
| Every tool call prompts, in the extension | `initialPermissionMode` not set (VS Code settings and the shell alias are separate mechanisms) | #7 |
| Every tool call prompts, in the terminal | the `~/.bashrc` alias isn't installed | #7 |
| Bypass mode is offered but errors when used | container runs as root — the flag is refused at uid 0 | #1 |
| `.claude/settings.local.json` allow-entries do nothing | workspace not trusted | #5 |
| `sudo: The "no new privileges" flag is set` | deliberate; install system packages at build time, through a feature | #26, #31 |
| `sudo` asks for a password, with the firewall overlay | also deliberate: only `init-firewall.sh` may run as root | #26 |
| Unattended run hangs with no output | a trust or permission dialog nobody can see | #5, #1 |

## Network

| Symptom | Likely cause | See |
| --- | --- | --- |
| Container creation fails downloading features | firewall applied at create instead of start | #8 |
| Firewall works, then a host intermittently times out hours later | allowlist is an A-record snapshot; the CDN rotated | #9 |
| Firewall "on" but nothing is blocked after a restart | rules live in the network namespace and are lost on stop; must be `postStartCommand` | #8, #13 |
| `git push` fails but `github.com` is allowlisted | the `api.github.com/meta` CIDR import failed — check the create log for the warning | firewall README |
| `init-firewall.sh` exits non-zero | one of its two verification probes failed; the message says which | #10 |

## Files, mounts, git

| Symptom | Likely cause | See |
| --- | --- | --- |
| Container won't start: `bind source path does not exist` | a bind source is missing on the host — clone the sibling repo; for the config dir, check `initializeCommand` survived into the assembled config and spells the same path as the mount | #12 |
| A mounted sibling repo is empty | someone `mkdir`-ed the missing source instead of cloning it, or the mount went through `-v` (wslc), which invents it | #12 |
| Files created in the container are root-owned on the host | running as root, or `updateRemoteUserUID` off | #1 |
| Container won't start: `mkdir: …/.git/hooks: Not a directory` | the checkout is a git worktree, where `.git` is a file; open the main checkout | #30 |
| "Read-only file system" on `.devcontainer/`, including from `git checkout` or `git pull` | deliberate; make the change on the host | #29 |
| `pre-commit install` or lefthook fails writing a hook | `.git/hooks` is read-only in the container; install on the host | #30 |
| Create log: config dir "is not writable" | a root-owned bind source; `chown` it on the host | #12 |
| Shell history or package cache not persisting | the volume is root-owned; remove it on the host and rebuild | #31 |
| `git` says "detected dubious ownership" | uid mismatch on a bind-mounted repo; needs `safe.directory` | #18 |
| `git commit` fails with "Author identity unknown" | something created `~/.gitconfig` before VS Code could copy the host's, or the container predates the host config. Rebuild; do not set an identity by hand | #32 |
| Host git config changes do not show up in the container | the copy happens once per container; rebuild | #32 |
| Commit fails while signing: `communication with agent failed`, `No private key found`, "Couldn't find key in agent" | the host's SSH agent (1Password) is closed or locked, or does not offer the signing key; run `/opt/devcontainer/git-doctor.sh` | #35 |
| `git push` or `git commit` hangs with no output | an approval prompt is waiting on the host | #35 |
| `Permission denied (publickey)` on a repo you have access to | the host's SSH agent is closed or locked; `ssh-add -l` tells | #35 |
| Creation stops with `could not clone` | private repo, and the approval on the host was missed or the agent was locked; the message says what to run in the terminal, no rebuild needed | #35, `workspaces/volume` README |
| `.env` is missing in a volume workspace, or an edit to it does not reach the host | ignored files are not in a clone; or a tool replaced the link with a real file. Run `/opt/devcontainer/link-files.sh`, it reports both | #36, project-files README |
| A file added to `files/` does not appear in the project | files are linked when VS Code connects. Reload the window, or run `/opt/devcontainer/link-files.sh` | project-files README |
| Codex answers, but every command fails with `bwrap: No permissions to create new namespace` | its own sandbox cannot start in this container | #37, codex README |
| Build output does not show up in `files/` on the host | the directory is not in `LINKED_DIRS`, or a tool replaced the link with a real directory. `/opt/devcontainer/link-files.sh` reports the second | project-files README |
| The project's own `.devcontainer/` has no effect | expected with a volume workspace: the container comes from the folder you opened | `workspaces/volume` README |
| lefthook or pre-commit hooks stopped running | `git-ai-commit` redirects `core.hooksPath`; do not combine them | git-ai-commit README |
| Volume workspace is empty or freshly cloned | the volume was removed, or its name changed in the config | #33 |
| Commits are unexpectedly unsigned | `commit.gpgsign` did not reach the container | #32 |
| `git verify-commit`: allowed signers file missing | affects verification only, not signing | #32 |
| AI commit messages work in the terminal, not the Commit button | `git.useEditorAsCommitInput` is off | #19 |
| Commit hook never fires | `core.hooksPath` is overridden by the repo's config or by your own `~/.gitconfig`, or `claude` isn't authenticated | git-ai-commit README |

## Tools and tests

| Symptom | Likely cause | See |
| --- | --- | --- |
| Native module errors, or tests that only fail in the container | host-built `node_modules` came in over the bind mount | #17 |
| "Executable doesn't exist at …" in e2e tests | the browser binary was never installed; `npm ci` only installs the library | #21 |
| "Target closed" / "Browser has disconnected" mid-run | `/dev/shm` too small | #21 |
| A `uvx` tool times out the first time and works after | first run downloads an interpreter | #22 |
| An MCP server's tools never appear | declared in `.mcp.json` but not in `enabledMcpjsonServers` | #16 |
| An MCP server fails to start | its `command` isn't installed in the container, or is an absolute host path | #15 |
| Defunct processes accumulating | no `--init` | #23 |
| A rebuild months later behaves differently | unpinned feature/image tags | #25 |

## First things to check on any weird container

```bash
id                                  # uid 0? group membership?
echo "$CLAUDE_CONFIG_DIR"           # matches the mount target?
ls -la "$HOME/.claude"              # exists, writable, not root-owned?
grep -c . "$HOME/.claude/.claude.json"   # config file inside the mount?
alias claude                        # bypass alias installed?
curl -sSm5 https://example.com      # must fail if the firewall is live
git config --show-origin core.hooksPath   # hooks wired? and not from .git/config?
/opt/devcontainer/git-doctor.sh         # identity, signing, SSH agent
grep -E 'CapBnd|NoNewPrivs' /proc/self/status   # all zeros and 1, except with the firewall
```

`tests/smoke.sh` from the template runs a superset of these and prints a
pass/fail line for each — copy it in and run it from the workspace folder:
`smoke.sh [base|firewall] [volume|bind]`.
