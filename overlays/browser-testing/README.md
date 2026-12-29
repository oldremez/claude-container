# browser-testing — headless browsers the agent can actually run

Enable this when the repo has an e2e suite. It's the difference between an
agent that can *verify* a frontend change and one that can only claim it
works.

## Two failures worth pre-empting

**"Executable doesn't exist at …"** — `npm ci` installs the Playwright/Puppeteer
*library*, never the browser. `postCreate.d/67-browsers.sh` downloads that
separately, and the `browser-deps` feature installs the OS-level shared libraries
most base images lack. Without them, an agent reads the failure as a broken test suite and
can spend a long time "fixing" tests that were fine.

**"Target closed" / "Browser has disconnected" mid-run** — Chromium needs more
than Docker's default 64MB `/dev/shm`. The fragment sets `--shm-size=1g`. The
symptom presents as flakiness, not as a resource limit, so it rarely gets
diagnosed correctly from the test output alone.

## Why the install is split in two

`npx playwright install --with-deps` does both halves at once, and calls `sudo`
for the second. That fails here: the running container cannot gain root
([gotchas #31](../../docs/gotchas.md)). So `install-deps` runs as root while the
image is built, and `install` runs as the normal user after creation.

The build cannot see the project, so the version in `{{BROWSER_DEPS_CMD}}` is
written out by hand and has to be bumped along with the project's own. If they
drift, a browser may miss a library that a newer release added.

## Chromium's own sandbox

It needs user namespaces or a setuid helper, and neither is available in this
container. Playwright runs Chromium without the sandbox by default. Puppeteer
does not, so it needs `--no-sandbox`. Fine for your own app under test; do not
point such a browser at untrusted sites.

## Cost

Browser binaries are a few hundred MB and slow the first create noticeably. If
that's painful, pair with `persist-caches` and add the browser cache directory
(`~/.cache/ms-playwright`) as a second volume.
