# git-ai-commit — commit messages drafted from the staged diff

Installs a tracked `.githooks/prepare-commit-msg` that pipes the staged diff to
`claude -p` and prefills the commit message. You edit or accept it in the
editor; nothing to ask for, nothing to paste.

## Design rule: it must never block a commit

Every bail-out path in the hook is `exit 0` **without touching the message
file** — no `set -e` anywhere. Missing CLI, no network, API error, timeout,
empty response: you get the normal editor and type it yourself. A commit hook
that can fail closed is a commit hook you will disable within a week.

It bails out, in order, on:

| Condition | Why |
| --- | --- |
| `NO_AI_COMMIT=1` | Escape hatch. Needed because `--no-verify` skips `pre-commit`/`commit-msg` but **not** `prepare-commit-msg`. |
| `$2` is `message`/`commit`/`merge`/`squash` | `-m`/`-F`, `--amend`, merges and squashes already have a message — including automated commits from scripts. |
| Non-comment text already in the file | You typed something. An explicit message always wins. |
| Nothing staged | Nothing to describe. |
| No `claude` on PATH | Committing from the host, or before auth. |
| Non-zero exit or empty output | Degrade quietly. |

## The VS Code half

`git.useEditorAsCommitInput: true` is not cosmetic. Without it the Commit
button passes its text as `-m`, git reports `source=message`, and the hook
bails — so the feature appears to "work in the terminal but not in the UI".
The fragment sets it; keep it.

## Cost and truncation

One `claude -p --model sonnet --tools ""` call per commit. Tools are disabled so
it can't wander off reading the repo, and there's a 90s `timeout`. Diffs over
120k chars are truncated **with a note in the prompt saying so**, so the model
doesn't describe a change it never saw.

## Only in the container

`core.hooksPath` is set in the container's `~/.config/git/config`, not in
`.git/config`. The repo's config is shared with the host, and setting it there
made host git execute `.githooks/`, which the agent can write to
([gotchas #30](../../docs/gotchas.md)). So commits made on the host are not
drafted. In a checkout set up with an earlier version, remove the old value:
`git config --local --unset core.hooksPath`.

If the repo already sets its own `core.hooksPath` (husky does), or your host's
`~/.gitconfig` does, that value wins and this hook does not run.

## Signing

The hook only drafts text. Signing happens after it, by git itself, with your own
settings. If signing fails the commit fails, which is correct.

## Portability note

The hook is written to be repo-agnostic (`NO_AI_COMMIT`, no project name in the
prompt). If you want project-specific commit conventions, edit the `Format:`
block in the prompt — that's the intended customization point.
