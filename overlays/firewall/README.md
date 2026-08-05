# firewall — default-deny egress

Blocks all outbound traffic except an allowlist. Intended for containers where
an agent runs with permission prompts disabled.

## What it actually protects against

Be honest about this before enabling it, or you will trust it for things it
doesn't do.

**Covers:** exfiltration to an arbitrary attacker-controlled host, and pulling a
payload from one. The agent can execute anything — that's the feature — so
constraining *where bytes can go* is the one control that still means something.

**Does not cover:** damage inside the workspace; anything tunnelled through an
allowed host (a gist, an npm package, a GitHub issue comment); DNS-based
exfiltration (port 53 must stay open or nothing resolves at all); IPv6 if your
Docker network has it enabled (this script manages `iptables`, not `ip6tables` —
add the mirrored rules if that applies to you).

It is a meaningful reduction in blast radius, not a sandbox.

**And one more thing it doesn't do:** most devcontainer base images grant the
remote user *passwordless sudo*. So a process inside the container can flush
the rules. This overlay is a guard against accidental or opportunistic egress —
a compromised dependency, a mistaken `curl | sh`, an agent that decides to POST
your repo somewhere — not against something deliberately targeting the firewall
itself. To close that gap you'd have to remove the image's own
`/etc/sudoers.d/<user>` entry and accept that `apt-get` needs a password.

## How it is wired

| Piece | Where | Why there |
| --- | --- | --- |
| `--cap-add=NET_ADMIN`, `--cap-add=NET_RAW` | `runArgs` | Required to touch netfilter in the container's own netns. Does not grant host network access. |
| `iptables ipset iproute2 dnsutils` | `postCreate.d/60-firewall-deps.sh` | Installed at **create** time, while the network is still open. Installing from postStart would deadlock — the firewall blocks the mirror it needs. |
| `sudo -n …/init-firewall.sh` | `postStartCommand` | **Every start.** iptables rules live in the network namespace and vanish on stop/start. Also: at create time it would block the feature installs that run right after. |
| A scoped `/etc/sudoers.d` entry | `60-firewall-deps.sh` | postStart has no TTY. Scoped to this one script, deliberately not `NOPASSWD:ALL` — a blanket rule would let the agent disable its own firewall without friction. |

## The limitation that will actually bite you

The allowlist is resolved to **A records at start time**. CDN-backed hosts
(npm, PyPI, most vendor APIs) rotate addresses, so hours into a long session a
request can start hitting an IP that was never in the set. The symptom is an
intermittent hang or timeout, never a clear "blocked" message.

Mitigations, in order of preference: allowlist the vendor's published CIDR
ranges instead of a hostname (that's exactly what the `api.github.com/meta`
import does); restart the container to re-resolve; or re-run
`sudo .devcontainer/firewall/init-firewall.sh` by hand.

## Verification is part of the script

`init-firewall.sh` asserts **both** directions before exiting: `example.com`
must be unreachable and `api.anthropic.com` must be reachable. A firewall that
blocks everything and one that blocks nothing both look "fine" from the outside;
only the pair of assertions distinguishes a working policy from either failure.
A 401 from the API counts as success — the TCP+TLS handshake is what's being
tested.

## Adding a host later

Append it to `.devcontainer/firewall/allowed-domains.txt` and re-run the script
(or restart the container). No rebuild needed — the file is read at start.

## Not compatible with

`docker-in-docker` needs its own bridge network inside the container. The two
can coexist, but the DinD daemon's traffic must be allowed explicitly and this
overlay does not do that for you. Enable both only if you're prepared to debug
`iptables -L -n -v` output.
