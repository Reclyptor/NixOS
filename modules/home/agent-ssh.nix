_: {
  # SSH for coding agents that can never reach the YubiKey. yubikey-guard.nix
  # refuses plain `ssh` because the user's keys live on the card; this is the
  # one sanctioned way through, and only to the hosts listed below.
  #
  # `agent-ssh <alias> [command...]` runs the store's ssh with the user's
  # ssh_config ignored, no agent, no PKCS#11, a dedicated on-disk key, and no
  # password or keyboard prompts, so there is nothing left that could ask for a
  # touch. Host keys are pinned here by alias rather than by IP: the primary and
  # secondary networks both use 192.168.1.0/24, so an address alone says
  # nothing about which machine answered.
  #
  # Adding a host: put it in `hosts` (host key from `ssh-keyscan -t ed25519
  # <ip>`), switch, then authorize the key once with the host's password:
  #   ssh-copy-id -i ~/.ssh/agent_ed25519.pub <user>@<ip>
  flake.modules.homeManager.base =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      hosts = {
        # Steam Deck on the secondary network, through the `secondary`
        # WireGuard tunnel (workstation/wireguard.nix).
        deck = {
          hostName = "192.168.1.252";
          user = "deck";
          hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBTmZrMEWx4KIhnO3gLZAHPBqUT18NKZ7XkovMwXvSOc";
        };
      };

      keyFile = "${config.home.homeDirectory}/.ssh/agent_ed25519";

      knownHosts = pkgs.writeText "agent-ssh-known-hosts" (
        lib.concatStrings (lib.mapAttrsToList (alias: h: "${alias} ${h.hostKey}\n") hosts)
      );

      agentSsh = pkgs.writeShellApplication {
        name = "agent-ssh";
        text = ''
          usage() {
            echo "usage: agent-ssh <host> [command...]   hosts: ${lib.concatStringsSep " " (lib.attrNames hosts)}" >&2
            exit 2
          }

          [ $# -ge 1 ] || usage
          alias=$1
          shift

          case "$alias" in
            --list)
              printf '%s\n' ${lib.escapeShellArgs (lib.attrNames hosts)}
              exit 0
              ;;
            ${lib.concatStrings (
              lib.mapAttrsToList (alias: h: ''
                ${lib.escapeShellArg alias})
                  target=${lib.escapeShellArg "${h.user}@${h.hostName}"}
                  ;;
              '') hosts
            )}
            *)
              echo "agent-ssh: '$alias' is not an allowlisted host (modules/home/agent-ssh.nix)" >&2
              usage
              ;;
          esac

          if [ ! -f ${lib.escapeShellArg keyFile} ]; then
            echo "agent-ssh: ${keyFile} is missing; a home-manager switch creates it" >&2
            exit 1
          fi

          exec ${pkgs.openssh}/bin/ssh \
            -F /dev/null \
            -i ${lib.escapeShellArg keyFile} \
            -o IdentitiesOnly=yes \
            -o IdentityAgent=none \
            -o PKCS11Provider=none \
            -o PasswordAuthentication=no \
            -o KbdInteractiveAuthentication=no \
            -o BatchMode=yes \
            -o UserKnownHostsFile=${knownHosts} \
            -o GlobalKnownHostsFile=/dev/null \
            -o StrictHostKeyChecking=yes \
            -o HostKeyAlias="$alias" \
            -o ControlMaster=auto \
            -o ControlPath="''${XDG_RUNTIME_DIR:-/tmp}/agent-ssh-%C" \
            -o ControlPersist=10m \
            -o ConnectTimeout=15 \
            "$target" "$@"
        '';
      };
    in
    {
      home.packages = [ agentSsh ];

      # The private key stays out of the store and the repo. Created once,
      # never rotated or overwritten by activation.
      home.activation.agentSshKey = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [ ! -f ${lib.escapeShellArg keyFile} ]; then
          $DRY_RUN_CMD mkdir -p -m 0700 ${lib.escapeShellArg (dirOf keyFile)}
          $DRY_RUN_CMD ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" \
            -C "agent-ssh@${config.home.username}" -f ${lib.escapeShellArg keyFile}
        fi
      '';
    };
}
