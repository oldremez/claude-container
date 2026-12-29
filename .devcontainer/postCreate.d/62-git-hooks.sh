# Point git at the tracked hooks directory.
#
# core.hooksPath is not something a repo can set for you, so it has to be
# re-applied on every container rebuild — which is exactly why it lives here
# rather than in a README step nobody performs twice.
#
# NOT the repo's own config: .git/config is shared with the host over the bind
# mount, so a repo-level setting also makes git ON THE HOST execute .githooks/, a
# directory the agent can write to (gotchas #30).
#
# And NOT --global: that creates ~/.gitconfig, which stops VS Code from copying
# the host's identity and signing settings (gotchas #32). ~/.config/git/config is
# read as well, stays in the container, and yields to a core.hooksPath of the
# developer's own.
#
# The path is relative, so in a mounted sibling repo it resolves to that repo's
# own .githooks/, if it has one.
#
# .githooks/ is TRACKED (unlike .git/hooks/), so the hook is reviewable in PRs
# and shared with everyone who opens the container.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

if [ -d .githooks ]; then
  GIT_TEMPLATE_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/git/config"
  mkdir -p "$(dirname "$GIT_TEMPLATE_CONFIG")"
  git config --file "$GIT_TEMPLATE_CONFIG" core.hooksPath .githooks
  chmod +x .githooks/* 2>/dev/null || true
  echo "    git hooks: core.hooksPath=.githooks (this container only)"

  # A repo-level value wins over this one. Either an earlier version of
  # this snippet wrote it, or a hook manager (husky) owns it. Not removed here:
  # only the user knows which, and the config is theirs.
  LOCAL_HOOKS="$(git config --local core.hooksPath 2>/dev/null || true)"
  if [ -n "$LOCAL_HOOKS" ]; then
    echo "    warning: .git/config also sets core.hooksPath=$LOCAL_HOOKS, which applies on the host too."
    echo "             If this template set it, remove it: git config --local --unset core.hooksPath"
  fi
else
  echo "    warning: .githooks/ not found — the AI commit-message hook is not installed"
fi
