# Clone the project into the workspace volume, the first time only.
#
# On a rebuild the volume already has the checkout, with whatever work is in it.
# It is left exactly as it is, not even fetched.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

# An SSH agent that asks for approval gives up after a while, about a minute with
# 1Password, and this step comes at the end of a long image build. Say so in the log.
CLONE_URL="{{CLONE_URL}}"
case "$CLONE_URL" in
  git@* | ssh://*) [ -e .git ] || echo "    cloning over SSH: approve the request on the host now" ;;
esac

# safe.directory on the command line: 40-git.sh has not run yet, and on a Linux
# host the directory can belong to another uid.
if [ -e .git ]; then
  echo "    existing checkout kept, on branch: $(git -c safe.directory='*' branch --show-current)"
elif [ -n "$(ls -A)" ]; then
  # Something unexpected is in the volume. Cloning over it could destroy work.
  echo "    error: $PWD is not empty and is not a git checkout; not touching it." >&2
  return 1
# Never prompt: there is no terminal here, so a prompt would hang creation.
elif GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes" git clone --quiet "$CLONE_URL" .; then
  git -c safe.directory='*' remote set-url --push origin "{{PUSH_URL}}"
  echo "    cloned $CLONE_URL"
else
  echo "    error: could not clone $CLONE_URL" >&2
  echo "           For a private repo the host's SSH agent has to be unlocked, and the request" >&2
  echo "           approved in time (gotchas #35). The image does not have to be rebuilt. Run" >&2
  echo "           this in the container's terminal, which also completes the remaining steps:" >&2
  echo "             cd $PWD && $SCRIPT_DIR/postCreate.sh" >&2
  return 1
fi
