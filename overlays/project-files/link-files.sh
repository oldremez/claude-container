#!/usr/bin/env bash
# Links every file under /opt/project-files into the project at the same path, and
# the directories in LINKED_DIRS as a whole.
#
# Runs every time VS Code connects. To pick up an added or deleted file without
# reloading the window, run it by hand. Changing a file's contents needs nothing: a
# link always shows the current contents.
#
# It never overwrites or deletes a real file in the project. What it cannot link it
# reports, and still exits 0, because a stray file must not stop the container.
set -euo pipefail

FILES="${PROJECT_FILES_DIR:-/opt/project-files}"
# Directories linked as a whole, relative to the project. For build output that is
# wanted on the host: files the project creates there end up in $FILES.
read -r -a LINKED_DIRS <<< "${PROJECT_LINKED_DIRS-{{LINKED_DIRS}}}"
DEFAULT_PROJECT="/workspaces/{{PROJECT_NAME}}"
# Not derived from the current directory, which could be a sibling checkout.
PROJECT="${WORKSPACE_FOLDER:-$DEFAULT_PROJECT}"

warn() { echo "    project-files: warning: $*" >&2; }

[ -d "$FILES" ] || { echo "project-files: $FILES is not mounted; rebuild the container" >&2; exit 1; }
cd "$PROJECT"
# If the clone failed during creation, clone.sh is run by hand, and runs this again.
if [ -z "$(ls -A)" ]; then echo "    project-files: the project is not cloned yet"; exit 0; fi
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

is_linked_dir() {
  local d
  for d in "${LINKED_DIRS[@]}"; do [ "$1" = "$d" ] && return 0; done
  return 1
}

# Links whose file is gone, and directory links that are no longer configured.
while IFS= read -r -d '' link; do
  if [ -d "$link" ]; then
    is_linked_dir "${link#./}" && continue
  elif [ -e "$link" ]; then
    continue
  fi
  rm -- "$link"
  echo "    project-files: removed the link ${link#./}"
done < <(find . \( -name .git -o -name node_modules \) -prune -o -type l -lname "$FILES/*" -print0)

linked=0
for dir in "${LINKED_DIRS[@]}"; do
  mkdir -p -- "$FILES/$dir"
  if [ "$(readlink -- "$dir" 2>/dev/null)" != "$FILES/$dir" ]; then
    if [ -n "$(git --literal-pathspecs ls-files -- "$dir")" ]; then
      warn "$dir/ has files tracked by the project's git; not linked"
      continue
    fi
    # Only an empty directory may make way for the link.
    if [ -d "$dir" ] && [ ! -L "$dir" ]; then rmdir -- "$dir" 2>/dev/null || true; fi
    if [ -e "$dir" ] || [ -L "$dir" ]; then
      warn "$dir already exists in the project and is not empty; not linked."
      warn "  Move its contents to $FILES/$dir, delete it, and run this again."
      continue
    fi
    if ! { mkdir -p -- "$(dirname -- "$dir")" && ln -s -- "$FILES/$dir" "$dir"; }; then
      warn "could not link $dir"
      continue
    fi
  fi
  # A pattern such as `build/` matches directories only, not a link to one.
  hide_from_git "$dir"
  linked=$((linked + 1))
done

while IFS= read -r -d '' file; do
  rel="${file#"$FILES"/}"
  # Below a linked directory this already is the same file. Linking it would replace
  # it with a link to itself.
  case "$(realpath -m -- "$(dirname -- "$rel")")/" in "$(realpath -- "$FILES")"/*) continue ;; esac
  # A configured directory that could not be linked is handled above, not per file.
  for dir in "${LINKED_DIRS[@]}"; do [[ "$rel" == "$dir"/* ]] && continue 2; done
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
