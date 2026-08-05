# mcp-servers — project MCP servers that work on first launch

Two files, both committed, both easy to get half-right:

- `.mcp.json` — declares project-scoped servers.
- `.claude/settings.json` → `enabledMcpjsonServers` — **enables** them.

Declaring is not enabling. Without the second file, Claude Code asks for
approval interactively the first time; an unattended agent simply never gets
those tools and gives no indication anything is missing.

## Three things that break in a container specifically

**The command isn't installed.** `.mcp.json` gets written on the host against
host-installed binaries. `postCreate.d/65-mcp-check.sh` verifies each
`command` resolves on PATH *inside* the container and warns at create time —
otherwise the server fails to start mid-session, in a line that's easy to
scroll past.

**Absolute paths from the host.** Hook and server commands like
`/Users/you/.local/bin/thing` or `/home/node/.local/bin/thing` don't survive a
move between host and container, or between users. Prefer a bare command name
resolved from PATH, or a workspace-relative path. This applies just as much to
`hooks` entries in `.claude/settings.json`.

**OAuth servers can't be authorized headlessly.** Anything with an interactive
browser flow needs one manual authorization per config dir. Since `~/.claude`
is bind-mounted from the host, that authorization *does* survive rebuilds — but
it has to happen once, interactively, and it will never happen inside a CI or
`--headless` run.

## Rate-limited / credentialed servers

Server credentials belong in the host environment, forwarded with the
`host-secrets` overlay, and referenced from `.mcp.json` via `${VAR}` — never
written literally into a committed file.
