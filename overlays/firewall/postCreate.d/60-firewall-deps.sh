# Install the firewall's tooling and allow it to run under sudo without a TTY.
#
# Runs at CREATE time (once, while the network is still open) so that
# postStart's init-firewall.sh has everything it needs on every subsequent
# start. Doing the apt-get from postStart would deadlock: the firewall blocks
# the package mirror it would need to install the firewall.
sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends \
  iptables ipset iproute2 dnsutils ca-certificates curl >/dev/null

# postStartCommand runs as the remote user with no TTY, so the one command it
# escalates must be NOPASSWD. Scoped to this single script rather than a blanket
# NOPASSWD:ALL.
#
# The script is only safe to run as root because the agent cannot edit it:
# .devcontainer/ is mounted read-only (gotchas #29).
FW_PATH="${WORKSPACE_FOLDER:-$PWD}/.devcontainer/firewall/init-firewall.sh"
printf '%s ALL=(root) NOPASSWD: %s\n' "$(whoami)" "$FW_PATH" \
  | sudo tee /etc/sudoers.d/devcontainer-firewall >/dev/null
sudo chmod 0440 /etc/sudoers.d/devcontainer-firewall
sudo visudo -cf /etc/sudoers.d/devcontainer-firewall >/dev/null

# Now drop the image's own blanket `NOPASSWD: ALL` entry (gotchas #26), or the
# scoping above means nothing: anything in here could flush the rules. Has to be
# the last sudo call in this file, and no later snippet may use sudo.
sudo rm -f "/etc/sudoers.d/$(whoami)"
if sudo -n true 2>/dev/null; then
  echo "    error: $(whoami) still has unrestricted sudo, so the firewall can be switched off." >&2
  echo "           This image grants it somewhere other than /etc/sudoers.d/$(whoami)." >&2
  return 1
fi

echo "    firewall tooling installed; init-firewall.sh runs on every container start"
