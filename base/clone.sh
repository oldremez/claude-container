#!/usr/bin/env bash
# Clones the project and completes the setup. Run by hand in the container's terminal:
#
#   /opt/devcontainer/clone.sh
#
# Only needed when the clone during creation failed, which happens over SSH (gotchas #35). Safe to
# run again: an existing checkout is kept, and the steps after it repeat.
#
# With --remind it only says so, and only while the project is missing. postAttachCommand
# calls it like that every time VS Code connects.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="${WORKSPACE_FOLDER:-/workspaces/{{PROJECT_NAME}}}"

if [ "${1:-}" = --remind ]; then
  [ -e "$PROJECT/.git" ] && exit 0
  cat <<TEXT

  ============================================================
   ONE STEP LEFT: the project is not cloned yet.

   Unlock your SSH agent (1Password), then run in a terminal:

     $SCRIPT_DIR/clone.sh

   and approve the request on the host.
  ============================================================

TEXT
  exit 0
fi

cd "$PROJECT"
BY_HAND=1 "$SCRIPT_DIR/postCreate.sh"
echo "    Open a new terminal to pick up the shell settings."
