# Point git at the tracked hooks directory.
#
# core.hooksPath is per-clone config, not something a repo can set for you, so
# it has to be re-applied on every container rebuild — which is exactly why it
# lives here rather than in a README step nobody performs twice.
#
# .githooks/ is TRACKED (unlike .git/hooks/), so the hook is reviewable in PRs
# and shared with everyone who opens the container.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

if [ -d .githooks ]; then
  git config core.hooksPath .githooks
  chmod +x .githooks/* 2>/dev/null || true
  echo "    git hooks: core.hooksPath=.githooks"
else
  echo "    warning: .githooks/ not found — the AI commit-message hook is not installed"
fi
