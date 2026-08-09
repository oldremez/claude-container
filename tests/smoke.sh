#!/usr/bin/env bash
# Smoke test, executed INSIDE a container that CI built from an assembled
# variant. Everything here is a claim the template makes about the container it
# produces; if a claim can't be checked from inside, it doesn't belong here.
#
# Usage: smoke.sh [firewall]
set -uo pipefail

VARIANT="${1:-base}"
FAILED=0

ok()   { echo "  ok    $*"; }
fail() { echo "  FAIL  $*" >&2; FAILED=1; }

check() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else fail "$desc"; fi
}

echo "smoke test: variant=$VARIANT user=$(whoami) uid=$(id -u)"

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

# --- bypass permissions, and its root interaction ---------------------------
if [ "$(id -u)" -eq 0 ]; then
  # As root the alias MUST NOT be installed: the flag is refused at uid 0, so
  # installing it would break every invocation.
  if grep -q "dangerously-skip-permissions" "$HOME/.bashrc" 2>/dev/null; then
    fail "bypass alias installed in a ROOT container (claude refuses the flag as uid 0)"
  else
    ok "bypass alias correctly skipped for root"
  fi
else
  if grep -q "dangerously-skip-permissions" "$HOME/.bashrc" 2>/dev/null; then
    ok "bypass alias installed"
  else
    fail "bypass alias missing from ~/.bashrc"
  fi
fi

# --- firewall ---------------------------------------------------------------
if [ "$VARIANT" = "firewall" ]; then
  check "iptables is installed" command -v iptables
  check "ipset is installed" command -v ipset

  if sudo -n iptables -L OUTPUT -n 2>/dev/null | head -n1 | grep -q "policy DROP"; then
    ok "OUTPUT policy is DROP"
  else
    fail "OUTPUT policy is not DROP — the firewall is not active"
  fi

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

# --- docker -----------------------------------------------------------------
if [ "$VARIANT" = "docker" ]; then
  check "docker is on PATH" command -v docker
  check "docker daemon responds to this user" docker info
fi

echo
if [ "$FAILED" -ne 0 ]; then
  echo "smoke test FAILED" >&2
  exit 1
fi
echo "smoke test passed"
