#!/usr/bin/env bash
# Check that commits made in this container will carry the right identity and
# can be signed. Run it by hand when a commit or push fails:
#
#   /opt/devcontainer/git-doctor.sh
#
# Read-only, and never asks the SSH agent for a signature, so it does not
# trigger an approval prompt (Touch ID, hardware key). It lists the agent's
# public keys, nothing more. That means it cannot prove signing works, only that
# everything signing needs is in place.
#
# Not wired to a lifecycle hook: before VS Code has copied the host's config
# every check would fail, and a locked agent is not a reason to block a start.
set -uo pipefail

FAILED=0
ok()   { echo "  ok    $*"; }
warn() { echo "  warn  $*"; }
fail() { echo "  FAIL  $*"; FAILED=1; }
hint() { echo "        $*"; }
get()  { git config --get "$1" 2>/dev/null; }
origin() { git config --show-origin --get "$1" 2>/dev/null | cut -f1; }

echo "git-doctor: user=$(whoami) HOME=$HOME"

# --- identity ----------------------------------------------------------------
for key in user.name user.email; do
  if [ -n "$(get "$key")" ]; then
    ok "$key = $(get "$key")  ($(origin "$key"))"
  else
    fail "$key is not set"
    IDENTITY_MISSING=1
  fi
done
if [ -n "${IDENTITY_MISSING:-}" ]; then
  if [ -e "$HOME/.gitconfig" ]; then
    hint "$HOME/.gitconfig exists without an identity. VS Code copies the host's file only"
    hint "when the container has none, so something created this one first, or the container"
    hint "predates your host config. Rebuild the container (gotchas #32)."
  else
    hint "Nothing was copied from the host. In VS Code, check the User setting"
    hint "dev.containers.copyGitConfig and that the host has a ~/.gitconfig, then rebuild."
    hint "The standalone devcontainer CLI does not copy it at all."
  fi
fi

# These win over every config file, silently.
for var in GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_CONFIG_GLOBAL; do
  if [ -n "${!var:-}" ]; then warn "$var is set and overrides git config"; fi
done

# --- signing -----------------------------------------------------------------
AGENT_KEYS=""
AGENT_STATE="none"
if [ -n "${SSH_AUTH_SOCK:-}" ]; then
  AGENT_KEYS="$(timeout 10 ssh-add -L 2>/dev/null)"
  case $? in
    0) AGENT_STATE="ready" ;;
    1) AGENT_STATE="empty" ;;
    *) AGENT_STATE="unreachable" ;;
  esac
fi

agent_hint() {
  case "$AGENT_STATE" in
    none)        hint "SSH_AUTH_SOCK is not set: no agent is forwarded into this shell." ;;
    unreachable) hint "The forwarded agent does not answer." ;;
    empty)       hint "The agent returned no keys." ;;
    ready)       hint "The agent works but does not offer this key." ;;
  esac
  hint "Check on the HOST that the agent (1Password, ssh-agent) is running and unlocked."
}

FORMAT="$(get gpg.format)"; FORMAT="${FORMAT:-openpgp}"
SIGNING_KEY="$(git config --type=path --get user.signingkey 2>/dev/null)"

if [ "$(git config --type=bool --get commit.gpgsign 2>/dev/null)" != "true" ]; then
  warn "commit signing is not enabled in git config"
  hint "If you expect signed commits, the host's config did not arrive. See above."
