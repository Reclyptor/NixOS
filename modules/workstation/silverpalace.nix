_: {
  # Silver Palace (Happy Elements / Elementa Games) ships through its own
  # self-updating Windows launcher, not Steam, so this follows battlenet.nix
  # rather than steam.nix: umu drives a flake-pinned Proton, and only the
  # publisher's downloaded bytes live outside Nix.
  #
  # The client carries Tencent's Anti-Cheat Expert. Under Proton only its
  # user-mode layer runs (ACE-Base64.dll and the TPShell64 wrapper); the kernel
  # driver and service never start, because Wine cannot load drivers. That is
  # ACE's normal shape under Wine, not a pre-launch dormancy, and whether it
  # stays tolerated is a server-side policy this module cannot influence. See
  # SPEC/silverpalace.md for the evidence and the risk the user accepted.
  #
  # Keep the in-game Reflections and Global Illumination qualities at 3 or
  # lower; both are Lumen. Above that the GPU hangs on this RTX 5080 (driver
  # 595.112.07, GE-Proton11-12; Proton Experimental 11.0-20261203b behaves the
  # same): Reflections 4 on the first 3D frames, Reflections 5 (Cinematic) and
  # GI 4 in a later cutscene. The kernel logs `NVRM: Xid 109 ... CTX SWITCH
  # TIMEOUT name=SilverPalaceCli`, the screen freezes black on its last frame
  # while audio plays on, and Unreal then gives up with "GameThread timed out
  # waiting for RenderThread" or a GPU crash dump. With both at 3 and every
  # other group at maximum the game plays cleanly (verified 2026-12-14).
  #
  # Change them in the game's own menu. Editing sg.* in GameUserSettings.ini
  # does nothing: the game applies its preset from Saved/LocalCache/
  # GraphicsQuality.json and rewrites the .ini itself, which is also why none
  # of this is managed here. Picking any high preset, "Quality" included,
  # raises both again and brings the hang back.
  #
  # Two log lines look like suspects and are not: vkd3d-proton refusing two
  # WaveSize(64) compute pipelines (NVIDIA is wave32-only and refuses them on
  # Windows too; they are Unreal precaching variants it never uses), and the
  # D-Bus `dbus_pending_call_block` assertion printed when umu tears down.
  # Check `journalctl -k | grep Xid` before chasing either.
  flake.modules.nixos.workstation =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Own dataset, created out of band with `zfs create npool/data/silverpalace`
      # like battlenet and steam: a Wine prefix plus a ~34 GB client is churn
      # that does not belong in /home's snapshots.
      root = "/data/nvme/silverpalace";

      # Verified working with GE-Proton11-12 on 2026-12-11. Pinned by flake.lock
      # for the same reason as in battlenet.nix: a Proton that moves on its own
      # turns a regression into a mystery instead of a diff.
      protonPackage = pkgs.proton-ge-bin;

      # Launcher.exe is a 474 KB bootstrapper that updates and then starts the
      # real launcher in a versioned sibling directory (1.2.8.2345/ at install
      # time). That directory is renamed on every launcher update, so pointing
      # at the versioned exe would break the first time the launcher updates.
      # The installer's own Start Menu shortcut targets the bootstrapper too,
      # with the install directory as its working directory.
      installDir = "${root}/prefix/drive_c/Program Files/SilverPalaceLauncherGlobal";
      launcher = "${installDir}/Launcher.exe";

      # The patched gamemoderun from gamemode.nix, not pkgs.gamemode — the
      # upstream script preloads by soname and silently does nothing here.
      gamemoderun = "${config.programs.gamemode.package}/bin/gamemoderun";

      launch =
        {
          name,
          hud ? false,
        }:
        pkgs.writeShellScriptBin name ''
          set -euo pipefail

          if [ ! -f "${launcher}" ]; then
            echo "${name}: launcher not found at ${launcher}" >&2
            echo "${name}: install it into ${root}/prefix with the official installer first" >&2
            exit 1
          fi

          export WINEPREFIX=${root}/prefix

          # No umu-database or protonfixes entry exists for Silver Palace
          # (checked 2026-12-11), so the documented defaults are the honest
          # values.
          export GAMEID=umu-default
          export STORE=none

          # .steamcompattool, not the stub default output — see battlenet.nix.
          export PROTONPATH=${protonPackage.steamcompattool}

          # Shader caches on the dataset rather than ~/.cache. Both DXVK
          # spellings, since GE-Proton builds straddle the 3.0 rename.
          export DXVK_STATE_CACHE_PATH=${root}/cache
          export DXVK_SHADER_CACHE_PATH=${root}/cache
          export __GL_SHADER_DISK_CACHE=1
          export __GL_SHADER_DISK_CACHE_PATH=${root}/cache
          export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
          ${lib.optionalString hud "export MANGOHUD=1"}

          # Deliberately absent, each only for an observed failure:
          #   PROTON_ENABLE_WAYLAND=1   renders black on this compositor
          #                             (battlenet.nix); XWayland works
          #   SteamOS=1                 Steam Deck spoof some ACE games accept;
          #                             a terms-of-service risk the user takes
          #                             on deliberately, only if blocked
          #   newer GE-Proton / DW-Proton   first remedies if an ACE update
          #                             starts closing the game

          cd "${installDir}"
          exec ${gamemoderun} ${pkgs.umu-launcher}/bin/umu-run "${launcher}" "$@"
        '';

      silverpalace = launch { name = "silverpalace"; };
      silverpalace-hud = launch {
        name = "silverpalace-hud";
        hud = true;
      };
    in
    {
      # umu-launcher, winetricks and vulkan-tools already reach systemPackages
      # through battlenet.nix, and its loopback hostname fix applies here too.
      environment.systemPackages = [
        silverpalace
        silverpalace-hud

        (pkgs.makeDesktopItem {
          name = "silverpalace";
          desktopName = "Silver Palace";
          comment = "Happy Elements' Silver Palace launcher, under Proton";
          exec = "${silverpalace}/bin/silverpalace";
          icon = "applications-games";
          categories = [
            "Game"
            "RolePlaying"
          ];
          terminal = false;
        })
      ];
    };
}
