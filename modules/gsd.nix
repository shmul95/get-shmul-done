{ self, ... }: {
  flake.homeManagerModules.default = { config, lib, pkgs, options, ... }: with lib;
  let
    cfg = config.programs.gsd;
    sys = pkgs.stdenv.hostPlatform.system;

    # Eval-time inputs are committed (no import-from-derivation); the
    # gsd-layout check proves they match the built tree.
    manifest = builtins.fromJSON (builtins.readFile ../pack-manifest.json);
    tmpl = builtins.fromJSON (builtins.readFile ../settings-fragment.tmpl.json);
    # Substitute on the parsed tree: fromJSON rejects strings carrying store-path context.
    subst = v:
      if builtins.isString v then
        builtins.replaceStrings [ "@out@" "@node@" ] [ "${cfg.configPackage}" "${pkgs.nodejs_22}" ] v
      else if builtins.isList v then map subst v
      else if builtins.isAttrs v then mapAttrs (_: subst) v
      else v;
    fragment = subst tmpl;

    hasComposer = lib.hasAttrByPath [ "programs" "agentConfig" "settings" ] options;

    link = dir: names: listToAttrs (map
      (n: nameValuePair "${cfg.configDir}/${dir}/${n}" { source = "${cfg.configPackage}/${dir}/${n}"; })
      names);
    whole = n: { "${cfg.configDir}/${n}".source = "${cfg.configPackage}/${n}"; };

    files = link "skills" manifest.skills
      // link "agents" manifest.agents
      // link "commands" (manifest.commands or [ ])
      // whole "get-shit-done"
      // whole "hooks";

    base = {
      home.packages = [ cfg.package ];
      home.file = files;
      assertions = [{
        assertion = hasComposer;
        message = "programs.gsd requires the spine settings composer (programs.agentConfig options are missing): import spine's Home Manager module or the composer module, then set programs.agentConfig.enable in the host.";
      }];
    };
    comp = optionalAttrs hasComposer { programs.agentConfig.settings.gsd = fragment; };
  in {
    options.programs.gsd = {
      enable = mkEnableOption "declarative GSD pack";

      package = mkOption {
        type    = types.package;
        default = self.packages.${sys}.gsd-cc;
        description = "gsd-cc: CLI tools gsd-sdk/gsd-tools.";
      };

      configPackage = mkOption {
        type    = types.package;
        default = self.packages.${sys}.gsd-claude-config;
        description = "Sandbox-built Claude config tree (skills, agents, hooks, get-shit-done).";
      };

      configDir = mkOption {
        type    = types.str;
        default = ".claude";
        description = "Claude config directory, relative to the home directory.";
      };
    };

    config = mkIf cfg.enable (mkMerge [ base comp ]);
  };
}
