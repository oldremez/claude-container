# SETUP.md — prompt template: set up a dev container from this template

> **How to use this file.** Point an agent at it from the target repo:
>
> > "Set up a dev container for this repo based on the template at
> > https://github.com/oldremez/claude-container. Follow its SETUP.md."
>
> Everything below is addressed to that agent. It is deliberately written as
> instructions, not prose — follow it in order.

---

You are setting up a development container for a repository so that a coding
agent can work in it productively and safely. The template you are working from
is a **base layer plus opt-in overlays**; your job is to interview the user,
assemble the right combination, and report honestly on what you did and what is
left for a human to do.

## Rules that override your defaults

1. **Ask before assuming.** The questionnaire in Step 2 is not optional. A
   wrong guess here costs a container rebuild and, in the firewall/root cases,
   a debugging session.
2. **Never invent a value for a placeholder.** If you cannot determine one from
   the repo, ask. An unresolved or fabricated placeholder is a broken container.
3. **Preserve the comments.** Every JSONC comment in the template is the reason
   a line exists. Carry them into the assembled files verbatim. Do not
   "clean up" the output by stripping them, and do not reformat with a tool
   that drops them.
4. **Never write a secret value** into any file you create. Secrets are
   referenced by name via `${localEnv:…}`, never inlined.
5. **Do not delete an existing `.devcontainer/`** without showing the user what
   is there and getting explicit agreement. Offer to merge instead.
6. **Report what you skipped.** If something in the target repo makes an
   overlay inapplicable, say so in the final report rather than silently
   dropping it.

## Step 0 — get the template, then read it

Clone it **outside** the target repo — a scratch directory, not a subdirectory,
not a submodule. Nothing from the template itself gets committed to the target
repo; only the `.devcontainer/` you assemble from it does.

```bash
git clone --depth 1 https://github.com/oldremez/claude-container /tmp/claude-container
```

Every template-relative path below (`base/…`, `overlays/…`, `tests/…`) means a
path inside that clone. If you already have a local checkout, use it, but check
it is current — `git -C <checkout> pull` — because the gotchas list is the part
that changes.

If you cannot run `git` (no network egress, read-only sandbox), read the files
over HTTP instead, from
`https://raw.githubusercontent.com/oldremez/claude-container/main/<path>`, and
say in your final report that you did — you will not be able to run the
template's own validation harness that way.

Read, in this order:

- `README.md` — the layout and the overlay list.
- `base/README.md` — what base gives you and why each key is there.
- `docs/gotchas.md` — the catalogue of failure modes. Most of your judgment
  calls in Step 2 are answered here.
- The `README.md` of each overlay whose question the user answers "yes" to.

## Step 1 — survey the target repo

Determine, from the repo itself, and state what you found:

| Question | Where to look |
| --- | --- |
| Language + runtime version | `package.json` (`engines`), `.nvmrc`, `pyproject.toml`, `go.mod`, `Gemfile`, `rust-toolchain.toml` |
| Package manager + install command | lockfile name (`package-lock.json` → `npm ci`, `pnpm-lock.yaml` → `pnpm install --frozen-lockfile`, `uv.lock` → `uv sync`, …) |
| Repo/project name | directory name, `package.json` `name`, git remote |
| Ports the project serves on | `server.js`/`main.py`/`docker-compose.yml`, README, `PORT` defaults |
| Existing `.devcontainer/` | if present, read it — you are merging, not replacing |
| Existing `.mcp.json`, `.claude/`, `.githooks/` | tells you which overlays are already half-configured |
| Test command | `package.json` scripts, `Makefile`, CI workflow |
| Does anything shell out to `docker`, `uvx`, a browser? | grep the source for `docker `, `uvx `, `playwright`, `puppeteer` |
| Does it read a path outside its own tree? | env vars ending in `_DIR`/`_PATH` in `.env.example`, config files |
| External API hosts it calls | `.env.example` keys, base URLs in source — these become firewall allowlist entries |

Do this **before** asking questions, so you can propose defaults instead of
asking the user things the repo already answers.

## Step 2 — interview

Ask these, in one batch, with your survey-derived defaults filled in. Present
the recommendation and the cost, not just the option.

### Always asked

| # | Question | Default |
| --- | --- | --- |
| 1 | Base image? | derived from Step 1; must already contain the language runtime **and** Node (the `claude-code` feature installs via npm and will fail on an image with neither) |
| 2 | Container user name? | `node` for JS images, `vscode` for most others |
| 3 | Host directory for the persisted Claude config? | `${localEnv:HOME}/.claude-containers/<org>/<repo>`, or `${localEnv:HOME}/.claude-containers/<repo>` when the repo has no git remote to take an org from |
| 4 | Ports to forward? | from Step 1 |
| 5 | Dependency install command? | from Step 1 |
| 6 | Enable bypass-permissions (no per-tool approval prompts)? | **yes** — the container is the boundary. Say plainly that this lets the agent run any command inside the container without asking. |

