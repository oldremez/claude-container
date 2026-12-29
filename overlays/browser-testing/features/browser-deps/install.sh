#!/usr/bin/env bash
# Install the shared libraries a headless browser needs.
#
# Runs as root at image BUILD time because it uses apt, and the running container
# cannot: it has no working sudo (gotchas #31). The browser itself is downloaded
# later, as the normal user, by postCreate.d/67-browsers.sh.
#
# The workspace is not mounted during a build, so a version cannot be read from
# the project's lockfile. Pin it in the command, to match the project.
set -euo pipefail

{{BROWSER_DEPS_CMD}}
