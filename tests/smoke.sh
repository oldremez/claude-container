#!/usr/bin/env bash
# Smoke test, executed INSIDE a container that CI built from an assembled
# variant. Everything here is a claim the template makes about the container it
# produces; if a claim can't be checked from inside, it doesn't belong here.
#
# Run it from the workspace folder. CI ships it inside .devcontainer/, because with
# a volume workspace that is the only directory the container gets from outside.
#
# Usage: /opt/devcontainer/smoke.sh [base|firewall] [volume|bind]
set -uo pipefail

VARIANT="${1:-base}"
WORKSPACE_TYPE="${2:-volume}"
WORKSPACE="$PWD"
FAILED=0

ok()   { echo "  ok    $*"; }
fail() { echo "  FAIL  $*" >&2; FAILED=1; }

check() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else fail "$desc"; fi
}

echo "smoke test: variant=$VARIANT workspace=$WORKSPACE_TYPE ($WORKSPACE) user=$(whoami) uid=$(id -u)"

# --- the agent's own toolchain ---------------------------------------------
check "claude CLI is on PATH" command -v claude
check "node is on PATH" command -v node
check "git is on PATH" command -v git

# --- what postCreate was supposed to have done ------------------------------
if [ -d "$HOME/.claude" ]; then
  ok "config dir $HOME/.claude exists"
  # Writable by us, not root-owned — the state a config dir is left in by an
  # earlier root container, or by a `-v` mount that invented it (gotchas #12).
  if [ -w "$HOME/.claude" ]; then ok "config dir is writable"; else fail "config dir is not writable by $(whoami)"; fi
else
  fail "config dir $HOME/.claude is missing"
fi

if [ "${CLAUDE_CONFIG_DIR:-}" = "$HOME/.claude" ]; then
  ok "CLAUDE_CONFIG_DIR points at the mounted config dir"
else
  fail "CLAUDE_CONFIG_DIR is '${CLAUDE_CONFIG_DIR:-<unset>}', expected $HOME/.claude"
fi

if [ -f "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" ]; then
  ok ".claude.json is inside the config dir (survives rebuilds)"
else
  fail ".claude.json is not in the config dir — prompt history and trust will reset"
fi

if grep -q "hasTrustDialogAccepted" "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" 2>/dev/null; then
  ok "workspace trust pre-accepted"
else
  fail "workspace trust not pre-accepted — project settings will be ignored"
fi

# --- git config (gotchas #32) -----------------------------------------------
if [ -e "$HOME/.gitconfig" ] && ! git config --file "$HOME/.gitconfig" user.email >/dev/null 2>&1; then
  fail "$HOME/.gitconfig exists without an identity — it blocks VS Code from copying the host's"
else
  ok "nothing in the setup created a ~/.gitconfig of its own"
fi
if git config --file "${XDG_CONFIG_HOME:-$HOME/.config}/git/config" --get-all safe.directory >/dev/null 2>&1; then
  ok "safe.directory is set in ~/.config/git/config"
else
  fail "safe.directory is missing from ~/.config/git/config"
fi

# --- bypass permissions -----------------------------------------------------
if [ "$(id -u)" -eq 0 ]; then
  # claude refuses --dangerously-skip-permissions at uid 0 (gotchas #1).
  fail "running as root — bypass-permissions cannot work"
fi
if grep -q "dangerously-skip-permissions" "$HOME/.bashrc" 2>/dev/null; then
  ok "bypass alias installed"
else
  fail "bypass alias missing from ~/.bashrc"
fi

# --- privileges -------------------------------------------------------------
if sudo -n true >/dev/null 2>&1; then
  fail "sudo gives this user root"
else
  ok "sudo does not give this user root"
fi

status_field() { awk -v f="$1:" '$1 == f { print $2 }' /proc/self/status; }
if [ "$VARIANT" = "firewall" ]; then
  # This variant keeps a few capabilities and gives up no-new-privileges; see
  # overlays/firewall/README.md. SYS_ADMIN (bit 21) must be absent regardless.
  if [ $(( 0x$(status_field CapBnd) & (1 << 21) )) -eq 0 ]; then
    ok "CAP_SYS_ADMIN is not available"
  else
    fail "CAP_SYS_ADMIN is available"
  fi
else
  if [ "$(status_field CapBnd)" = "0000000000000000" ]; then
    ok "no capabilities, and none can be gained"
  else
    fail "capability bounding set is $(status_field CapBnd), expected none"
  fi
  if [ "$(status_field NoNewPrivs)" = "1" ]; then ok "no-new-privileges is set"; else fail "no-new-privileges is not set"; fi
fi

# --- workspace and host-executed files (gotchas #29, #30, #33) --------------
check "workspace is writable" test -w "$WORKSPACE"
check "workspace is a git checkout git will work in" git -C "$WORKSPACE" status --short

