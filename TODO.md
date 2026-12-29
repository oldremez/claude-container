# TODO

Open work on this template. Remove an entry when it is done; if it taught us
something, the lesson goes to [docs/gotchas.md](docs/gotchas.md).

## Small

- Record whether a dev server notices an `.env` edit made on the host
  (`overlays/project-files/README.md`, marked unverified).
- If a second project needs its own image (`SETUP.md` Step 2), turn that procedure into an
  overlay. It needs a host-visible directory of its own for the mark, because it may not
  depend on `project-files`.

## Network control and credentials

- Enforce the egress allowlist from outside the container. That would also let
  the firewall overlay stop using `sudo` and keep `no-new-privileges`.
- Decide what to do about the forwarded SSH agent. The container sees every key
  the host agent offers, and can request signatures with any of them.
