# Modded Minecraft servers, one folder each in /games/minecraft. To add one, as alex:
#   mkdir /games/minecraft/<name>, and unpack the server pack there
#     (Modrinth packs: mrpack-install; packwiz packs: packwiz)
#   write a start.sh there that runs it in the foreground, e.g.
#     export PATH=/etc/java/17/bin:$PATH
#     exec java -Xmx6G -jar server.jar nogui
#   mcs start <name>
# A started server comes back after crashes and reboots until `mcs stop`. Each needs its
# own server-port, from the range below.
#
# Mods are other people's code, so servers run as their own user, can only write to
# their own folder, and the firewall below keeps them off the home network and the
# tailnet. None of that covers what alex runs by hand, like a pack's installer.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  root = "/games/minecraft";
  user = "gameserver";
  chain = "games-out";
  ports = [
    {
      from = 25565;
      to = 25575;
    }
  ];

  # Which one a pack needs depends on its Minecraft version: 8 up to 1.16, 17 up to
  # 1.20.4, 21 up to 1.21, 25 from 26.1
  javas = {
    "8" = pkgs.jdk8_headless;
    "17" = pkgs.jdk17_headless;
    "21" = pkgs.jdk21_headless;
    "25" = pkgs.jdk25_headless;
  };

  tmux = "${pkgs.tmux}/bin/tmux";
  tmuxConf = pkgs.writeText "minecraft-tmux.conf" ''
    set -g history-limit 20000
    set -g status-right "Ctrl-b d to leave"
  '';

  # Types "stop" in the console and waits for Java to exit. systemd then ends whatever
  # is left, such as a start.sh that would start it again.
  stop = pkgs.writeShellScript "minecraft-stop" ''
    ${tmux} -S "$RUNTIME_DIRECTORY/tmux" send-keys C-u stop Enter || exit 0
    procs=/sys/fs/cgroup$(${pkgs.coreutils}/bin/cut -d: -f3 /proc/self/cgroup)/cgroup.procs
    java_running() {
      local pid comm
      while read -r pid; do
        read -r comm 2>/dev/null < "/proc/$pid/comm" || continue
        [ "$comm" = java ] && return 0
      done < "$procs"
      return 1
    }
    for _ in {1..90}; do
      java_running || exit 0
      ${pkgs.coreutils}/bin/sleep 1
    done
  '';

  mcs = pkgs.writeShellApplication {
    name = "mcs";
    text = ''
      usage() {
        echo "usage: mcs list | mcs start|stop|restart|console|logs <name>" >&2
        exit 1
      }

      cmd=''${1:-list}
      if [ "$cmd" = list ]; then
        for dir in ${root}/*/; do
          [ -d "$dir" ] || continue
          name=$(basename "$dir")
          printf '%-30s %s\n' "$name" "$(systemctl is-active "minecraft@$name" || true)"
        done
        exit
      fi

      [ $# -eq 2 ] || usage
      name=$2
      dir=${root}/$name
      unit=minecraft@$name.service
      if [[ ! $name =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]; then
        echo "mcs: names can only have letters, numbers, _ . and -" >&2
        exit 1
      fi
      if [ ! -d "$dir" ]; then
        echo "mcs: there's no $dir" >&2
        exit 1
      fi

      case $cmd in
        start | restart)
          if [ ! -f "$dir/start.sh" ]; then
            echo "mcs: $dir needs a start.sh that runs the server" >&2
            exit 1
          fi
          # Starts at boot for as long as this is here
          touch "$dir/.autostart"
          sudo systemctl reset-failed "$unit" 2>/dev/null || true
          sudo systemctl "$cmd" "$unit"
          ;;
        stop)
          rm -f "$dir/.autostart"
          sudo systemctl stop "$unit"
          ;;
        console)
          exec sudo -u ${user} ${tmux} -S "/run/minecraft-$name/tmux" attach
          ;;
        logs)
          exec tail -n 100 -F "$dir/logs/latest.log"
          ;;
        *) usage ;;
      esac
    '';
  };
in
{
  environment.systemPackages = [
    mcs
    javas."21" # plain `java`
    pkgs.btop
    pkgs.file
    pkgs.jq
    pkgs.mrpack-install
    pkgs.ncdu
    pkgs.p7zip
    pkgs.packwiz
    pkgs.rsync
    pkgs.tmux
    pkgs.unzip
    pkgs.wget
    pkgs.zip
  ]
  # java8, java17, ...
  ++ lib.mapAttrsToList (
    version: jdk:
    pkgs.runCommand "java${version}" { } ''
      mkdir -p $out/bin
      ln -s ${jdk}/bin/java $out/bin/java${version}
    ''
  ) javas;

  environment.etc = lib.mapAttrs' (
    version: jdk: lib.nameValuePair "java/${version}" { source = jdk; }
  ) javas;

  # Server packs come with programs and scripts made for ordinary Linux, like FTB's
  # installer
  programs.nix-ld.enable = true;

  users.users.${user} = {
    isSystemUser = true;
    group = user;
  };
  users.groups.${user} = { };
  # To edit what the servers write
  users.users.alex.extraGroups = [ user ];

  systemd.tmpfiles.rules = [
    "d /games 0755 alex users -"
    "d ${root} 0755 alex users -"
    "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash"
  ];

  systemd.services."minecraft@" = {
    description = "Minecraft server %i";
    after = [
      "firewall.service"
      "network-online.target"
    ];
    wants = [ "network-online.target" ];
    # Never without the firewall
    requires = [ "firewall.service" ];
    # Don't kick everyone off for a `rebuild`
    restartIfChanged = false;
    unitConfig.AssertPathExists = "${root}/%i/start.sh";
    # Give up on one that keeps crashing
    startLimitIntervalSec = 900;
    startLimitBurst = 5;
    environment = {
      HOME = "${root}/%i";
      PATH = lib.mkForce "/run/wrappers/bin:/run/current-system/sw/bin";
    };
    serviceConfig = {
      Type = "forking";
      User = user;
      Group = user;
      WorkingDirectory = "${root}/%i";
      RuntimeDirectory = "minecraft-%i";
      RuntimeDirectoryMode = "0700";
      # alex unpacks the files, and then both need to write to them
      UMask = "0002";
      ExecStartPre = [
        "+${pkgs.coreutils}/bin/chown -Rh ${user}:${user} ${root}/%i"
        "+${pkgs.coreutils}/bin/chmod -R ug+rwX ${root}/%i"
      ];
      ExecStart = "${tmux} -S \${RUNTIME_DIRECTORY}/tmux -f ${tmuxConf} new-session -d ${pkgs.bash}/bin/bash ./start.sh";
      ExecStop = stop;
      Restart = "always";
      RestartSec = 10;
      TimeoutStopSec = "2min";

      ProtectSystem = "strict";
      ReadWritePaths = "${root}/%i";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      CapabilityBoundingSet = "";
      NoNewPrivileges = true;
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
        "AF_NETLINK" # Java lists the network interfaces with it
      ];
    };
  };

  # NixOS can't `systemctl enable` a unit by hand, so this starts the ones `mcs start` marked
  systemd.services.minecraft-autostart = {
    description = "Start the Minecraft servers that were running";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-tmpfiles-setup.service" ];
    # Only at boot
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for mark in ${root}/*/.autostart; do
        [ -e "$mark" ] || continue
        name=$(basename "$(dirname "$mark")")
        systemctl start --no-block "minecraft@$name.service" || true
      done
    '';
  };

  networking.firewall = {
    allowedTCPPortRanges = ports;
    # Voice chat mods and server queries
    allowedUDPPortRanges = ports;

    # What the servers send: replies to players, this host, and the public internet
    # over IPv4, but nothing private
    extraCommands = ''
      ip46tables -N ${chain} 2>/dev/null || true
      ip46tables -F ${chain}
      ip46tables -A ${chain} -o lo -j RETURN
      ip46tables -A ${chain} -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
      ${lib.concatMapStrings
        (range: ''
          iptables -A ${chain} -d ${range} -j REJECT
        '')
        [
          "0.0.0.0/8"
          "10.0.0.0/8"
          "100.64.0.0/10" # Tailscale
          "169.254.0.0/16"
          "172.16.0.0/12"
          "192.168.0.0/16"
          "224.0.0.0/3"
        ]
      }
      ip6tables -A ${chain} -j REJECT
      ip46tables -D OUTPUT -m owner --uid-owner ${user} -j ${chain} 2>/dev/null || true
      ip46tables -I OUTPUT -m owner --uid-owner ${user} -j ${chain}
    '';
    extraStopCommands = ''
      ip46tables -D OUTPUT -m owner --uid-owner ${user} -j ${chain} 2>/dev/null || true
      ip46tables -F ${chain} 2>/dev/null || true
      ip46tables -X ${chain} 2>/dev/null || true
    '';
  };

  assertions = [
    {
      assertion = config.networking.firewall.enable && !config.networking.nftables.enable;
      message = "services/games is kept isolated by the iptables firewall";
    }
  ];
}
