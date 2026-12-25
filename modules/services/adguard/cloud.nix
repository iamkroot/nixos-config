{
  config,
  pii,
  services,
  myUtils,
  hostKey,
  lib,
  ...
}:
let
  cfg = config.infra.dns.adguard;
  isCloud = hostKey == "cloud1";
  serviceName = "adguard-cloud";
  hostname = config.infra.services.hostnames.${serviceName};
  port = config.infra.services.ports.${serviceName};
  domain = config.infra.domain;

  common = import ./common.nix {
    inherit
      config
      pii
      services
      lib
      ;
  };

  caddyConfig =
    (myUtils.mkCaddyModule serviceName {
      authelia = false;
      targetHost = "127.0.0.1";
    })
      { inherit config pii services; };

  dohCaddyConfig =
    (myUtils.mkCaddyModule "doh" {
      authelia = false;
      portKey = serviceName;
      targetHost = "127.0.0.1";
      extraHostConfig = {
        extraConfig = ''
          handle /dns-query* {
            reverse_proxy 127.0.0.1:${toString port}
          }
          handle {
            abort
          }
        '';
      };
    })
      { inherit config pii services; };
in
{
  config = lib.mkIf (cfg.enable && isCloud) (
    lib.mkMerge [
      caddyConfig
      dohCaddyConfig
      (common.mkBaseAdguardConfig {
        inherit port hostname;
        certPath = "/var/lib/acme/${domain}/fullchain.pem";
        keyPath = "/var/lib/acme/${domain}/key.pem";
      })
      {
        networking.firewall.allowedTCPPorts = [ 853 ];
        networking.firewall.allowedUDPPorts = [ 853 ];

        systemd.services.adguardhome = {
          wants = [ "acme-${domain}.service" ];
          after = [ "acme-${domain}.service" ];
          serviceConfig = {
            SupplementaryGroups = [ config.services.caddy.group ];
          };
        };
      }
    ]
  );
}
