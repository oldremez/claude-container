# Check that each project-scoped MCP server's command actually exists in the
# container.
#
# The failure this catches: .mcp.json is written on the host against
# host-installed binaries, then the container has none of them. Claude Code
# reports this as a server that fails to start, mid-session, in a line that is
# easy to scroll past — and the agent then works without those tools while
# appearing perfectly healthy.
MCP_FILE="${WORKSPACE_FOLDER:-$PWD}/.mcp.json"

if [ ! -f "$MCP_FILE" ]; then
  echo "    no .mcp.json — skipping"
else
  # One line per server: "<name><tab><command or ->".
  # shellcheck disable=SC2016  # the node -e script must NOT be expanded by the shell
  while IFS=$'\t' read -r name cmd; do
    [ -z "$name" ] && continue
    if [ "$cmd" = "-" ]; then
      echo "    $name: remote/url server — not checked"
    elif command -v "$cmd" >/dev/null 2>&1; then
      echo "    $name: ok ($cmd)"
    else
      echo "    warning: $name — command \"$cmd\" is not on PATH in this container"
    fi
  done < <(MCP_FILE="$MCP_FILE" node -e '
    const fs = require("fs");
    let cfg;
    try { cfg = JSON.parse(fs.readFileSync(process.env.MCP_FILE, "utf8")); }
    catch (e) { console.error("    warning: .mcp.json is not valid JSON:", e.message); process.exit(0); }
    for (const [name, s] of Object.entries(cfg.mcpServers || {})) {
      console.log([name, s.command || "-"].join("\t"));
    }
  ')
fi
