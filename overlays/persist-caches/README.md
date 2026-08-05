# persist-caches — history and package caches across rebuilds

Two named volumes: `/commandhistory` for bash history, and one for the package
manager's cache.

## Why named volumes here, and a host bind for `~/.claude`

Deliberate asymmetry, and it's the interesting part of this overlay:

| | `~/.claude` (base) | caches (here) |
| --- | --- | --- |
| Mount type | **host bind** | **named volume** |
| If it's lost | you're logged out, all conversation history gone, unrecoverable | one slow `npm ci` |
| Lives on | the host filesystem | the Docker VM's disk image |
| Survives `colima delete` / Docker factory reset | yes | **no** |
| Speed | slower on macOS/Windows (virtiofs/gRPC-FUSE) | native |

So: irreplaceable data goes on a host bind and eats the performance cost.
Regenerable data goes on a fast volume and accepts the risk. Don't "simplify"
by making them the same type.

## The ownership gotcha

Both volumes mount **root-owned on first create**, and `HISTFILE` pointing at
an unwritable path fails *silently* — bash simply never saves. That's what
`postCreate.d/63-history.sh` chowns.

It also sets `PROMPT_COMMAND="history -a"`: bash only writes history on a clean
exit, and devcontainers are usually stopped, not exited. Without it you'd have
a persistent history file that's persistently empty.
