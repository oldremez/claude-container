# Check that the bind-mounted Claude config dir is usable.
#
# devcontainer.json's initializeCommand creates the host directory as the host
# user, so the usual case is already correct. The case it can't cover is a
# directory left root-owned by an earlier root container, or by a `-v`-style
# mount that invented it (gotchas #12). Every later write (credentials, history,
# .claude.json) then fails with EACCES.
#
# This used to repair ownership with `sudo chown`. The container has no working
# sudo any more (gotchas #26), so the repair has to happen on the host. Stop
# here with the command, rather than fail later in a snippet that looks
# unrelated.
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

if [ ! -d "$CLAUDE_DIR" ]; then
  echo "    warning: $CLAUDE_DIR does not exist — is the host bind mount configured?"
elif [ ! -w "$CLAUDE_DIR" ]; then
  echo "    error: $CLAUDE_DIR is not writable by $(whoami) (uid $(id -u))." >&2
  echo "           It is a bind mount, so fix the owner on the HOST, then rebuild:" >&2
  echo "             sudo chown -R \"\$(id -u):\$(id -g)\" <the mount's source directory>" >&2
  return 1
fi
