{ self, ... }: {
  flake.homeManagerModules.default = { config, lib, pkgs, ... }: with lib;
  let
    cfg = config.programs.gsd;
    sys = pkgs.stdenv.hostPlatform.system;
  in {
    options.programs.gsd = {
      enable = mkEnableOption "declarative GSD pack";

      package = mkOption {
        type    = types.package;
        default = self.packages.${sys}.gsd-cc;
        description = "gsd-cc: CLI tools gsd-sdk/gsd-tools.";
      };

      configDir = mkOption {
        type    = types.str;
        default = ".claude";
        description = "Claude config directory, relative to the home directory.";
      };
    };

    config = mkIf cfg.enable {
      # Per-entry linking and the composer fragment are added in plan 04.
      home.packages = [ cfg.package ];
    };
  };
}
