{ self, ... }: {
  perSystem = { pkgs, self', ... }:
    let
      lib = pkgs.lib;
      manifest = builtins.fromJSON (builtins.readFile ../pack-manifest.json);
      cfgPkg = self'.packages.gsd-claude-config;

      mkHm = extra: self.inputs.home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          ../tests/composer-stub.nix
          self.homeManagerModules.default
          {
            home.username = "gsd-check";
            home.homeDirectory = "/home/gsd-check";
            home.stateVersion = "25.05";
          }
          extra
        ];
      };

      # HM throws on failed assertions; to read them, evaluate our module alone
      # (stubs for the HM options it touches, NO composer) with HM's lib.
      extLib = import (self.inputs.home-manager + "/modules/lib/stdlib-extended.nix") lib;
      mkBare = extra: extLib.evalModules {
        specialArgs = { inherit pkgs; };
        modules = [
          {
            options.assertions = lib.mkOption { type = lib.types.listOf lib.types.raw; default = [ ]; };
            options.home.file = lib.mkOption { type = lib.types.attrsOf lib.types.raw; default = { }; };
            options.home.packages = lib.mkOption { type = lib.types.listOf lib.types.raw; default = [ ]; };
            options.home.activation = lib.mkOption { type = lib.types.attrsOf lib.types.raw; default = { }; };
          }
          self.homeManagerModules.default
          extra
        ];
      };

      on = { programs.gsd.enable = true; };
      hm = mkHm on;
      hm2 = mkHm { programs.gsd.enable = true; programs.gsd.configDir = ".config/claude-x"; };
      bare = mkBare on;

      keysUnder = dir: cfg: lib.sort (a: b: a < b) (builtins.attrNames
        (lib.filterAttrs (n: _: lib.hasPrefix "${dir}/" n || n == dir) cfg.config.home.file));
      expected = dir: lib.sort (a: b: a < b) (
        map (n: "${dir}/skills/${n}") manifest.skills
        ++ map (n: "${dir}/agents/${n}") manifest.agents
        ++ map (n: "${dir}/commands/${n}") (manifest.commands or [ ])
        ++ [ "${dir}/get-shit-done" "${dir}/hooks" ]);

      fileKeys = hm.config.home.file;
      activationText = builtins.toJSON (
        lib.mapAttrs (_: v: if builtins.isAttrs v then (v.data or "") else toString v)
          hm.config.home.activation);
      frag = hm.config.programs.agentConfig.settings.gsd;
      nc = builtins.unsafeDiscardStringContext;
      fragJson = nc (builtins.toJSON frag);
      bareFailed = map (a: a.message) (builtins.filter (a: !a.assertion) bare.config.assertions);

      checks = {
        "key set equals manifest-derived set" = keysUnder ".claude" hm == expected ".claude";
        "configDir re-roots keys" = keysUnder ".config/claude-x" hm2 == expected ".config/claude-x"
          && keysUnder ".claude" hm2 == [ ];
        "no whole-dir entry" = !(lib.any (k: builtins.hasAttr k fileKeys) [ ".claude/skills" ".claude/agents" ".claude/commands" ]);
        "no gsd-dev-preferences entry" = !(lib.any (k: lib.hasInfix "gsd-dev-preferences" k) (builtins.attrNames fileKeys));
        "sources come from configPackage" = lib.all
          (k: lib.hasPrefix (nc (toString cfgPkg)) (nc (toString fileKeys.${k}.source)))
          (keysUnder ".claude" hm);
        "no activation mention of installer" =
          !(lib.any (w: lib.hasInfix w activationText) [ "get-shit-done-cc" "npx" "npm" ]);
        "fragment has statusLine and hooks" = frag ? statusLine && frag ? hooks;
        "fragment substituted" = !(lib.hasInfix "@out@" fragJson) && !(lib.hasInfix "@node@" fragJson)
          && lib.hasInfix (nc (toString cfgPkg)) fragJson && lib.hasInfix (nc (toString pkgs.nodejs_22)) fragJson;
        "module does not enable composer" = hm.config.programs.agentConfig.enable == false;
        "bare eval has exactly one failed assertion" = builtins.length bareFailed == 1;
        "assertion message names composer" = bareFailed != [ ]
          && lib.hasInfix "programs.agentConfig" (builtins.head bareFailed)
          && lib.hasInfix "settings composer" (builtins.head bareFailed);
        "bare eval adds no composer fragment" = !(bare.config ? programs && bare.config.programs ? agentConfig);
      };
      failures = lib.attrNames (lib.filterAttrs (_: v: !v) checks);

      links = lib.concatMapStringsSep "\n" (k:
        ''mkdir -p "$HOME/$(dirname ${lib.escapeShellArg k})"; ln -s ${lib.escapeShellArg (toString fileKeys.${k}.source)} "$HOME/${k}"'')
        (keysUnder ".claude" hm);
    in {
      checks.gsd-module = pkgs.runCommand "gsd-module" { } ''
        ${lib.optionalString (failures != [ ]) ''
          printf 'FAILED: %s\n' ${lib.escapeShellArgs failures} >&2
          printf 'assertion messages: %s\n' ${lib.escapeShellArg (builtins.toJSON bareFailed)} >&2
          exit 1
        ''}
        # Temp-HOME simulation. Assumes a non-root build user, so store links are
        # checked with `test ! -w` rather than an attempted write.
        export HOME=$TMPDIR/home
        mkdir -p "$HOME/.claude/skills/gsd-dev-preferences"
        ${links}
        echo user > "$HOME/.claude/skills/gsd-dev-preferences/SKILL.md"
        test -w "$HOME/.claude/skills/gsd-dev-preferences/SKILL.md"
        test ! -L "$HOME/.claude/skills/gsd-dev-preferences"
        test ! -w "$HOME/.claude/skills/gsd-fast/SKILL.md"
        test -L "$HOME/.claude/skills/gsd-fast"
        echo "ok: per-entry links, composer fragment, assertion text" > $out
      '';
    };
}
