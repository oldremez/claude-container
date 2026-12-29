# Point git at the hooks directory that ships with this config.
#
# core.hooksPath is not something a repo can set for you, so it has to be
# re-applied on every container rebuild — which is exactly why it lives here
# rather than in a README step nobody performs twice.
#
# The hooks are in the config directory, which is mounted read-only, not in the
# project: the agent cannot change what runs on your commits, and a project you do
# not own needs no extra files.
#
# NOT the repo's own config: with a bind-mounted workspace .git/config is shared
# with the host, whose git would then use the setting too (gotchas #30).
#
# And NOT --global: that creates ~/.gitconfig, which stops VS Code from copying
# the host's identity and signing settings (gotchas #32). ~/.config/git/config is
# read as well, stays in the container, and yields to a core.hooksPath of the
# developer's own.
HOOKS_DIR="$SCRIPT_DIR/githooks"
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

if [ -x "$HOOKS_DIR/prepare-commit-msg" ]; then
  GIT_TEMPLATE_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/git/config"
  mkdir -p "$(dirname "$GIT_TEMPLATE_CONFIG")"
  git config --file "$GIT_TEMPLATE_CONFIG" core.hooksPath "$HOOKS_DIR"
  echo "    git hooks: core.hooksPath=$HOOKS_DIR (this container only)"

  # A repo-level value wins over this one. Either a hook manager (husky) owns it,
  # or an earlier version of this snippet wrote it. Not removed here: only the user
  # knows which, and the config is theirs.
  LOCAL_HOOKS="$(git config --local core.hooksPath 2>/dev/null || true)"
  if [ -n "$LOCAL_HOOKS" ]; then
    echo "    warning: .git/config sets core.hooksPath=$LOCAL_HOOKS, so the commit-message hook will not run."
    echo "             If this template set it, remove it: git config --local --unset core.hooksPath"
  fi
else
  echo "    warning: $HOOKS_DIR/prepare-commit-msg is missing or not executable — the hook is not installed"
fi
