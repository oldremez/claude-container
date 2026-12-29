# Let git work in the checkout, whoever owns it.
#
# safe.directory: with updateRemoteUserUID off, or on a host whose uid doesn't
# match, git refuses to operate on a repo owned by another user ("detected
# dubious ownership"). Every git call an agent makes then fails with an error
# that reads like a permissions bug in your code.
#
# NEVER `git config --global` here, or in any other snippet. VS Code copies the
# host's ~/.gitconfig (identity, signing) into the container AFTER postCreate,
# and only if the container has none. One --global write creates the file, the
# copy is skipped, and every commit fails with "Author identity unknown"
# (gotchas #32).
#
# ~/.config/git/config is git's second user-level file. It does not block the
# copy, and ~/.gitconfig wins where both set a key, so nothing written here can
# override the developer's own settings.
#
# No identity check here either: at this point the copy has not happened, so it
# would warn on every healthy container. Run git-doctor.sh later.
WORKSPACE="${WORKSPACE_FOLDER:-$PWD}"
GIT_TEMPLATE_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/git/config"

mkdir -p "$(dirname "$GIT_TEMPLATE_CONFIG")"
git config --file "$GIT_TEMPLATE_CONFIG" --add safe.directory "$WORKSPACE"

# Not when clone.sh runs this later: by then the copy has happened.
if [ -z "${BY_HAND:-}" ] && [ -e "$HOME/.gitconfig" ]; then
  echo "    note: $HOME/.gitconfig already exists, so VS Code will not copy the host's."
  echo "          Expected if a dotfiles repo or the image provides it. Otherwise find what wrote it (gotchas #32)."
fi
