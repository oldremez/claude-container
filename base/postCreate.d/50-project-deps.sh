# Install the project's own dependencies INSIDE the container.
#
# Not optional in practice: a host-installed node_modules/ (or venv, or target/)
# on a bind mount carries the host platform's native binaries, and the first
# thing an agent does is run the test suite. Fill this in during setup with the
# project's real install command — `npm ci`, `pnpm install --frozen-lockfile`,
# `uv sync`, `bundle install`, … — or delete the snippet if the project has no
# install step.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

{{PROJECT_INSTALL_CMD}}
