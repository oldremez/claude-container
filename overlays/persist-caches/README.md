# persist-caches — history and package caches across rebuilds

Two named volumes: `~/.commandhistory` for bash history, and one for the package
manager's cache.

## Why named volumes here, and a host bind for `~/.claude`

Deliberate asymmetry, and it's the interesting part of this overlay:

| | `~/.claude` (base) | caches (here) |
| --- | --- | --- |
| Mount type | **host bind** | **named volume** |
| If it's lost | you're logged out, all conversation history gone, unrecoverable | one slow `npm ci` |
| Lives on | the host filesystem | the Docker VM's disk image |
| Survives `colima delete --data` / Docker factory reset | yes | **no** |
| Speed | slower on macOS/Windows (virtiofs/gRPC-FUSE) | native |

So: irreplaceable data goes on a host bind and eats the performance cost.
Regenerable data goes on a fast volume and accepts the risk. Don't "simplify"
by making them the same type.

With a volume workspace and **pnpm**, drop the package cache volume and keep the
history one. pnpm hard-links from its store into `node_modules`, which only works on
one filesystem; left alone, it is expected to put the store in `/workspaces`, on the
same volume as the project.

## The ownership gotcha

A named volume mounted over a directory that does not exist in the image comes up
**root-owned**, and `HISTFILE` pointing at an unwritable path fails *silently* —
bash simply never saves. The running container has no sudo to fix it with, so the
`cache-dirs` feature creates both directories at build time, owned by the remote
user, and Docker copies that ownership to the new volume.

Both paths have to be **under the remote user's home**. On Linux hosts the uid is
remapped after features are installed, and only the home directory is re-owned.
For a tool whose cache lives elsewhere (cargo's `/usr/local/cargo`), move the
cache with its own variable (`CARGO_HOME`). The build fails if the path is not
under home.

`postCreate.d/63-history.sh` warns if a volume is unwritable anyway. That
happens when an older volume with the same name is reused; remove it on the host
with `docker volume rm`.

The snippet also sets `PROMPT_COMMAND="history -a"`: bash only writes history on a clean
exit, and devcontainers are usually stopped, not exited. Without it you'd have
a persistent history file that's persistently empty.
