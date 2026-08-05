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
# Be clear about what that scoping is worth: most devcontainer base images
# ALREADY grant the remote user passwordless sudo, so anything running in this
# container can flush the rules if it decides to. This entry keeps the firewall
# working without widening anything; it is not what stops a determined process
# from undoing it. If you need that property, remove the image's own sudoers
# entry (/etc/sudoers.d/<user>) — and accept that apt-get and friends then need
# a password. See ../README.md.
FW_PATH="${WORKSPACE_FOLDER:-$PWD}/.devcontainer/firewall/init-firewall.sh"
printf '%s ALL=(root) NOPASSWD: %s\n' "$(whoami)" "$FW_PATH" \
  | sudo tee /etc/sudoers.d/devcontainer-firewall >/dev/null
sudo chmod 0440 /etc/sudoers.d/devcontainer-firewall
sudo visudo -cf /etc/sudoers.d/devcontainer-firewall >/dev/null

echo "    firewall tooling installed; init-firewall.sh runs on every container start"
