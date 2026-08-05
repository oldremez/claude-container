# browser-testing — headless browsers the agent can actually run

Enable this when the repo has an e2e suite. It's the difference between an
agent that can *verify* a frontend change and one that can only claim it
works.

## Two failures worth pre-empting

**"Executable doesn't exist at …"** — `npm ci` installs the Playwright/Puppeteer
*library*, never the browser. `postCreate.d/67-browsers.sh` does that
separately, with `--with-deps` for the OS-level shared libraries most base
images lack. Without it, an agent reads the failure as a broken test suite and
can spend a long time "fixing" tests that were fine.

**"Target closed" / "Browser has disconnected" mid-run** — Chromium needs more
than Docker's default 64MB `/dev/shm`. The fragment sets `--shm-size=1g`. The
symptom presents as flakiness, not as a resource limit, so it rarely gets
diagnosed correctly from the test output alone.

## Cost

Browser binaries are a few hundred MB and slow the first create noticeably. If
that's painful, pair with `persist-caches` and add the browser cache directory
(`~/.cache/ms-playwright`) as a second volume.
