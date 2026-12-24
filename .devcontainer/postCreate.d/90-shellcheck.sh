# Install shellcheck, which the base image does not ship.
#
# CI's `checks` job lints the ASSEMBLED scripts with it (see ci.yml for the
# command). Without it here, a shell mistake passes `npm test` (which only runs
# `bash -n`) and surfaces as a red CI run after the push.
#
# Project-specific, hence the 90s range: this is not part of the template.
if ! command -v shellcheck >/dev/null 2>&1; then
  sudo apt-get update -qq
  sudo apt-get install -y -qq shellcheck >/dev/null
fi
echo "    shellcheck $(shellcheck --version | awk '/^version:/ {print $2}')"
