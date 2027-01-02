# Applications as sandboxed systemd services, without Docker:
#
#   dotfiles.apps.blog = {
#     command = lib.getExe blog.packages.x86_64-linux.default;
#     port = 3000;
#     domain = "blog.example.com";   # public, through Cloudflare Tunnel
#   };
#
# The unit is `app-blog`; adjust it with systemd.services.app-blog if needed.
{ config, lib, ... }:

let
  cfg = config.dotfiles;
  apps = lib.attrValues cfg.apps;
  public = lib.filter (app: app.domain != null) apps;
  tunnel = cfg.cloudflareTunnel;
in
{
  options.dotfiles = {
    cloudflareTunnel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Tunnel UUID. Its credentials JSON is the `cloudflare-tunnel` secret.";
    };

    apps = lib.mkOption {
      default = { };
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            command = lib.mkOption {
              type = lib.types.str;
              description = "Command to run. It must listen on $HOST:$PORT.";
            };
            port = lib.mkOption { type = lib.types.port; };
            environment = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = { };
            };
            secretEnv = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Load the `<name>-env` secret, a block of NAME=value lines.";
            };
            domain = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Public hostname served through the Cloudflare Tunnel.";
            };
            tailnet = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Also expose the port to the tailnet.";
            };
          };
        }
      );
    };
  };

  config = {
    assertions = [
      {
        assertion = lib.allUnique (map (app: app.port) apps);
        message = "Two dotfiles.apps use the same port.";
      }
      {
        assertion = lib.allUnique (map (app: app.domain) public);
        message = "Two dotfiles.apps use the same domain.";
      }
      {
        assertion = public == [ ] || tunnel != null;
        message = "An app with a domain requires dotfiles.cloudflareTunnel.";
      }
      {
        assertion = lib.all (app: !app.tailnet) apps || config.services.tailscale.enable;
        message = "An app with tailnet = true requires services.tailscale.enable.";
      }
    ];

    systemd.services = lib.mapAttrs' (
      name: app:
      lib.nameValuePair "app-${name}" {
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        environment = {
          # Tailnet apps listen everywhere; the firewall admits only tailscale0.
          HOST = if app.tailnet then "0.0.0.0" else "127.0.0.1";
          PORT = toString app.port;
          HOME = "%S/app-${name}";
        }
        // app.environment;
        serviceConfig = {
          ExecStart = app.command;
          EnvironmentFile = lib.mkIf app.secretEnv config.sops.secrets."${name}-env".path;
          Restart = "always";
          RestartSec = 2;
          # Persistent data: /var/lib/app-<name>, the only writable directory.
          StateDirectory = "app-${name}";
          WorkingDirectory = "%S/app-${name}";
          DynamicUser = true;
          ProtectHome = true;
          ProtectProc = "invisible";
          ProtectClock = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectControlGroups = true;
          PrivateDevices = true;
          CapabilityBoundingSet = "";
          # AF_NETLINK: getifaddrs(), such as os.networkInterfaces() in Node.js.
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
            "AF_NETLINK"
          ];
          RestrictNamespaces = true;
          LockPersonality = true;
          SystemCallArchitectures = "native";
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
          ];
        };
      }
    ) cfg.apps;

    networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = map (
      app: app.port
    ) (lib.filter (app: app.tailnet) apps);

    sops.secrets = lib.mkMerge [
      (lib.mapAttrs' (
        name: _:
        lib.nameValuePair "${name}-env" {
          restartUnits = [ "app-${name}.service" ];
        }
      ) (lib.filterAttrs (_: app: app.secretEnv) cfg.apps))
      (lib.mkIf (tunnel != null) {
        cloudflare-tunnel.restartUnits = [ "cloudflared-tunnel-${tunnel}.service" ];
      })
    ];

    services.cloudflared = lib.mkIf (tunnel != null) {
      enable = true;
      tunnels.${tunnel} = {
        credentialsFile = config.sops.secrets.cloudflare-tunnel.path;
        default = "http_status:404";
        ingress = lib.listToAttrs (
          map (app: lib.nameValuePair app.domain "http://127.0.0.1:${toString app.port}") public
        );
      };
    };
  };
}
