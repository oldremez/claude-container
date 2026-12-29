#!/usr/bin/env bash
# Default-deny egress firewall for an agent container.
#
# Threat model, stated plainly so you can judge whether this is worth its
# complexity: the agent can execute arbitrary code (that is the feature), so the
# realistic risks are exfiltration of the repo/secrets to an attacker-controlled
# host and pulling attacker-controlled payloads in. A default-DROP OUTPUT policy
# with a small allowlist removes both for anything that isn't already reachable
# through an allowed domain. It is NOT a sandbox — it does not stop the agent
# from wrecking the workspace, and anything tunnelable over an allowed host
# (a gist, an npm package) is still reachable.
#
# Runs as root on EVERY container start (postStartCommand), not once at create:
# iptables rules live in the container's network namespace and are gone after a
# stop/start. It must also run AFTER feature installation — a create-time
# firewall blocks the very downloads the features need.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALLOWLIST="${ALLOWLIST:-$SCRIPT_DIR/allowed-domains.txt}"

if [ "$(id -u)" -ne 0 ]; then
  echo "init-firewall: must run as root (devcontainer.json calls it with sudo)" >&2
  exit 1
fi

echo "init-firewall: applying default-deny egress policy"

# --- reset ----------------------------------------------------------------
# Idempotent: a restart re-applies from scratch rather than stacking rules.
iptables -F
iptables -X
iptables -t nat -F
iptables -t nat -X
iptables -t mangle -F
iptables -t mangle -X
ipset destroy allowed-domains 2>/dev/null || true
ipset create allowed-domains hash:net

# --- always-allowed traffic ------------------------------------------------
# Loopback: the language server, test servers and the agent's own subprocesses
# all talk over it.
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT

# DNS must be allowed or nothing resolves — including the names in the
# allowlist itself on the next run.
iptables -A OUTPUT -p udp --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp --dport 53 -j ACCEPT

# Established connections. This is what keeps the VS Code server ↔ host channel
# and any already-open port forward alive when the policy flips to DROP.
iptables -A INPUT  -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# The host network the container sits on: port forwarding and the VS Code
# server connect back over it. Derived, never hardcoded — the bridge subnet
# differs per machine and per Docker backend.
HOST_NET="$(ip -o route get 1.1.1.1 2>/dev/null | awk '{print $5}' | head -n1)"
if [ -n "$HOST_NET" ]; then
  HOST_CIDR="$(ip -o -f inet addr show "$HOST_NET" | awk '{print $4}' | head -n1)"
  if [ -n "$HOST_CIDR" ]; then
    echo "init-firewall: allowing host network $HOST_CIDR (via $HOST_NET)"
    iptables -A INPUT  -s "$HOST_CIDR" -j ACCEPT
    iptables -A OUTPUT -d "$HOST_CIDR" -j ACCEPT
  fi
fi

# --- allowlist -------------------------------------------------------------
# GitHub publishes its egress ranges; resolving github.com to a single A record
# is not enough (git, the API, releases and raw content live on different
# ranges). Fetched before the policy flips, so this request itself is allowed.
if grep -qE '(^|\.)github\.com$' "$ALLOWLIST" 2>/dev/null; then
  echo "init-firewall: importing GitHub IP ranges from api.github.com/meta"
  if META="$(curl -fsSL --max-time 20 https://api.github.com/meta 2>/dev/null)"; then
    # node, not python3/jq: the claude-code feature guarantees a Node runtime in
    # this image, nothing guarantees the other two.
    printf '%s' "$META" \
      | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const m=JSON.parse(s);for(const k of ["git","api","web","packages"])for(const c of m[k]||[])if(!c.includes(":"))console.log(c)})' \
      | while read -r cidr; do ipset add allowed-domains "$cidr" -exist; done
  else
    # Honest failure: say so rather than silently shipping a policy that will
    # break `git push` in a way nobody connects back to this script.
    echo "init-firewall: WARNING could not fetch api.github.com/meta — GitHub ranges NOT allowlisted" >&2
  fi
fi

# Everything else is resolved by name. NOTE the real limitation: this is an
# A-record SNAPSHOT. A CDN that rotates addresses (npm, PyPI, most vendors)
# will eventually hand out an IP that isn't in the set, and the symptom is an
# intermittent timeout, not a clear denial. Re-running this script re-resolves;
# that is why it is wired to postStart rather than postCreate. If a domain
# proves too volatile, allowlist its published CIDR ranges instead.
while read -r domain; do
  case "$domain" in ''|'#'*) continue ;; esac
  domain="$(printf '%s' "$domain" | tr -d '[:space:]')"
  [ -z "$domain" ] && continue

  # `|| true`: getent exits 2 for a name that does not resolve, and under
  # `set -e` + pipefail that would end the script here, before the policy flips
  # to DROP. One dead hostname would leave the container with open egress.
  ips="$(getent ahostsv4 "$domain" 2>/dev/null | awk '{print $1}' | sort -u || true)"
  if [ -z "$ips" ]; then
    echo "init-firewall: WARNING could not resolve $domain — it will be BLOCKED" >&2
    continue
  fi
  for ip in $ips; do
    ipset add allowed-domains "$ip" -exist
  done
  echo "init-firewall: allowed $domain ($(printf '%s' "$ips" | tr '\n' ' '))"
done < "$ALLOWLIST"

iptables -A OUTPUT -m set --match-set allowed-domains dst -j ACCEPT

# --- flip the policy -------------------------------------------------------
iptables -P INPUT   DROP
iptables -P FORWARD DROP
iptables -P OUTPUT  DROP

# --- verify ----------------------------------------------------------------
# Assert BOTH directions. A firewall that blocks everything looks identical to a
# working one until the agent tries to reach the API, and a firewall that blocks
# nothing looks identical to a working one forever.
FAILED=0

if curl -fsS --max-time 5 https://example.com >/dev/null 2>&1; then
  echo "init-firewall: FAIL example.com is reachable — default-deny is not in effect" >&2
  FAILED=1
else
  echo "init-firewall: ok  example.com blocked"
fi

# 401/403 from the API is a success for our purposes: the TCP+TLS connection was
# established, which is all we are testing. Hence no -f.
if curl -sS --max-time 10 -o /dev/null https://api.anthropic.com/v1/messages 2>/dev/null; then
  echo "init-firewall: ok  api.anthropic.com reachable"
else
  echo "init-firewall: FAIL api.anthropic.com is NOT reachable — the agent cannot work" >&2
  FAILED=1
fi

if [ "$FAILED" -ne 0 ]; then
  echo "init-firewall: verification failed (see above)" >&2
  exit 1
fi

echo "init-firewall: done"
