{
  config,
  pii,
  services,
  lib,
}:
let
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

  cloudEntries =
    (lib.mapAttrsToList (name: s: {
      subdomain = if (s.subdomain or null) != null then s.subdomain else name;
    }) (lib.filterAttrs (_: s: isCloudHost s.host) dnsServices))
    ++ (map (h: {
      subdomain = h.name;
    }) (lib.filter (h: h ? publicIp) (lib.attrValues pii.hosts)));

  meshHomelabEntries = lib.filter (e: e.meshIp != null) homelabEntries;
  homelabSubdomains = map (e: "${e.subdomain}.${domain}") homelabEntries;
  cloudSubdomains = map (e: "${e.subdomain}.${domain}") cloudEntries;
  cloudMeshSubdomains = map (e: "${e.subdomain}.${domain}") cloudMeshEntries;
  meshHomelabSubdomains = map (e: "${e.subdomain}.${domain}") meshHomelabEntries;
  lanExclude = lib.concatStringsSep "|" (
    lib.sort builtins.lessThan (
      lib.unique (homelabSubdomains ++ cloudSubdomains ++ cloudMeshSubdomains)
    )
  );
  meshExclude = lib.concatStringsSep "|" (
    lib.sort builtins.lessThan (
      lib.unique (meshHomelabSubdomains ++ cloudSubdomains ++ cloudMeshSubdomains)
    )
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
in
{
  inherit splitDnsRules;

  mkBaseAdguardConfig =
    {
      port,
      hostname,
      certPath,
      keyPath,
    }:
    {
      # Prevent systemd-resolved stub listener from conflicting with AdGuard on port 53
      services.resolved.settings.Resolve.DNSStubListener =
        lib.mkIf config.services.resolved.enable "false";

      services.adguardhome = {
        enable = true;

        settings = {
          inherit port;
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
            certificate_path = certPath;
            private_key_path = keyPath;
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
    };
}
