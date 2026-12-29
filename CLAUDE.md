# CLAUDE.md — maintaining this template

Guidance for an agent working **on this repository**. If you were asked to set
up a dev container for some *other* repo, you want [SETUP.md](SETUP.md)
instead — stop reading this file.

## What this repo is

A dev container template for agent-driven development, structured as a **base
layer, one of two workspace types, and opt-in overlays**, assembled by an agent that
follows `SETUP.md`. This repo's own container is where that agent runs. Its
`.devcontainer/` is an assembled config like any other, on a volume workspace: editing
it here changes nothing until the edit is pushed, reviewed, pulled on the host and the
container rebuilt.

It ships no product code. Its output is a `.devcontainer/` in someone else's
repo. That means the deliverable is **correctness plus explanation**: a
config nobody understands gets deleted the first time it's inconvenient, and
then the failure it prevented comes back.

## The one thing to internalize

**This repo's real payload is [docs/gotchas.md](docs/gotchas.md).**

Every file in `base/` and `overlays/` exists because of a numbered entry there.
Anyone can write a `devcontainer.json`; the value here is knowing that
`CLAUDE_CONFIG_DIR` has to be set *even though* you bind-mounted the directory,
and that a firewall in `postCreateCommand` disappears on the first restart.

So: **a change that removes a comment or a rationale is a regression**, even if
the resulting container still works. Comments in `base/devcontainer.json` are
load-bearing documentation. Do not "tidy" them. Do not reformat that file with
a tool that drops them.

## Layering

```
base/          Everything an agent container always needs. Nothing optional.
workspaces/    volume (default) or bind. Exactly one is merged, before the overlays.
overlays/<id>/ One concern each. Self-contained: manifest + fragment + snippets + README.
docs/          gotchas.md (why) and troubleshooting.md (symptom → cause).
tests/         Drift guards + merge-rule unit tests + in-container smoke test.
SETUP.md       The prompt template. The public interface of this repo.
```

**Dependency rule:** an overlay may depend on `base`, never on another overlay.
If two overlays need the same thing, it belongs in `base`. If two overlays
*interact* (one flushes what the other sets up), that's not a dependency — document it
in both READMEs and add a decision rule to SETUP.md Step 2.

## Invariants the tests enforce

`node --test tests/` fails if any of these break. Read
`tests/structure.test.js` before changing structure; it's the executable
version of this section.

1. Every overlay directory has `overlay.json` + `README.md`, and the manifest's
   `id` matches the directory name.
2. The same holds for `workspaces/<type>/` with `workspace.json`. Every path a manifest declares (`files[]`, `postCreate[]`, `fragment`)
   exists.
3. `postCreate.d/` numbering: base and workspace types own `10`–`59`, overlays own `60`–`89`, and
   no number is used twice. **The prefix is the ordering contract** — an
   overlay that must run after another's snippet says so with its number.
4. Every `{{PLACEHOLDER}}` is documented: base's in `base/README.md`, an
   overlay's or workspace type's in its manifest's `placeholders[]`.
5. Every overlay id appears in both `README.md` and `SETUP.md`. Adding an
   overlay without telling the setup agent about it means it never gets used.
6. Every shell file passes `bash -n`; every JSON/JSONC file parses.
7. Assembled variants contain **zero** unresolved placeholders, and `$unset`
   never survives into the output.
8. No variant runs as root, and every variant has the `claudeCode.*` settings.
   See gotchas #1.
