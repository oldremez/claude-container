# uv-python — Python, or just `uvx` for one-off tools

Adds `ghcr.io/devcontainers-extra/features/uv:1`. `uv` fetches its own Python
interpreter, so this works on a non-Python base image without adding a separate
Python feature.

Two distinct reasons to want it:

1. **The project is Python.** Put `uv sync` in
   `postCreate.d/50-project-deps.sh`, not in this overlay's snippet.
2. **Something shells out to a Python tool.** `uvx <pkg>` runs a package in a
   throwaway environment. Common in agent containers for linters, security
   scanners, and vendor CLIs that only ship on PyPI.

## The pre-warm exists for a specific bug shape

The first `uvx <tool>` resolves the package *and* downloads an interpreter —
potentially minutes. When that first call happens inside application code with
its own timeout, the tool fails once and then works forever after: a
"can't reproduce" report with a real cause.

`postCreate.d/66-uv-prewarm.sh` pays that cost once, at create. Every command
in it should end in `|| true`: the tool is optional, so a network hiccup at
build time must not fail container creation.

## Interaction with the firewall

`uvx` needs `pypi.org` and `files.pythonhosted.org`, and a `git+https://…`
source needs GitHub. All are in the default allowlist — but note the pre-warm
runs at **create**, before the firewall exists, while a *runtime* `uvx` call
happens after it's active. A tool that only ever runs pre-warmed will hide a
missing allowlist entry until the day it needs a fresh download.
