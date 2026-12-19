{
  config,
  pkgs,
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
  isLocal =
    isCloud || cfg.location == "local" || cfg.location == "homelab1" || cfg.location == hostKey;
  serviceName = if isCloud then "adguard-cloud" else "adguard";
  hostname = config.infra.services.hostnames.${serviceName};
  port = config.infra.services.ports.${serviceName};
  domain = config.infra.domain;

  dnsServices = lib.filterAttrs (_: s: (s.dns or true) && (s.enable or true)) services;
  isCloudHost = h: pii.hosts.${h} ? publicIp;

  # FIXME: too much dup with dns-data.jq - need to DRY
  homelabEntries =
    (lib.mapAttrsToList (name: s: {
      subdomain = if (s.subdomain or null) != null then s.subdomain else name;
      ip = pii.hosts.${s.host}.localIp;
      meshIp = pii.hosts.${s.host}.tailscaleIp or null;
    }) (lib.filterAttrs (_: s: !(isCloudHost s.host)) dnsServices))
    ++ (map (h: {
      subdomain = h.name;
      ip = h.localIp;
      meshIp = h.tailscaleIp or null;
    }) (lib.filter (h: !(h ? publicIp) && (h ? localIp)) (lib.attrValues pii.hosts)))
    ++ [
      {
        subdomain = "dns";
        ip = pii.router2.localIp;
        meshIp = pii.router2.tailscaleIp or null;
      }
    ];

  cloudMeshEntries =
    (lib.mapAttrsToList
      (name: s: {
        subdomain = if (s.subdomain or null) != null then s.subdomain else name;
        ip = pii.hosts.${s.host}.tailscaleIp;
      })
      (
        lib.filterAttrs (
          _: s: (s.meshOnly or true) && (isCloudHost s.host) && (pii.hosts.${s.host} ? tailscaleIp)
        ) dnsServices
      )
    )
    ++ (map (h: {
      subdomain = h.name;
      ip = h.tailscaleIp;
    }) (lib.filter (h: (h ? tailscaleIp) && (h ? publicIp)) (lib.attrValues pii.hosts)));

  meshHomelabEntries = lib.filter (e: e.meshIp != null) homelabEntries;
  homelabSubdomains = map (e: "${e.subdomain}.${domain}") homelabEntries;
  cloudMeshSubdomains = map (e: "${e.subdomain}.${domain}") cloudMeshEntries;
  meshHomelabSubdomains = map (e: "${e.subdomain}.${domain}") meshHomelabEntries;
  lanExclude = lib.concatStringsSep "|" (
    lib.sort builtins.lessThan (lib.unique (homelabSubdomains ++ cloudMeshSubdomains))
  );
  meshExclude = lib.concatStringsSep "|" (
    lib.sort builtins.lessThan (lib.unique (meshHomelabSubdomains ++ cloudMeshSubdomains))
  );

  splitDnsRules =
    (map (e: "||${e.subdomain}.${domain}^$dnsrewrite=${e.ip},client=LAN,important") homelabEntries)
    ++ (map (
      e: "||${e.subdomain}.${domain}^$dnsrewrite=${e.meshIp},client=MESH,important"
    ) meshHomelabEntries)
    ++ (map (e: "||${e.subdomain}.${domain}^$dnsrewrite=${e.ip},important") cloudMeshEntries)
    ++ [
      (
        "||*.${domain}^$dnsrewrite=${pii.hosts.homelab1.localIp},client=LAN"
        + lib.optionalString (lanExclude != "") ",denyallow=${lanExclude}"
      )
    ]
    ++ lib.optional ((pii.hosts.homelab1.tailscaleIp or null) != null) (
      "||*.${domain}^$dnsrewrite=${pii.hosts.homelab1.tailscaleIp},client=MESH"
      + lib.optionalString (meshExclude != "") ",denyallow=${meshExclude}"
    );

  caddyConfig =
    (myUtils.mkCaddyModule serviceName {
      authelia = !isCloud;
      targetHost = "127.0.0.1";
      bypassAuthPaths = [ "/dns-query*" ];
      extraHostConfig =
        if isCloud then
          {
            extraConfig = ''
              handle /dns-query* {
                reverse_proxy 127.0.0.1:${toString port}
              }
              handle {
                @denied not remote_ip ${pii.networks.mesh.subnet} ${pii.networks.mesh.subnetV6} 127.0.0.1 ::1 private_ranges
                abort @denied
                reverse_proxy 127.0.0.1:${toString port}
              }
            '';
          }
        else
          {
            useACMEHost = hostname;
          };
    })
      { inherit config pii services; };
in
{
  config = lib.mkIf (cfg.enable && isLocal) (
    lib.mkMerge [
      caddyConfig
      {
        networking.firewall.allowedTCPPorts = if isCloud then [ 853 ] else [ 53 ];
        networking.firewall.allowedUDPPorts = if isCloud then [ 853 ] else [ 53 ];

        # Prevent systemd-resolved stub listener from conflicting with AdGuard on port 53
        services.resolved.settings.Resolve.DNSStubListener =
          lib.mkIf config.services.resolved.enable "false";

        services.adguardhome = {
          enable = true;

          settings = {
            port = port;
            dns = {
              bind_hosts = [ "0.0.0.0" ];
              port = 53;
              upstream_dns = [
                "https://dns.cloudflare.com/dns-query"
                "8.8.8.8"
              ];
            };
            tls = {
              enabled = true;
              server_name = hostname;
              allow_unencrypted_doh = true;
              port_https = 0; # Caddy handles HTTPS & DoH on 443
              port_dns_over_tls = 853; # TCP
              port_dns_over_quic = 853; # UDP

              # WARNING: AdGuard runs as the 'adguardhome' user.
              # It MUST have read permissions to wherever these files live.
              certificate_path =
                if isCloud then "/var/lib/acme/${domain}/fullchain.pem" else "/var/lib/acme/${hostname}/cert.pem";
              private_key_path =
                if isCloud then "/var/lib/acme/${domain}/key.pem" else "/var/lib/acme/${hostname}/key.pem";
            };

            clients.persistent = [
              {
                name = "LAN";
                ids = [
                  "192.168.1.0/24"
                  "127.0.0.1"
                  "::1"
                ];
                filtering_enabled = true;
                use_global_settings = true;
              }
              {
                name = "MESH";
                ids = [
                  pii.networks.mesh.subnet
                  pii.networks.mesh.subnetV6
                ];
                filtering_enabled = true;
                use_global_settings = true;
              }
            ];

            filtering.enabled = true;
            user_rules = splitDnsRules;
          };
        };
      }
      (lib.mkIf isCloud {
        systemd.services.adguardhome = {
          wants = [ "acme-${domain}.service" ];
          after = [ "acme-${domain}.service" ];
          serviceConfig = {
            SupplementaryGroups = [ config.services.caddy.group ];
          };
        };
      })
      (lib.mkIf (!isCloud) {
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
      })
    ]
  );
}