9. Every variant has `--cap-drop=ALL`. Only `firewall` may add capabilities, drop
   `no-new-privileges`, or call `sudo`. An overlay that needs a system package or
   a particular owner on a directory ships a local build-time feature instead
   (gotchas #31).
10. The config is mounted read-only at `/opt/devcontainer` in every variant, and
    scripts run from there. With `volume` the Claude config is the only writable bind
    mount, plus `/opt/project-files` and `~/.codex` with the `project-files` and `codex`
    overlays. With `bind`, `.devcontainer` and `.git/hooks` are also read-only over the
    workspace (gotchas #29, #30).
11. No shipped script creates `~/.gitconfig` or writes `.git/config`. Template git
    settings go to `~/.config/git/config` (gotchas #30, #32).
12. No secrets anywhere, and no developer's identity or public keys either.

13. An overlay works with both workspace types, or lists the ones it supports in
    `workspaces` in its manifest. It must not add files to the project itself.
14. `postStartCommand` and `postAttachCommand` are always objects keyed by overlay id.
    As a string, the last overlay merged would silently replace the others'.

## Adding an overlay

1. `mkdir overlays/<id>` with `overlay.json`, `README.md`, and whichever of
   `devcontainer.fragment.json` / `postCreate.d/NN-*.sh` / aux files it needs.
2. Pick an unused number in `60`–`89`.
3. Declare every placeholder you introduce in `overlay.json`.
4. Add a row to `README.md`'s overlay table and to `SETUP.md` Step 2's table.
5. If it changes what's true about a container, add a check to
   `tests/smoke.sh` — the template should be able to *prove* the claim from
   inside the container, not just assert it in prose.
6. If it exists because of a failure mode, add a numbered entry to
   `docs/gotchas.md` and reference it from the overlay README.
7. Consider whether it deserves a CI matrix row in `.github/workflows/ci.yml`.
   Build time is not free; add one when the overlay can fail at *build* time
   (features, apt packages, capabilities) rather than only at use time.
8. `node --test tests/` must pass.

## Writing style for this repo

Match what's there. Specifically:

- **State the symptom, then the cause.** Nearly every trap here presents as
  something unrelated ("my tests are flaky", "the volume is empty", "auth keeps
  resetting"). The symptom is what someone will search for.
- **Name the cost of an option**, not just its benefit. `browser-testing`'s
  README says what splitting the install costs you; the firewall's says what it
  weakens and what it doesn't protect against. An overlay README that only sells its overlay is incomplete.
- **Be honest about limits.** The A-record snapshot problem, the partial `.git/hooks` mount,
  "this is not a sandbox". Overselling a control is worse than not having it,
  because someone will rely on it.
- No emoji. No exclamation marks. Tables where a table is clearer than prose.

## Verify claims before writing them down

Same rule the template teaches: don't restate a tool's self-description as
fact. If you're adding "feature X does Y", check the feature's actual
`devcontainer-feature.json`, or test it in a real build. `tests/smoke.sh`
exists precisely so container claims are checkable rather than asserted.

If you cannot verify something, write it as unverified and say what would
settle it — an unverified claim marked as such is useful; one presented as
fact is a trap for the next reader.

## CI

- `checks` — unit + drift-guard tests, shellcheck, placeholder resolution. Runs
  on every push; this is what you fix first.
- `build` — actually builds each matrix variant with `devcontainers/ci` and runs
  `tests/smoke.sh` inside it. Slow, and the only thing that catches "the
  template assembles beautifully and the container won't start".

A `build` failure that `checks` didn't catch usually means a claim was made in
prose but never asserted anywhere. Add the assertion as part of the fix.

### Known problem: `npm run lint:sh` always fails

**Symptom:** a wall of SC1054/SC1056/SC1083 errors, on a clean checkout.

**Cause:** the script lints the raw templates, and a placeholder in command
position (`{{UV_PREWARM_COMMANDS}}`) is not parseable shell. CI does not use
this script; it lints the assembled output, where placeholders are resolved.

Until the script is fixed, do not read its failure as a problem with your
change. Run what CI runs:

```bash
for w in volume bind; do
  node tests/build-variant.js --workspace "$w" --out "/tmp/v-$w-all" \
    --overlays "$(node tests/build-variant.js --list --workspace "$w" | awk '{print $1}' | paste -sd, -)"
done
shellcheck -e SC1091,SC2148 \
  $(find /tmp/v-volume-all /tmp/v-bind-all -name '*.sh' -o -name 'prepare-commit-msg') tests/smoke.sh
```

## Committing to this repo

Commit and push only when asked. Commits must be signed, with the identity and
signing settings inherited from the host. Signing asks the developer for approval
on the host, so tell them before you commit.

If the identity is missing or signing fails, run `/opt/devcontainer/git-doctor.sh`,
report the result and leave the changes uncommitted. Do not pass `-c user.name` or
`-c user.email`, set an identity, use `--no-gpg-sign`, or turn `commit.gpgsign`
off. An absent `commit.gpgsign` is the same failure: it means the host's config
did not arrive, not that signing is optional.

## Things deliberately NOT here

- **Docker inside the container.** Removed, not forgotten: both ways of providing
  it undo the boundary that bypass-permissions relies on (gotchas #24).
- **A `bin/apply.sh` installer.** Setup is an interview, not a copy: the right
  overlay set depends on judgment about the target repo.
  `tests/build-variant.js` looks like an installer but is the CI harness — it
  strips comments, which is disqualifying for real use.
- **Per-language templates.** The base image and install command are two
  placeholders. A `python/` fork of `base/` would duplicate every future fix.
- **A `docker-compose.yml` variant.** Worth adding if a real project needs it;
  don't add it speculatively.
