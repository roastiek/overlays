self: super: {
  kuzu = self.python3Packages.callPackage ./pkgs/kuzu { };

  uv-fhs =
    let
      uv = self.buildFHSEnv {
        inherit (super.uv) pname version;
        targetPkgs = pkgs: [
          pkgs.stdenv.cc.cc.lib
          pkgs.libz
        ];
        runScript = "${super.uv}/bin/uv";
      };
      uvx = self.buildFHSEnv {
        inherit (super.uv) pname version;
        targetPkgs = pkgs: [
          pkgs.stdenv.cc.cc.lib
          pkgs.libz
        ];
        runScript = "${super.uv}/bin/uvx";
        executableName = "uvx";
      };
    in
    self.symlinkJoin {
      inherit (super.uv) name pname version;
      paths = [
        uv
        uvx
        super.uv
      ];
    };

  mnemebrain-lite = self.callPackage ./pkgs/mnemebrain-lite {
    inherit (self) kuzu;
  };
  mnemebrain-mcp = self.callPackage ./pkgs/mnemebrain-mcp { };
}
