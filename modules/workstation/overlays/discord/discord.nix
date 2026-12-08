_: {
  flake.modules.nixos.workstation = _: {
    nixpkgs.overlays = [
      (final: prev: {
        # nixos-unstable trails Discord's stable channel, and an outdated client
        # is the one Discord nags or refuses to start. sources.json is the
        # linux-stable entry nixpkgs' own updater writes, so it is exactly the
        # shape package.nix takes as `source`. To refresh:
        #   cp <nixpkgs>/pkgs/by-name/di/discord/{update.py,sources.json} <tmp>
        #   cd <tmp> && nix shell nixpkgs#python3 -c python3 -I update.py
        #   jq '."linux-stable"' sources.json > <this dir>/sources.json
        # The assert fires once nixpkgs ships this version or newer; drop the
        # pin then instead of letting it hold Discord back.
        #
        # 1.0.171 dropped the legacy module updater that read modules out of
        # ~/.config/discord/<version>/modules, which is where nixpkgs stages
        # them, so the client dies on "Cannot find module 'discord_desktop_core'".
        # Modules now resolve only through build_info.json's localModulesRoot.
        # This backports NixOS/nixpkgs@6199c76f81 (it points that root at the
        # store copy and disables the updater); the second assert fires once
        # the pinned nixpkgs carries it.
        discord =
          let
            source = prev.lib.importJSON ./sources.json;
            unwrapped = (prev.discord.override { inherit source; }).passthru.unwrappedDiscord;
          in
          assert prev.lib.assertMsg (prev.lib.versionOlder prev.discord.version source.version)
            "discord: nixpkgs ships ${prev.discord.version}, at or past the ${source.version} pin; drop the override in discord.nix";
          assert prev.lib.assertMsg (!prev.lib.hasInfix "localModulesRoot" unwrapped.postInstall)
            "discord: nixpkgs now sets localModulesRoot itself; drop the build_info.json backport in discord.nix";
          prev.discord.override {
            inherit source;
            unwrappedDiscord = unwrapped.overrideAttrs (old: {
              nativeBuildInputs = old.nativeBuildInputs ++ [ final.buildPackages.jq ];
              postInstall = ''
                for app in $out/opt/*/; do
                  jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                    "$app/resources/build_info.json" > build_info.json
                  install -m444 build_info.json "$app/resources/build_info.json"
                done
              ''
              + old.postInstall;
            });
          };

        # "Share Stream Audio" records the shared window's own PulseAudio sink-input,
        # so Discord needs that window's PID. It only gets one from WebRTC's X11
        # capturer; under Wayland it captures through the ScreenCast portal, which
        # reports no PID and carries no audio of its own, so the stream goes out with
        # a silent audio track. WebRTC picks its capturer off XDG_SESSION_TYPE, so
        # pinning it to x11 buys the X11 capturer. Proton games are XWayland clients
        # and stay capturable, as does `mpvx` (see overlays/mpv.nix).
        #
        # NIXOS_OZONE_WL is unset so the launcher adds no Wayland ozone flags and
        # Electron renders through XWayland like the capturer. Rendering Wayland
        # while capturing X11 left the browser process holding both display
        # connections, and that mixed mode crashed repeatedly mid-stream (native
        # SEGV/TRAP in the browser process alongside GPU-process exits); whole-app
        # X11 is the path every non-Wayland Discord user exercises.
        #
        # Stock `discord` keeps the portal path, which is the only way to share a
        # native Wayland window or a whole screen — at the cost of stream audio.
        # Discord is single-instance, so quit the running client before switching
        # launchers; otherwise the second one just focuses the first.
        discordx =
          final.runCommand "discordx-${final.discord.version}"
            {
              nativeBuildInputs = [ final.makeBinaryWrapper ];
              meta = {
                description = "Discord pinned to the X11 capture path so screen shares carry audio";
                inherit (final.discord.meta) homepage license;
                mainProgram = "discordx";
              };
            }
            ''
              makeWrapper ${final.discord}/bin/Discord $out/bin/discordx \
                --set XDG_SESSION_TYPE x11 \
                --unset NIXOS_OZONE_WL

              # MimeType is dropped so this entry never takes over discord:// links;
              # Icon=discord resolves against the discord package's own hicolor theme.
              mkdir -p $out/share/applications
              sed -e 's/^Exec=.*/Exec=discordx/' \
                  -e 's/^Name=.*/Name=Discord (X11 Capture)/' \
                  -e '/^MimeType=/d' \
                  ${final.discord}/share/applications/discord.desktop \
                  > $out/share/applications/discordx.desktop
            '';
      })
    ];
  };
}
