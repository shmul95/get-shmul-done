# get-shmul-done

GSD (Get Shmul Done) — a structured workflow CLI for Claude Code, built for developers who ship with AI assistance. This repo packages the upstream get-shit-done tooling as a Nix flake plus a Home Manager module.

## What it provides

- `packages.<system>.gsd-cc`: the CLI (`get-shit-done-cc`, `gsd-sdk`, `gsd-tools`).
- `packages.<system>.gsd-claude-config`: the sandbox-built config tree (`skills/`, `agents/`, `get-shit-done/`, `hooks/`, `settings-fragment.json`).
- `homeManagerModules.default`: the module exposing `programs.gsd.{enable,package,configPackage,configDir}`.

## BREAKING CHANGE

The `claude-code`, `codex` and `copilot` packages, the `providers` and `minimal` options, the overlay entries and the activation-time installer are removed.

Consumers that took the `claude` binary from this repo (`providers = [ "claude-code" ]`) must provide it elsewhere (for example from nixpkgs or their own tool package) BEFORE bumping this input. Otherwise `claude` disappears from the host.

## How it works

- Config entries are linked per entry (symlinks) into `programs.gsd.configDir`; `get-shit-done/` and `hooks/` are linked wholesale.
- `gsd-dev-preferences` stays a writable file, not a symlink.
- Ownership policy: an APPEND note is added where the pack extends host-owned files, and the substituted skills list comes from `policy/substitutes.list`.
- The upstream self-update hook is dropped. Updates arrive through flake updates and a weekly bump workflow that tags releases `v<version>`.

## Adoption (Home Manager)

```nix
# flake.nix of the consuming config
inputs.gsd.url = "github:shmul95/get-shmul-done";
inputs.gsd.inputs.nixpkgs.follows = "nixpkgs";
inputs.gsd.inputs.home-manager.follows = "home-manager";
```

```nix
# Home Manager configuration
{
  imports = [ inputs.gsd.homeManagerModules.default ];

  programs.gsd.enable = true;

  # Requires the settings composer; the pack registers its settings fragment there.
  programs.agentConfig = {
    enable = true;
    # needed when several packs contribute hooks
    mergeKeys = [ "hooks" ];
  };
}
```

## Docs

-> Full docs: [cabanashmul.dev](https://cabanashmul.dev)
