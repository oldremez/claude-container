# Install the project's own dependencies.
#
# Not optional in practice: the checkout is a fresh clone, and the first thing an
# agent does is run the test suite. Fill this in during setup with the
# project's real install command — `npm ci`, `pnpm install --frozen-lockfile`,
# `uv sync`, `bundle install`, … — or delete the snippet if the project has no
# install step.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

{{PROJECT_INSTALL_CMD}}
