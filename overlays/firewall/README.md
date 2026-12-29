# firewall — default-deny egress

With the `codex` overlay, add its hosts to `allowed-domains.txt`:
see [its README](../codex/README.md).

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

## What it costs

**It weakens base's hardening.** The rules are applied from inside the container,
by a script that needs root, and the way it gets root is `sudo`. So this overlay
removes base's `no-new-privileges` and adds back ten capabilities, two for
netfilter and eight for `sudo` and `apt-get`. Without the overlay there is no
route to root in the container; with it, there is a narrow one.

It is narrowed in two ways. `60-firewall-deps.sh` deletes the image's blanket
`NOPASSWD: ALL` entry, leaving one that names `init-firewall.sh` only, and
creation fails if unrestricted sudo survives that. The script itself is in
`.devcontainer/`, which is mounted read-only, so the agent cannot change what it
runs as root ([gotchas #26, #29](../../docs/gotchas.md)).

What is left is `sudo` itself and any other setuid binary in the image: a
vulnerability in one of them would give root, with the capabilities to flush the
rules. Applying the policy from outside the container would remove this
trade-off. The template does not do that today.

## How it is wired

| Piece | Where | Why there |
| --- | --- | --- |
| `--cap-add=NET_ADMIN`, `--cap-add=NET_RAW` | `runArgs` | Required to touch netfilter in the container's own netns. Does not grant host network access. |
| Eight more `--cap-add`, and `$unset` of `securityOpt` | fragment | `sudo` and the create-time `apt-get` do not work without them. |
| `iptables ipset iproute2 dnsutils` | `postCreate.d/60-firewall-deps.sh` | Installed at **create** time, while the network is still open. Installing from postStart would deadlock — the firewall blocks the mirror it needs. |
| `sudo -n …/init-firewall.sh` | `postStartCommand` | **Every start.** iptables rules live in the network namespace and vanish on stop/start. Also: at create time it would block the feature installs that run right after. |
| A scoped `/etc/sudoers.d` entry | `60-firewall-deps.sh` | postStart has no TTY. Scoped to this one script, and the image's own `NOPASSWD:ALL` is deleted — a blanket rule would let the agent disable its own firewall without friction. |

## The limitation that will actually bite you

The allowlist is resolved to **A records at start time**. CDN-backed hosts
(npm, PyPI, most vendor APIs) rotate addresses, so hours into a long session a
request can start hitting an IP that was never in the set. The symptom is an
intermittent hang or timeout, never a clear "blocked" message.

Mitigations, in order of preference: allowlist the vendor's published CIDR
ranges instead of a hostname (that's exactly what the `api.github.com/meta`
import does); restart the container to re-resolve; or re-run
`sudo /opt/devcontainer/firewall/init-firewall.sh`. The path has to be exactly this
one, to match the sudoers entry.

## Verification is part of the script

`init-firewall.sh` asserts **both** directions before exiting: `example.com`
must be unreachable and `api.anthropic.com` must be reachable. A firewall that
blocks everything and one that blocks nothing both look "fine" from the outside;
only the pair of assertions distinguishes a working policy from either failure.
A 401 from the API counts as success — the TCP+TLS handshake is what's being
tested.

## Adding a host later

Append it to `.devcontainer/firewall/allowed-domains.txt` **on the host** and
restart the container. No rebuild needed — the file is read at start. Inside the
container the file is read-only, so an agent cannot extend its own allowlist.
