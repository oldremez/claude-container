# Fail loudly at create time for secrets that didn't make it into the container.
#
# ${localEnv:FOO} silently resolves to "" when FOO is unset on the host, so the
# real symptom is a 401 from some API three steps into an agent run. Checking
# here converts that into one clear line at container creation.
#
# Prints only the NAME and whether it is set — never the value, never a prefix.
# This output goes to the container-creation log, which ends up in terminal
# scrollback, editor logs, and screen shares.
# shellcheck disable=SC2043  # the list is a placeholder; one variable is a legitimate case
for var in {{SECRET_ENV_VAR_LIST}}; do
  if [ -z "${!var:-}" ]; then
    echo "    warning: $var is empty in the container."
    echo "             Export it on the HOST before launching (devcontainer.json reads \${localEnv:$var})."
  else
    echo "    ok: $var is set"
  fi
done

# A .env file that lives only on the host is invisible here unless it is inside
# the workspace (bind-mounted) or explicitly passed. Say so once.
if [ -f "${WORKSPACE_FOLDER:-$PWD}/.env" ]; then
  echo "    .env present in the workspace (bind-mounted from the host)"
fi
