# Local stand-in for spine's settings composer: same option types for the
# parts the gsd pack touches. Real-composer integration is verified in Phase 10.
{ lib, ... }: {
  options.programs.agentConfig = {
    enable = lib.mkEnableOption "composed agent settings file";
    settings = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = { };
    };
    configDir = lib.mkOption { type = lib.types.str; default = ".claude"; };
  };
}
