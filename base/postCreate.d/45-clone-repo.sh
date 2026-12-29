# Clone the project into the workspace volume, the first time only.
#
# On a rebuild the volume already has the checkout, with whatever work is in it.
# It is left exactly as it is, not even fetched.
#
# After the steps that do not need the project (10-40), before those that do.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

CLONE_URL="{{CLONE_URL}}"

if [ -e .git ]; then
  echo "    existing checkout kept, on branch: $(git branch --show-current)"
elif [ -n "$(ls -A)" ]; then
  # Something unexpected is in the volume. Cloning over it could destroy work.
  echo "    error: $PWD is not empty and is not a git checkout; not touching it." >&2
  return 1
else
  ssh=
  case "$CLONE_URL" in
    git@* | ssh://*) ssh=1; echo "    cloning over SSH: approve the request on the host now" ;;
  esac
  # Never prompt: without a terminal, a prompt would hang creation.
  if GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes" git clone --quiet "$CLONE_URL" .; then
    git remote set-url --push origin "{{PUSH_URL}}"
    echo "    cloned $CLONE_URL"
  else
    echo "    error: could not clone $CLONE_URL" >&2
    # During creation the approval request can stay invisible: the clone hangs and then
    # fails, with someone watching (gotchas #35). That is no reason to fail the container.
    # It works from a terminal, so say how. BY_HAND is set by clone.sh.
    if [ -n "$ssh" ] && [ -z "${BY_HAND:-}" ]; then
      "$SCRIPT_DIR/clone.sh" --remind
      # Ends postCreate.sh, successfully. The steps left all need the project.
      exit 0
    fi
    echo "           Over SSH, check that the host's agent is unlocked: ssh-add -l lists its" >&2
    echo "           keys. The image does not have to be rebuilt. Try again in a terminal:" >&2
    echo "             $SCRIPT_DIR/clone.sh" >&2
    return 1
  fi
fi
