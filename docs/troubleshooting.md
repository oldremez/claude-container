# Troubleshooting — symptom → cause

For a container that already exists and is misbehaving. Each row points at the
[gotchas](gotchas.md) entry with the full explanation.

## Auth and history

| Symptom | Likely cause | See |
| --- | --- | --- |
| Logged out after every rebuild | `~/.claude` isn't mounted, or the config dir moved (old `~/claude-configs` vs `~/.claude-containers`) and the new one is a fresh, unauthenticated directory | #4, #12 |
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
| `git` says "detected dubious ownership" | uid mismatch on a bind-mounted repo; needs `safe.directory` | #18 |
| `git commit` fails with an identity error | `user.name`/`user.email` not present in this container | #18 |
| AI commit messages work in the terminal, not the Commit button | `git.useEditorAsCommitInput` is off | #19 |
| Commit hook never fires | `core.hooksPath` not set (it's per-clone and resets on rebuild), or `claude` isn't authenticated | git-ai-commit README |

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
sudo iptables -L OUTPUT -n | head -1     # policy DROP means the firewall is live
git config core.hooksPath           # hooks wired?
```

`tests/smoke.sh` from the template runs a superset of these and prints a
pass/fail line for each — copy it in and run it.