readonly_dir() {
  if [ ! -d "$1" ]; then
    fail "$1 is missing (run this script from the workspace root)"
  elif touch "$1/.smoke" 2>/dev/null; then
    rm -f "$1/.smoke"
    fail "$1 is writable — it holds code that runs on the host"
  else
    ok "$1 is read-only"
  fi
}
readonly_dir /opt/devcontainer

if [ "$WORKSPACE_TYPE" = "bind" ]; then
  readonly_dir "$WORKSPACE/.devcontainer"
  readonly_dir "$WORKSPACE/.git/hooks"
  # Read-only contents are not enough if the directory can be swapped for another.
  if mv "$WORKSPACE/.devcontainer" "$WORKSPACE/.devcontainer.smoke" 2>/dev/null; then
    mv "$WORKSPACE/.devcontainer.smoke" "$WORKSPACE/.devcontainer"
    fail ".devcontainer can be renamed and replaced"
  else
    ok ".devcontainer cannot be renamed away"
  fi
else
  # Field 4 of mountinfo is the path of the mount's source on its filesystem.
  if awk '$5 == "/workspaces" { print $4 }' /proc/self/mountinfo | grep -q '/volumes/.*/_data$'; then
    ok "/workspaces is a Docker volume, not a host directory"
  else
    fail "/workspaces is not a Docker volume"
  fi
  check "a sibling checkout can be created next to the project" bash -c 'mkdir /workspaces/.smoke-probe && rmdir /workspaces/.smoke-probe'
fi

HOOKS_PATH="$(git config --file "${XDG_CONFIG_HOME:-$HOME/.config}/git/config" core.hooksPath 2>/dev/null)"
if [ -n "$HOOKS_PATH" ]; then
  readonly_dir "$HOOKS_PATH"
  check "the commit-message hook is executable" test -x "$HOOKS_PATH/prepare-commit-msg"
fi

# --- project-files ----------------------------------------------------------
if [ -d /opt/project-files ]; then
  # CI puts this file there before the container exists; nothing in here linked it.
  if [ -e /opt/project-files/.env.ci ]; then
    check "a file present before the start was linked" test -L "$WORKSPACE/.env.ci"
  fi
  check "the shared folder is writable" touch /opt/project-files/.smoke-probe
  /opt/devcontainer/link-files.sh >/dev/null 2>&1
  check "a new file is linked" test -L "$WORKSPACE/.smoke-probe"
  check "git does not see the link" git -C "$WORKSPACE" check-ignore -q .smoke-probe
  # `smoke-build` is the linked directory CI assembles with.
  if [ -L "$WORKSPACE/smoke-build" ]; then
    mkdir -p "$WORKSPACE/smoke-build/sub" && echo x > "$WORKSPACE/smoke-build/sub/out"
    check "build output lands in the shared folder" test -s /opt/project-files/smoke-build/sub/out
    check "git does not see the linked directory" git -C "$WORKSPACE" check-ignore -q smoke-build
    rm -rf "$WORKSPACE/smoke-build/sub"
  else
    fail "the linked directory is not a link"
  fi
  rm -f /opt/project-files/.smoke-probe
  /opt/devcontainer/link-files.sh >/dev/null 2>&1
  check "the link of a deleted file is removed" test ! -L "$WORKSPACE/.smoke-probe"
fi

# --- codex ------------------------------------------------------------------
if [ -n "${CODEX_HOME:-}" ]; then
  check "codex starts" codex --version
  check "codex's directory is writable" test -w "$CODEX_HOME"
  DOCTOR="$(timeout 60 codex doctor 2>/dev/null)"
  if grep -q 'approval Never' <<< "$DOCTOR" && grep -Eq 'filesystem sandbox +unrestricted' <<< "$DOCTOR"; then
    ok "codex runs without its own sandbox and without prompts"
  else
    fail "codex did not take its defaults from /etc/codex/config.toml"
  fi
fi

# --- cache volumes ----------------------------------------------------------
if [ -n "${HISTFILE:-}" ]; then
  # Set only by persist-caches. ~/.npm is the cache path CI assembles with.
  check "shell history directory is writable" test -w "$(dirname "$HISTFILE")"
  check "npm cache is writable" test -w "$HOME/.npm"
fi

# --- firewall ---------------------------------------------------------------
if [ "$VARIANT" = "firewall" ]; then
  check "iptables is installed" command -v iptables
  check "ipset is installed" command -v ipset

  # The policy itself needs root to read, which this user no longer has. The two
  # probes below test what it does instead.
  # Both directions, for the reason spelled out in docs/gotchas.md #10.
  if curl -fsS --max-time 5 https://example.com >/dev/null 2>&1; then
    fail "example.com is reachable — allowlist is not enforced"
  else
    ok "example.com is blocked"
  fi

  if curl -sS --max-time 10 -o /dev/null https://api.anthropic.com/v1/messages 2>/dev/null; then
    ok "api.anthropic.com is reachable"
  else
    fail "api.anthropic.com is unreachable — the agent cannot work"
  fi
fi

echo
if [ "$FAILED" -ne 0 ]; then
  echo "smoke test FAILED" >&2
  exit 1
fi
echo "smoke test passed"
