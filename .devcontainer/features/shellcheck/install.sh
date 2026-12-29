#!/usr/bin/env bash
# Install shellcheck, which the base image does not ship.
#
# CI's `checks` job lints the ASSEMBLED scripts with it (see ci.yml for the
# command). Without it here, a shell mistake passes `npm test` (which only runs
# `bash -n`) and surfaces as a red CI run after the push.
#
# A build-time feature because apt needs root, which the running container
# doesn't have (gotchas #31). Project-specific: not part of the template.
set -euo pipefail

apt-get update -qq
apt-get install -y -qq --no-install-recommends shellcheck >/dev/null
rm -rf /var/lib/apt/lists/*
