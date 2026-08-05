# Prove Docker actually works for the remote user before an agent depends on it.
#
# The failure this catches: the daemon starts, `docker` is on PATH, but the user
# isn't in the `docker` group yet in THIS shell's credentials, so every call
# fails with "permission denied on /var/run/docker.sock". Surfacing it here —
# once, at create — is much cheaper than an agent hitting it mid-task and
# reporting it as a broken test suite.
if ! command -v docker >/dev/null 2>&1; then
  echo "    warning: docker is not on PATH — is the docker-in-docker feature installed?"
elif docker info >/dev/null 2>&1; then
  echo "    docker ok: $(docker --version)"
else
  echo "    warning: docker is installed but 'docker info' failed as $(whoami)."
  echo "             Usually a docker-group membership that this shell predates —"
  echo "             reopen the container, or check: id -nG"
fi
