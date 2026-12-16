{ self, ... }: {
  flake.overlays.default = final: prev: {
    inherit (self.packages.${final.stdenv.hostPlatform.system}) gsd-cc gsd-claude-config;
  };
}
