_: {
  flake.modules.nixos.workstation = _: {
    nixpkgs.overlays = [
      (_final: prev: {
        code-cursor = prev.code-cursor.overrideAttrs (
          oldAttrs:
          let
            inherit (prev.stdenv) hostPlatform;

            # Define new sources with updated version
            sources = {
              x86_64-linux = prev.fetchurl {
                url = "https://downloads.cursor.com/production/0d3b96e46ce65af82ed74bc6f14883b33e1a0597/linux/x64/Cursor-3.32.10-x86_64.AppImage";
                hash = "sha256-SY0wanivqgcUexiOhs4RqULQmIRxyRTyfMzpKNj7iIo=";
              };
            };

            source = sources.${hostPlatform.system};
            pname = "cursor";
            version = "3.32.10";

            # Since 3.32 Cursor ships rg in its own @cursor/ripgrep-<platform>
            # package, and @vscode/ripgrep is only a resolver pointing at it, so
            # the shared vscode builder's swap for nixpkgs' rg targets a file
            # that no longer exists. Retarget it rather than drop it, or Cursor
            # falls back to its prebuilt binary. The assert turns a future
            # nixpkgs fix into a build failure instead of a silent no-op.
            oldRg = "resources/app/node_modules/@vscode/ripgrep/bin/rg";
            newRg = "resources/app/node_modules/@cursor/ripgrep-linux-x64/bin/rg";
          in
          assert prev.lib.assertMsg (prev.lib.hasInfix oldRg oldAttrs.postPatch)
            "code-cursor: nixpkgs no longer swaps ${oldRg}; drop the ripgrep retarget in cursor.nix";
          {
            # Override version and src with proper AppImage extraction
            inherit version;
            src =
              if hostPlatform.isLinux then
                prev.appimageTools.extract {
                  inherit pname version;
                  src = source;
                }
              else
                source;

            # Override sourceRoot to match new version
            sourceRoot =
              if hostPlatform.isLinux then "${pname}-${version}-extracted/usr/share/cursor" else "Cursor.app";

            # cursor-agent-exec ships a musl-compiled node module
            buildInputs = oldAttrs.buildInputs ++ [ prev.musl ];

            postPatch = builtins.replaceStrings [ oldRg ] [ newRg ] oldAttrs.postPatch;

            # Update passthru to include new sources
            passthru = oldAttrs.passthru // {
              inherit sources;
            };
          }
        );
      })
    ];
  };
}
