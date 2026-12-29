# Stop here if Codex could not keep its login: it would ask again after every rebuild.
if [ ! -w "$CODEX_HOME" ]; then
  echo "    error: $CODEX_HOME is not writable by $(whoami). Fix its owner on the host." >&2
  return 1
fi
echo "    $(codex --version 2>/dev/null || echo 'codex does not start')"
