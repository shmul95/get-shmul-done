---
name: gsd-update
description: "GSD is Nix-managed: update via flake update or spine update, not in-place"
---

# gsd-update (Nix-managed)

This install is built by Nix and lives in the read-only store, so GSD cannot
update itself in place.

To update GSD:

1. In the consuming flake run `nix flake update gsd` (or, once available,
   `spine update`).
2. Rebuild and switch to the new generation.

The pinned version lives in `modules/packages/gsd.nix` of get-shmul-done and
is bumped by its weekly bump workflow. Tell the user this; do nothing else.
