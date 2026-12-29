#!/usr/bin/env bash
# Links every file under /opt/project-files into the project at the same path.
#
# Runs every time VS Code connects. To pick up an added or deleted file without
# reloading the window, run it by hand. Changing a file's contents needs nothing: a
# link always shows the current contents.
#
# It never overwrites or deletes a real file in the project. What it cannot link it
# reports, and still exits 0, because a stray file must not stop the container.
set -euo pipefail

FILES="${PROJECT_FILES_DIR:-/opt/project-files}"
DEFAULT_PROJECT="/workspaces/{{PROJECT_NAME}}"
# Not derived from the current directory, which could be a sibling checkout.
PROJECT="${WORKSPACE_FOLDER:-$DEFAULT_PROJECT}"

warn() { echo "    project-files: warning: $*" >&2; }

[ -d "$FILES" ] || { echo "project-files: $FILES is not mounted; rebuild the container" >&2; exit 1; }
cd "$PROJECT"
git rev-parse --git-dir >/dev/null || { echo "project-files: $PROJECT is not a git checkout" >&2; exit 1; }

# Hide a path from git, in the checkout's private ignore file. A link would only
# expose a path, but a tool can replace the link with a real copy of the secret.
hide_from_git() {
  local rel="$1" exclude pattern
  if git check-ignore -q -- "$rel" 2>/dev/null; then return 0; fi
  exclude="$(git rev-parse --git-path info/exclude)"
  pattern="/$(printf '%s' "$rel" | sed 's/[][*?\\]/\\&/g')"
  mkdir -p "$(dirname "$exclude")"
  grep -qxF -- "$pattern" "$exclude" 2>/dev/null || printf '\n%s\n' "$pattern" >> "$exclude"
  # The project's own .gitignore can un-ignore a path, and it wins.
  git check-ignore -q -- "$rel" 2>/dev/null || warn "$rel is not ignored by git; do not commit it"
}

# Links whose file is gone.
while IFS= read -r -d '' link; do
  [ -e "$link" ] && continue
  rm -- "$link"
  echo "    project-files: removed ${link#./}, its file was deleted"
done < <(find . \( -name .git -o -name node_modules \) -prune -o -type l -lname "$FILES/*" -print0)

linked=0
while IFS= read -r -d '' file; do
  rel="${file#"$FILES"/}"
  if [ "$(readlink -- "$rel" 2>/dev/null)" = "$file" ]; then
    :
  # Literal, because a name may contain pathspec characters, such as [id]. Not set for
  # the whole script: `git check-ignore` refuses to run with it.
  elif git --literal-pathspecs ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then
    warn "$rel is tracked by the project's git; not replaced"
    continue
  elif [ -e "$rel" ] || [ -L "$rel" ]; then
    # Usually a tool that saved by replacing the link, e.g. `sed -i`.
    if [ -f "$rel" ] && [ ! -L "$rel" ] && cmp -s -- "$rel" "$file"; then
      rm -- "$rel"
      ln -s -- "$file" "$rel"
    else
      warn "$rel in the project differs from $file; both kept."
      warn "  Merge them into $file, delete the one in the project, and run this again."
      continue
    fi
  elif ! { mkdir -p -- "$(dirname -- "$rel")" && ln -s -- "$file" "$rel"; }; then
    warn "could not link $rel"
    continue
  fi
  hide_from_git "$rel"
  linked=$((linked + 1))
# .git is skipped so that nothing can be linked into the project's own .git.
done < <(find "$FILES" -name .git -prune -o -type f ! -name .DS_Store -print0)

echo "    project-files: $linked linked"
