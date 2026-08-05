# Pre-warm any `uvx` tool the project shells out to at runtime.
#
# Why bother: the first `uvx <tool>` resolves the package AND downloads an
# interpreter, which can take minutes. If that happens inside a code path with
# its own timeout budget, the tool "fails" the first time and works ever after
# — a bug report nobody can reproduce. Doing it once here removes the cold
# cache from the equation.
#
# Best-effort by design: a failure here (no network at build time, a moved
# package) must never fail container creation, because the tool is optional in
# the first place. Fill in or delete.
{{UV_PREWARM_COMMANDS}}
