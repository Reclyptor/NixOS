_: {
  flake.modules.homeManager.base =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # The one definition of "a yazi window": the Super+E bind, the
      # inode/directory desktop entry and the FileManager1 shim all run this.
      # The class lets Hyprland rules target the file manager apart from
      # ordinary kitty windows.
      yaziWindow = pkgs.writeShellApplication {
        name = "yazi-window";
        text = ''
          exec ${lib.getExe config.programs.kitty.package} --class yazi \
            ${lib.getExe config.programs.yazi.finalPackage} "$@"
        '';
      };

      fileManager1 = pkgs.writers.writePython3 "yazi-file-manager1" {
        libraries = [ pkgs.python3Packages.dbus-fast ];
        # F722/F821: dbus-fast takes D-Bus signatures from string annotations
        # ("as", "s"), which flake8 misreads as broken forward references.
        flakeIgnore = [
          "E501"
          "F722"
          "F821"
        ];
      } ./file-manager1.py;
    in
    {
      programs.yazi = {
        enable = true;
        enableBashIntegration = false;
        enableFishIntegration = false;
        enableNushellIntegration = false;
        enableZshIntegration = false;

        # Image, GIF, video, PDF, archive and JSON previews are built into
        # yazi since 25.2.7 (preset plugins), so no plugin is installed here —
        # the preset previewers shell out to the tools below.

        # Companion tools from the official docs dependency list, added to
        # yazi's wrapper PATH. Already on the machine elsewhere: fd, rg
        # (neovim), imagemagick (forensics), ffmpeg-full, poppler-utils,
        # p7zip (system), wl-clipboard (desktop).
        extraPackages = with pkgs; [
          chafa # image and animated GIF preview
          ffmpegthumbnailer # video thumbnails
          file # mime type detection (required by yazi)
          fzf # quick file submatching
          jq # JSON preview
          unar # RAR archive listing
          zoxide # smarter cd / z jump
        ];
      };

      home.packages = [ yaziWindow ];

      # Double-click target for folders, set as the inode/directory default
      # in xdg.nix. yazi's packaged yazi.desktop is Terminal=true, which
      # nothing in this Hyprland setup honours (see nvim-kitty.desktop).
      home.file.".local/share/applications/yazi-kitty.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Yazi (Kitty)
        GenericName=File Manager
        Comment=Browse files in yazi inside Kitty
        Exec=${lib.getExe yaziWindow} %F
        Icon=yazi
        Terminal=false
        MimeType=inode/directory;
        Categories=System;FileManager;
      '';

      # "Show in folder" from browsers, Discord and Steam. The bus starts the
      # unit on the first call, so nothing runs until something asks.
      xdg.dataFile."dbus-1/services/org.freedesktop.FileManager1.service".text = ''
        [D-BUS Service]
        Name=org.freedesktop.FileManager1
        Exec=${fileManager1} ${lib.getExe yaziWindow}
        SystemdService=yazi-file-manager1.service
      '';

      systemd.user.services.yazi-file-manager1 = {
        Unit.Description = "org.freedesktop.FileManager1 answered by yazi";
        Service = {
          Type = "dbus";
          BusName = "org.freedesktop.FileManager1";
          ExecStart = "${fileManager1} ${lib.getExe yaziWindow}";
        };
      };
    };
}
