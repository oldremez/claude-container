# Persistent shell history.
#
# HISTFILE pointing at an unwritable path fails silently — bash just never saves
# anything. The cache-dirs feature gives both volumes the right owner at build
# time; check that it worked, since nothing in here could fix it (no sudo).
#
# A volume created before the feature existed keeps the owner it already has.
for dir in "$(dirname "$HISTFILE")" "{{PACKAGE_CACHE_DIR}}"; do
  if [ ! -w "$dir" ]; then
    echo "    warning: $dir is not writable by $(whoami) — history or package installs will not persist."
    echo "             On the host, remove that volume and rebuild: docker volume rm <name>"
  fi
done

# Append on every command, so a container that is stopped rather than exited
# cleanly still keeps its history.
SNIPPET='export PROMPT_COMMAND="history -a"'
if ! grep -qF "$SNIPPET" "$HOME/.bashrc" 2>/dev/null; then
  printf '\n# devcontainer: flush history after every command, not just on clean exit\n%s\n' \
    "$SNIPPET" >> "$HOME/.bashrc"
fi
