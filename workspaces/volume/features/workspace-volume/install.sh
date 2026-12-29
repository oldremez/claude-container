#!/usr/bin/env bash
# Create the workspace directory in the image, writable by the remote user.
#
# Docker copies the content, ownership and mode of an existing directory into a
# new, empty volume mounted over it. Without this the volume is root-owned, and
# the running container has no sudo to correct that (gotchas #31).
#
# World-writable, not just chowned: on a Linux host updateRemoteUserUID changes the
# user's uid AFTER this runs and re-owns only the home directory, so ownership
# alone would leave the workspace unwritable there. The container has one user.
set -euo pipefail

mkdir -p "/workspaces/{{PROJECT_NAME}}"
chown -R "${_REMOTE_USER:?set by the devcontainer CLI}:$(id -gn "$_REMOTE_USER")" /workspaces
chmod 1777 /workspaces
chmod 0777 "/workspaces/{{PROJECT_NAME}}"
