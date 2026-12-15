_: {
  flake.modules.nixos.workstation =
    { lib, ... }:
    {
      nixpkgs.overlays = [
        (
          final: prev:
          let
            version = "GE-Proton11-19";
          in
          {
            # Ahead of nixpkgs' 11-12 for vkd3d-proton v3.2: under 11-12 the
            # RTX 5080 hangs the GPU (Xid 109) wherever Silver Palace streams
            # in a large scene, at any settings; see silverpalace.nix. One
            # version for everything that uses GE-Proton (Steam, Silver Palace,
            # Battle.net, jpgames), so the system carries a single Proton.
            #
            # The assert fails once nixpkgs ships this version or newer, so
            # the overlay gets dropped rather than quietly holding Proton back.
            proton-ge-bin =
              assert lib.assertMsg (lib.versionOlder prev.proton-ge-bin.version version)
                "overlays/proton-ge-bin.nix: nixpkgs ships ${prev.proton-ge-bin.version}; drop this overlay";
              prev.proton-ge-bin.overrideAttrs (old: {
                inherit version;
                # The derivation takes src from passthru.variants through
                # finalAttrs, which overrideAttrs' version check cannot see.
                __intentionallyOverridingVersion = true;
                passthru = old.passthru // {
                  variants = old.passthru.variants // {
                    x86_64-linux = {
                      toolName = "${version}-x86_64";
                      src = final.fetchzip {
                        url = "https://github.com/GloriousEggroll/proton-ge-custom/releases/download/${version}/${version}-x86_64.tar.gz";
                        hash = "sha256-Q4C1QvTd1Smnn4cisDpKZkmldcCVGdcdCBLLwsbTXr0=";
                      };
                    };
                  };
                };
              });
          }
        )
      ];
    };
}
