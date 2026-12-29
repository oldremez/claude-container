# Clone the project into the workspace volume, the first time only.
#
# On a rebuild the volume already has the checkout, with whatever work is in it.
# It is left exactly as it is, not even fetched.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

# safe.directory on the command line: 40-git.sh has not run yet, and on a Linux
# host the directory can belong to another uid.
if [ -e .git ]; then
  echo "    existing checkout kept, on branch: $(git -c safe.directory='*' branch --show-current)"
elif [ -n "$(ls -A)" ]; then
  # Something unexpected is in the volume. Cloning over it could destroy work.
  echo "    error: $PWD is not empty and is not a git checkout; not touching it." >&2
  return 1
# Never prompt: there is no terminal here, so a prompt would hang creation.
elif GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes" git clone --quiet "https://github.com/oldremez/claude-container.git" .; then
  git -c safe.directory='*' remote set-url --push origin "git@github.com:oldremez/claude-container.git"
  echo "    cloned https://github.com/oldremez/claude-container.git"
else
  echo "    error: could not clone https://github.com/oldremez/claude-container.git" >&2
  echo "           For a private repo the host's SSH agent has to be unlocked (gotchas #35). Then run" >&2
  echo "           this in the container's terminal, which also completes the remaining steps:" >&2
  echo "             cd $PWD && $SCRIPT_DIR/postCreate.sh" >&2
  return 1
fi
