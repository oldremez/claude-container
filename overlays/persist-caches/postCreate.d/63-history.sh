# Persistent shell history.
#
# The volume mounts root-owned on first create, and $HISTFILE pointing at an
# unwritable path fails silently — bash just never saves anything. Claim it,
# then configure append-on-every-command so a container that is stopped rather
# than exited cleanly still keeps its history.
sudo mkdir -p /commandhistory
sudo chown -R "$(id -u):$(id -g)" /commandhistory 2>/dev/null || true
touch /commandhistory/.bash_history

SNIPPET='export PROMPT_COMMAND="history -a"'
if ! grep -qF "$SNIPPET" "$HOME/.bashrc" 2>/dev/null; then
  printf '\n# devcontainer: flush history after every command, not just on clean exit\n%s\n' \
    "$SNIPPET" >> "$HOME/.bashrc"
fi

# The package cache volume has the same first-create ownership problem.
CACHE_DIR="{{PACKAGE_CACHE_DIR}}"
if [ -d "$CACHE_DIR" ]; then
  sudo chown -R "$(id -u):$(id -g)" "$CACHE_DIR" 2>/dev/null || true
fi
