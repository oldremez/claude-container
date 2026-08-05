# Install browser binaries for end-to-end tests.
#
# Browsers are NOT npm packages: `npm ci` installs the Playwright/Puppeteer
# library, not the browser it drives. Without this step every e2e test fails
# with "Executable doesn't exist at …", which reads like a broken test suite
# rather than a missing container step — and an agent will happily spend a long
# time "fixing" the tests.
#
# --with-deps also pulls the OS-level shared libraries Chromium needs and that
# most base images don't ship.
cd "${WORKSPACE_FOLDER:-$PWD}" || return 1

{{BROWSER_INSTALL_CMD}}
