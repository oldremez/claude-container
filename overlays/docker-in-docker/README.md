# docker-in-docker — and the root / bypass-permissions trap

Adds `ghcr.io/devcontainers/features/docker-in-docker:2`, which runs a real
`dockerd` inside the container. The feature declares `privileged: true` and
`init: true` in its own metadata — don't add `--privileged` to `runArgs`
yourself.

## The headline: you almost certainly do **not** need a root container

The reflex is "Docker needs root, so `remoteUser: root`". That is wrong here,
and it's an expensive mistake:

> **Claude Code refuses `--dangerously-skip-permissions` when running as uid 0.**

So a root container silently costs you unattended operation — every tool call
prompts, and an agent left to run on its own blocks on the first one. The
extension will still *show* the mode if the settings are present; it just
errors when used, which is worse than not offering it.

The docker-in-docker feature adds the **non-root** remote user to the `docker`
group. Docker works. Keep `remoteUser: node` (or `vscode`).

`root-container.fragment.json` exists for the genuine last-resort case — a base
image with no usable non-root user, a tool that must write to system paths. It
sets `remoteUser: root` **and** strips the two `claudeCode.*` settings, because
leaving them is strictly worse than not having them. Apply it knowing that
unattended runs are off the table.

## DinD vs. docker-outside-of-docker

| | docker-in-docker | docker-outside-of-docker |
| --- | --- | --- |
| What runs | a nested daemon | the host's daemon, via a mounted `/var/run/docker.sock` |
| Isolation | containers die with the devcontainer | containers outlive it, share the host |
| Privileged | yes | no |
| Image cache | cold on every rebuild | shared with the host |
| **The trap** | disk usage inside the container | **bind-mount paths.** `-v $PWD:/app` resolves against the *host* filesystem, so a path that exists inside the devcontainer (`/workspaces/foo`) usually does not exist on the host and mounts as an empty dir |

That last row is why this overlay defaults to DinD: the path mismatch produces
"my volume is empty" bugs that are genuinely hard to reason about from inside
the container. Choose docker-outside-of-docker only if you need the host's
image cache and don't bind-mount workspace paths.

## Combining with the firewall

Possible, not free. DinD creates its own bridge network and its own iptables
rules inside the container, and `init-firewall.sh` flushes all chains on every
start — including the ones the Docker daemon installed. Expect to allow the
DinD bridge subnet explicitly and to restart the daemon after the firewall
applies. Enable both only if you're willing to read `iptables -L -n -v`.

## Verifying

`postCreate.d/61-docker-check.sh` runs `docker info` as the remote user at
create time. The failure it exists to catch is a `docker` binary on PATH plus a
group membership this shell predates — which reads as "permission denied on
/var/run/docker.sock" much later, in the middle of something else.
