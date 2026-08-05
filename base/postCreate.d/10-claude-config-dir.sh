# Claim the bind-mounted Claude config dir.
#
# If the host directory did not exist at `devcontainer up` time, the Docker
# daemon creates it root-owned and every later write (credentials, history,
# .claude.json) fails with EACCES. Best-effort: on an already-correct virtiofs
# mount chown legitimately fails, and postCreate.sh runs under `set -e`, so a
# harmless failure must not abort container creation.
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

if [ ! -d "$CLAUDE_DIR" ]; then
  echo "    warning: $CLAUDE_DIR does not exist — is the host bind mount configured?"
else
  sudo chown -R "$(id -u):$(id -g)" "$CLAUDE_DIR" 2>/dev/null || true
fi