elif [ "$FORMAT" = "ssh" ]; then
  ok "commit signing is on, format ssh  ($(origin commit.gpgsign))"

  PROGRAM="$(get gpg.ssh.program)"; PROGRAM="${PROGRAM:-ssh-keygen}"
  if command -v "$PROGRAM" >/dev/null 2>&1; then
    ok "signing program found: $PROGRAM"
  else
    fail "gpg.ssh.program is '$PROGRAM', which does not exist in the container"
    hint "Typical for a host path such as 1Password's op-ssh-sign. Unset it on the host to use ssh-keygen."
  fi

  # A literal key ("key::ssh-ed25519 AAAA…", or without the prefix) or a path.
  PUBKEY=""
  case "$SIGNING_KEY" in
    "")          if [ -n "$(get gpg.ssh.defaultKeyCommand)" ]; then
                   warn "user.signingkey is not set; gpg.ssh.defaultKeyCommand decides (not run here)"
                 else
                   fail "user.signingkey is not set"
                 fi ;;
    key::*)      PUBKEY="${SIGNING_KEY#key::}" ;;
    ssh-*)       PUBKEY="$SIGNING_KEY" ;;
    *)           if [ -f "$SIGNING_KEY.pub" ]; then PUBKEY="$(cat "$SIGNING_KEY.pub")"
                 elif [ -f "$SIGNING_KEY" ] && ! grep -q "PRIVATE KEY" "$SIGNING_KEY"; then PUBKEY="$(cat "$SIGNING_KEY")"
                 elif [ ! -f "$SIGNING_KEY" ]; then
                   fail "user.signingkey is a file that does not exist here: $SIGNING_KEY"
                   hint "On the host, set it to the public key itself: key::ssh-ed25519 AAAA…"
                 fi ;;
  esac
  if [ -n "$PUBKEY" ]; then
    # Compare type and key only; the trailing comment differs between sources.
    if printf '%s\n' "$AGENT_KEYS" | awk '{print $1, $2}' | grep -qxF "$(printf '%s' "$PUBKEY" | awk '{print $1, $2}')"; then
      ok "the SSH agent offers the signing key"
    else
      fail "the SSH agent does not offer the signing key"
      agent_hint
    fi
  fi

  # Needed to VERIFY signatures, not to make them.
  SIGNERS="$(git config --type=path --get gpg.ssh.allowedSignersFile 2>/dev/null)"
  if [ -z "$SIGNERS" ]; then
    warn "gpg.ssh.allowedSignersFile is not set: git cannot verify SSH signatures here"
  elif [ -r "$SIGNERS" ]; then
    ok "allowed signers file: $SIGNERS"
  else
    warn "allowed signers file is missing: $SIGNERS (signing works, verification does not)"
  fi
else
  PROGRAM="$(get "gpg.$FORMAT.program")"
  PROGRAM="${PROGRAM:-$(get gpg.program)}"
  if [ -z "$PROGRAM" ]; then
    if [ "$FORMAT" = "x509" ]; then PROGRAM="gpgsm"; else PROGRAM="gpg"; fi
  fi
  if command -v "$PROGRAM" >/dev/null 2>&1; then
    ok "commit signing is on, format $FORMAT, program $PROGRAM (key availability not checked)"
  else
    fail "commit signing is on, but '$PROGRAM' does not exist in the container"
  fi
fi

# --- repo-level surprises ----------------------------------------------------
LOCAL="$(git config --local --name-only --get-regexp '^(user\.|commit\.gpgsign|gpg\.|core\.hookspath)' 2>/dev/null | sort -u | paste -sd' ' -)"
if [ -n "$LOCAL" ]; then
  warn "set in this repo's .git/config, overriding your own: $LOCAL"
fi
WANT_HOOKS="$(git config --file "${XDG_CONFIG_HOME:-$HOME/.config}/git/config" --get core.hooksPath 2>/dev/null)"
if [ -n "$WANT_HOOKS" ] && [ "$(get core.hooksPath)" != "$WANT_HOOKS" ]; then
  warn "core.hooksPath is '$(get core.hooksPath)', so the hooks in $WANT_HOOKS do not run"
fi

# --- push authentication -----------------------------------------------------
case "$AGENT_STATE" in
  ready) ok "SSH agent answers with $(printf '%s\n' "$AGENT_KEYS" | grep -c .) key(s)" ;;
  *)     warn "no usable SSH agent; only matters for SSH remotes and SSH signing"; agent_hint ;;
esac
HELPERS="$(git config --show-origin --get-all credential.helper 2>/dev/null | cut -f1 | sort -u | paste -sd' ' -)"
if [ -n "$HELPERS" ]; then
  ok "HTTPS credential helper configured in: $HELPERS"
else
  ok "no HTTPS credential helper"
fi

echo
if [ "$FAILED" -ne 0 ]; then
  echo "git-doctor: problems found. Fix them on the host or rebuild. Do not work around"
  echo "            them with a made-up identity or --no-gpg-sign." >&2
  exit 1
fi
echo "git-doctor: configuration looks complete"
