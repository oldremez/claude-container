#!/usr/bin/env bash
# Lints every shipped script. `npm run lint:sh`; CI runs the same.
#
# Lints the ASSEMBLED scripts, not the raw templates: a template with a placeholder in
# command position ({{PROJECT_INSTALL_CMD}}) is not parseable shell, and stubbing it out
# would mean linting something nobody ever runs. The variant with all overlays contains
# every snippet, resolved. Assembling fails on an unresolved placeholder.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
overlays="$(node tests/build-variant.js --list | awk '{print $1}' | paste -sd, -)"
node tests/build-variant.js --out "$OUT/all" --overlays "$overlays"

# SC1091: snippets are sourced from postCreate.sh, so their dependencies aren't
#         resolvable in isolation.
# SC2148: snippets have no shebang by design — they are sourced, and a shebang would
#         wrongly suggest they can be executed directly.
find "$OUT/all" \( -name '*.sh' -o -name prepare-commit-msg \) -print0 \
  | xargs -0 shellcheck -e SC1091,SC2148 tests/*.sh
echo "shellcheck: ok"
