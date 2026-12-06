{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.backplane;
  command =
    [
      "${cfg.package}/bin/backplane-serve"
      "--foreground"
      "--home"
      # Never reuse 0.14's state as a native home; the importer requires disjoint homes.
      "/var/lib/backplane-hub"
      "--host"
      cfg.host
      "--port"
      (toString cfg.port)
    ]
    ++ lib.optional (!cfg.tailscale.enable) "--no-tailscale";
in {
  options.services.backplane = {
    enable = lib.mkEnableOption "the Backplane headless hub";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix {};
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "Backplane package providing the native backplane-serve hub.";
    };
    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address on which the hub listens.";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 3787;
      description = "TCP port on which the hub listens.";
    };
    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [];
      description = "Additional tools available to the hub, agents, and CAD jobs.";
    };
    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
      description = "Nonsecret environment variables. Use environmentFile for secrets.";
    };
    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/run/secrets/backplane";
      description = "Absolute path outside the Nix store to a systemd environment file containing secrets.";
    };
    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open the hub TCP port in the firewall.";
    };
    tailscale.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable upstream Tailscale integration and add its CLI and weak service dependencies.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          cfg.environmentFile
          == null
          || (
            lib.hasPrefix "/" cfg.environmentFile
            && cfg.environmentFile != builtins.storeDir
            && !lib.hasPrefix "${builtins.storeDir}/" cfg.environmentFile
          );
        message = "services.backplane.environmentFile must be an absolute string path outside the Nix store.";
      }
    ];

    users.groups.backplane = {};
    users.users.backplane = {
      isSystemUser = true;
      group = "backplane";
      home = "/var/lib/backplane";
      linger = true;
    };

    # Keep a user manager available to tools invoked by the hub.
    security.pam.services.backplane.startSession = true;
    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [cfg.port];

    systemd.services.backplane = {
      description = "Backplane headless hub";
      wantedBy = ["multi-user.target"];
      wants =
        ["network-online.target"]
        ++ lib.optionals cfg.tailscale.enable ["tailscaled.service" "tailscaled-autoconnect.service"];
      after =
        ["network-online.target" "systemd-user-sessions.service"]
        ++ lib.optionals cfg.tailscale.enable ["tailscaled.service" "tailscaled-autoconnect.service"];
      path =
        (with pkgs; [bash coreutils findutils gnugrep gnused gawk git which systemd])
        ++ lib.optional cfg.tailscale.enable pkgs.tailscale
        ++ cfg.extraPackages;
      environment =
        cfg.environment
        // {
          HOME = "/var/lib/backplane";
          XDG_CACHE_HOME = "/var/cache/backplane";
          # Offer the old state for manual import; do not enable BACKPLANE_IMPORT_AUTO.
          BACKPLANE_IMPORT_FROM = "/var/lib/backplane";
          BACKPLANE_NO_UPDATE = "1";
        };
      serviceConfig =
        {
          Type = "simple";
          User = "backplane";
          Group = "backplane";
          PAMName = "backplane";
          StateDirectory = ["backplane" "backplane-hub"];
          CacheDirectory = "backplane";
          StateDirectoryMode = "0700";
          CacheDirectoryMode = "0700";
          UMask = "0077";
          WorkingDirectory = "/var/lib/backplane-hub";
          Restart = "on-failure";
          RestartSec = 5;
          ExecStart = pkgs.writeShellScript "backplane-serve" ''
            export XDG_RUNTIME_DIR="/run/user/$(${pkgs.coreutils}/bin/id -u)"
            export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
            exec ${lib.escapeShellArgs command}
          '';
        }
        // lib.optionalAttrs (cfg.environmentFile != null) {
          EnvironmentFile = cfg.environmentFile;
        };
    };
  };
}
