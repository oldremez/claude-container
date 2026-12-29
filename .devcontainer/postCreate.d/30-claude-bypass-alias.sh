# Make the CLI skip per-command approval prompts in the integrated terminal.
#
# The container is the security boundary; inside it, prompting for every `ls`
# only trains you to hit "yes". This covers the CLI only — the VS Code
# extension spawns its own bundled binary and never sources ~/.bashrc, which is
# what customizations.vscode.settings in devcontainer.json is for.
#
# HARD CONSTRAINT: Claude Code refuses --dangerously-skip-permissions when it
# is running as root (uid 0). The template never sets remoteUser to root, but if
# someone does so by hand the alias makes `claude` fail on every invocation, so
# skip it. The two claudeCode.* VS Code settings have to go as well (gotchas #1).
if [ "$(id -u)" -eq 0 ]; then
  echo "    skipped: running as root — --dangerously-skip-permissions is refused as uid 0"
else
  RC="$HOME/.bashrc"
  ALIAS="alias claude='claude --dangerously-skip-permissions'"
  if ! grep -qF "$ALIAS" "$RC" 2>/dev/null; then
    printf '\n# devcontainer: no per-command prompts (the container is the sandbox)\n%s\n' \
      "$ALIAS" >> "$RC"
  fi
fi
