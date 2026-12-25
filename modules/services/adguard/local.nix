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
  isLocal =
    hostKey != "cloud1"
    && (cfg.location == "local" || cfg.location == "homelab1" || cfg.location == hostKey);
  serviceName = "adguard";
  hostname = config.infra.services.hostnames.${serviceName};
  port = config.infra.services.ports.${serviceName};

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
      authelia = true;
      targetHost = "127.0.0.1";
      bypassAuthPaths = [ "/dns-query*" ];
      extraHostConfig = {
        useACMEHost = hostname;
      };
    })
      { inherit config pii services; };
in
{
  config = lib.mkIf (cfg.enable && isLocal) (
    lib.mkMerge [
      caddyConfig
      (common.mkBaseAdguardConfig {
        inherit port hostname;
        certPath = "/var/lib/acme/${hostname}/cert.pem";
        keyPath = "/var/lib/acme/${hostname}/key.pem";
      })
      {
        networking.firewall.allowedTCPPorts = [ 53 ];
        networking.firewall.allowedUDPPorts = [ 53 ];

        systemd.services.adguardhome = {
          # 1. Don't start AdGuard until the certificate is successfully generated
          wants = [ "acme-${hostname}.cert.service" ];
          after = [
            "acme-${hostname}.cert.service"
            "systemd-tmpfiles-setup.service"
          ];

          serviceConfig = {
            # 2. Grant the dynamic user read access to the ACME group
            SupplementaryGroups = [ "adguard-cert" ];
          };
        };

        vaultix.secrets."duckdns-token".file = "${pii.duckdnsToken}";

        security.acme.certs.${hostname} = {
          dnsProvider = "duckdns";
          credentialFiles = {
            "DUCKDNS_TOKEN_FILE" = config.vaultix.secrets.duckdns-token.path;
          };
          group = "adguard-cert";
        };

        users.groups.adguard-cert = { };
        systemd.tmpfiles.rules = [
          "d /var/lib/acme/${hostname} 0750 acme adguard-cert - -"
          "z /var/lib/acme/${hostname}/* 0640 acme adguard-cert - -"
        ];
        users.users.caddy.extraGroups = [ "adguard-cert" ];
      }
    ]
  );
}