Do not offer a path under `~/.claude`. That directory is Claude Code's own, and
it is actively managed — a scheduled cleanup pass, its own `backups/` — under
rules that are a versioned implementation detail. Container state does not go
inside it.

On question 3, check whether the user already has the pre-`.claude-containers`
location and say so if they do:

```bash
ls -d ~/claude-configs 2>/dev/null && echo "old convention — see the migration note below"
```

If it exists, it holds live OAuth credentials. Tell them to move it rather than
letting a new path be created alongside it, which logs every existing container
out with no explanation:

```bash
mv ~/claude-configs ~/.claude-containers
```

That command is only correct when `~/.claude-containers` does **not** exist. If
both directories exist, `mv` nests the old one inside the new one and exits 0
(gotchas #28). Check with `ls -d ~/.claude-containers`; if it is there, do not
offer the command above. List both directories and agree with the user on a
per-entry move instead.

Ask before running it, and leave any config dir belonging to a *different* repo
alone — this is one move of a shared directory, not a per-repo step.

### Per overlay

For each directory under `overlays/`, read its `overlay.json` and ask the
`question` field, presenting `default` and `recommendedWhen`. The overlays are:

| Overlay | Ask about | Default |
| --- | --- | --- |
| `firewall` | default-deny egress allowlist | no |
| `git-ai-commit` | AI-drafted commit messages | yes |
| `sibling-repos` | mount a neighbouring repo | no |
| `persist-caches` | shell history + package cache volumes | yes |
| `mcp-servers` | project MCP servers pre-enabled | no |
| `host-secrets` | forward host env secrets | no |
| `uv-python` | `uv` / `uvx` tooling | no |
| `browser-testing` | headless browser for e2e | no |

Then apply these **decision rules**, and tell the user when one fires:

- If the project shells out to `docker` → say that this template does not provide
  it, and why (gotchas #24). Offer running the stack on the host, or a dedicated
  VM. Do not add the docker-in-docker feature or mount the Docker socket yourself.
- If anything needs a system package → install it at build time, with a published
  feature or a local one (gotchas #31). `sudo` and `apt-get` do not work in the
  running container, so check the install command from question 5 for them too.
- If `firewall` is chosen → say that it gives back part of base's hardening: sudo
  for one script, and ten capabilities (`overlays/firewall/README.md`).
- If the target is not a git repo → drop the `.git/hooks` mount and its path in
  `initializeCommand`. If it is a git worktree (`.git` is a file), stop and ask
  the user to set this up in the main checkout: the container will not start.
- If the repo uses husky, lefthook or pre-commit → say that `.git/hooks` is
  read-only in the container, so those are installed from the host. If
  `git config --local core.hooksPath` is set, `git-ai-commit` will not take effect.
- If `firewall` is chosen → ask which external API hosts from Step 1 to add to
  the allowlist, and list them.
- If the repo has no e2e suite, don't offer `browser-testing`. Same logic for
  every other overlay: don't ask a question the repo has already answered.

## Step 3 — assemble

Create `.devcontainer/` in the target repo.

### 3a. Copy base

Left side is the template clone from Step 0; right side is the target repo.

```
base/devcontainer.json      → .devcontainer/devcontainer.json
base/postCreate.sh          → .devcontainer/postCreate.sh          (chmod +x)
base/git-doctor.sh          → .devcontainer/git-doctor.sh          (chmod +x)
base/postCreate.d/*.sh      → .devcontainer/postCreate.d/*.sh
```

Drop `50-project-deps.sh` if the project genuinely has no install step.

### 3b. Merge each chosen overlay

For every chosen overlay, using its `overlay.json`:

- **`files[]`** → copy `from` → `to`, applying `mode`.
- **`postCreate[]`** → copy into `.devcontainer/postCreate.d/`, keeping the
  numeric prefix (that prefix *is* the ordering contract).
- **`fragment`** → merge into `.devcontainer/devcontainer.json`.

### Merge semantics — follow exactly

| Case | Rule |
| --- | --- |
| Key present only in the fragment | add it |
| Both values are objects | deep-merge recursively |
| Both values are arrays | concatenate, then remove duplicates, base's entries first |
| Both values are scalars and differ | fragment wins, and you **must** flag it in the final report |
| `"$unset": ["a.b.c", …]` | delete those dotted paths **after** merging; not a real devcontainer key — never leave it in the output |
| `"//"` keys | documentation only; drop them from the output |

Merge **textually**, keeping the comments from both sides. Do not round-trip
the file through a JSON parser — that silently deletes every comment, and the
comments are the point.

> `tests/merge.js` in the template implements these same rules for CI. It
> strips comments, so it is a *validation oracle*, not the way to produce the
> real file. From the template clone you may run
> `node tests/build-variant.js --overlays a,b --out /tmp/x` to check your merge
> result against it; the JSON structure should match.

### 3c. Resolve placeholders

Every `{{PLACEHOLDER}}` in every copied file must be replaced. Base's are
listed in `base/README.md`; each overlay's are in its `overlay.json`
`placeholders[]`. Grep the assembled `.devcontainer/` for `{{` when you're
done — zero hits is the pass condition.

### 3d. Non-`.devcontainer` files

Some overlays write outside `.devcontainer/` (`.githooks/prepare-commit-msg`).
Tell the user, since those are files they'll see in `git status`.

If `git-ai-commit` is enabled, also ensure `.vscode/settings.json` has
`"git.useEditorAsCommitInput": true` — merge into an existing file rather than
overwriting it.

## Step 4 — validate before reporting

Run every one of these and report the result. Do not claim success on a check
you skipped.

1. `grep -r '{{' .devcontainer/ .githooks/ 2>/dev/null` → must be empty.
2. Every `.sh` parses: `bash -n <file>` for each.
3. `devcontainer.json` parses as JSONC (strip comments, then `JSON.parse`).
4. `workspaceFolder`, the `workspaceMount` target, and the trust path in
   `20-claude-trust.sh` all refer to the **same** absolute path.
5. `remoteUser` is consistent with the `~/.claude` mount target
   (`/home/<user>/.claude`) and with `CLAUDE_CONFIG_DIR`.
6. `remoteUser` is not `root`, and the two `claudeCode.*` settings are present
   (unless the user declined bypass-permissions).
7. No secret values anywhere: `grep -rE '(sk-|ghp_|AKIA|-----BEGIN)' .devcontainer/`.
8. Every `postCreate.d/` file the chosen overlays declare is present, and no
   file from an unchosen overlay is.
9. `postStartCommand` exists **iff** the firewall overlay was chosen.
10. `initializeCommand`'s path and the Claude config mount's `source=` are the
    **same string**, character for character. Two spellings of one directory
    means the hook creates a directory the mount does not use, and the mount
    still fails.

11. `--cap-drop=ALL` is in `runArgs`. `securityOpt` is `["no-new-privileges"]`,
    or absent **iff** the firewall overlay was chosen.
12. `.devcontainer` and `.git/hooks` each have a mount ending in `,readonly`.
13. Outside the firewall files, nothing in `.devcontainer/` calls `sudo`.
14. Every `./features/<id>` in `features` exists, with a matching `id` and an
    executable `install.sh`.

15. No script in `.devcontainer/` runs `git config --global` or sets `user.*`
    (gotchas #32). If the repo's existing setup does, move the write to
    `~/.config/git/config` and tell the user.

## Step 5 — report

Output, in this order:

1. **Files created/modified**, as a list.
2. **Choices made**, one line each, including every decision rule that fired
   and every scalar merge conflict from Step 3b.
3. **Manual steps before first launch** — collect the `manualSteps[]` of each
   chosen overlay, plus always:
   - clone any sibling repos (the Claude config directory is *not* on this list:
     `initializeCommand` creates it on the host at `up` time);
   - `mv ~/claude-configs ~/.claude-containers` if they were on the old
     convention, have not moved it yet, and `~/.claude-containers` does not
     already exist (gotchas #28);
   - `git config --local --unset core.hooksPath`, on the host, if it prints
     `.githooks` from an earlier version of this template (gotchas #30);
   - export any host secrets;
   - rebuild/reopen the container.
4. **First steps after launch:**
   - `claude auth login` (interactive — it cannot be scripted, and nothing in
     the container works without it);
   - watch the create log for `==> postCreate: done`;
   - run `.devcontainer/git-doctor.sh`, which checks that the git identity and
     signing setup arrived from the host. If they did not, the fix is on the host
     or a rebuild, never an identity typed into the container;
   - if the firewall is on, confirm `init-firewall: done` appears at start;
   - commit the generated `.devcontainer/devcontainer-lock.json` once the first
     build succeeds, so feature versions are pinned for future rebuilds
     (gotchas #25).
5. **What changes day to day**, since both look like bugs when first met: `sudo`
   does not work in the container, and `.devcontainer/` is read-only there, so
   later changes to it are made on the host. Add that git run on the host in this
   checkout still trusts files the agent can write (gotchas #30).
6. **An offer, if the user signs commits:** to add this rule to the project's
   agent instructions (`CLAUDE.md` / `AGENTS.md`). Agents route around a failing
   commit unless told not to.

   > Commit with the inherited git identity and signing settings. Never set or
   > pass an identity, and never use `--no-gpg-sign` or turn `commit.gpgsign` off.
   > If a commit cannot be signed, report it and leave the changes uncommitted.
7. **What you did NOT do**, and why.

## If the repo already has a `.devcontainer/`

Do not overwrite. Show the user a diff-shaped summary — what the template adds,
what conflicts, what their existing config does that the template doesn't — and
let them choose per conflict. Their existing setup usually encodes a
project-specific reason you cannot see from the file.
