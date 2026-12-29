# host-secrets — getting API keys into the container without committing them

## First: you probably don't need this for Claude Code itself

Claude Code authenticates through the OAuth login stored in the bind-mounted
`~/.claude` (base overlay). `ANTHROPIC_API_KEY` is a *separate* billing path.
Forwarding it "just in case" means subprocesses may pick it up and bill the API
instead of the subscription. Only forward what the project's own code calls.

## `remoteEnv`, not `containerEnv`

`containerEnv` is part of the container's configuration and is visible in
`docker inspect`. `remoteEnv` is injected into the remote process environment
instead. For secrets, use `remoteEnv`.

## The failure mode this overlay exists for

`${localEnv:FOO}` resolves to an **empty string** when `FOO` is unset on the
host. Never an error, never a warning. What you observe is a 401 from some API
several steps into an agent run, in a place that has nothing to do with
container setup.

`postCreate.d/64-secrets-check.sh` turns that into one line at create time. It
prints the variable **name** and whether it's set — never the value, not even a
prefix, because that log lands in scrollback, editor logs and screen shares.

## Where the value should live on the host

In rough order of preference: a secret manager shim (`op run`, `direnv` +
`.envrc` in `.gitignore`), then your shell profile. Note that GUI-launched VS
Code may not inherit a shell profile at all on macOS — if a variable is set in
`.zshrc` but empty in the container, that's usually why. Launching with
`code .` from a terminal, or using `launchctl setenv`, fixes it.

## Related, and different

- **`.env` in the workspace** — with a `bind` workspace it is mounted with the repo,
  so it's already visible in the container. With `volume` it is not there: a clone
  has no ignored files. Use [`project-files`](../project-files/). Keep it gitignored. Container-side path overrides
  (like a sibling repo's location) belong in `containerEnv`, which wins over
  `.env` for loaders that don't overwrite existing variables.
- **`GITHUB_TOKEN`** — usually unnecessary: VS Code forwards the SSH agent, and
  by default git credentials, for `git push`. A token is for *API* calls
  (`gh`, REST rate limits).
