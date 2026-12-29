#!/usr/bin/env bash
# Install the Codex CLI and its system-wide defaults.
#
# At image BUILD time, because both need root, which the running container does not
# have (gotchas #31).
set -euo pipefail

# A cache of its own: with an inherited HOME, npm would leave root-owned files in the
# remote user's ~/.npm.
CACHE="$(mktemp -d)"
npm install --global --include=optional --no-audit --no-fund --cache "$CACHE" "@openai/codex@{{CODEX_VERSION}}"
rm -rf "$CACHE"

# /etc/codex/config.toml is the lowest layer: the user's own ~/.codex/config.toml wins
# over it, so nothing here has to be written into a file that belongs to the user.
mkdir -p /etc/codex
cat > /etc/codex/config.toml <<'TOML'
# Written by the dev container (codex overlay). Override in ~/.codex/config.toml.

# Codex's own sandbox cannot start here: it needs a user namespace, and the container
# is not allowed to create one (gotchas #37). The container is the boundary instead.
sandbox_mode = "danger-full-access"

# No prompts, as with Claude Code's bypass mode. "on-request" brings them back.
approval_policy = "never"

# There is no keyring in the container.
cli_auth_credentials_store = "file"

[projects."/workspaces/{{PROJECT_NAME}}"]
trust_level = "trusted"
TOML
chmod 0644 /etc/codex/config.toml
