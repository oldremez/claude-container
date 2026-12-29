#!/usr/bin/env bash
# Create the volume mount targets in the image, owned by the remote user.
#
# Runs as root at image BUILD time, the last point where ownership can be set:
# the running container has no capabilities and no working sudo. Docker copies
# the ownership of an existing directory onto a new, empty named volume mounted
# over it. If the directory is missing, the volume is root-owned.
#
# Both paths must be under the user's home. When updateRemoteUserUID remaps the
# uid (Linux hosts), it re-owns the home directory and nothing else, so a
# directory elsewhere would keep the old uid and be unwritable.
set -euo pipefail

USER_NAME="${_REMOTE_USER:?set by the devcontainer CLI}"
USER_HOME="${_REMOTE_USER_HOME:?set by the devcontainer CLI}"

for dir in "$USER_HOME/.commandhistory" "{{PACKAGE_CACHE_DIR}}"; do
  case "$dir" in
    "$USER_HOME"/*) ;;
    *) echo "cache-dirs: $dir is not under $USER_HOME — see the persist-caches README" >&2; exit 1 ;;
  esac
  # As the user, so that intermediate directories (~/.cache) are theirs too.
  su "$USER_NAME" -s /bin/sh -c "mkdir -p '$dir'"
  chown -R "$USER_NAME:$(id -gn "$USER_NAME")" "$dir"
done
