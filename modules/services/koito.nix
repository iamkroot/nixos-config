{
  config,
  pii,
  myUtils,
  nixpkgs,
  ...
}:
{
  nixpkgs.config.permittedInsecurePackages = [
    # it is meshOnly
    "koito-0.3.2"
  ];
  imports = [
    (myUtils.mkCaddyModule "koito" {
      authelia = true;
      bypassAuthPaths = [
        "/apis/*"
      ];
    })
  ];
  myAuthelia.accessRules = [
    {
      domain = [ config.infra.services.hostnames.koito ];
      policy = "one_factor";
      subject = [
        "group:basic_users"
        "group:lldap_admin"
      ];
    }
  ];
  vaultix.secrets."koito/pwd" = { };
  vaultix.templates."koito.env" = {
    content = ''
      KOITO_DEFAULT_PASSWORD=${config.vaultix.placeholder."koito/pwd"}
    '';
  };
  systemd.services.koito = {
    after = [ "vaultix-activate.service" ];
    requires = [ "vaultix-activate.service" ];
  };
  services.koito = {
    enable = true;
    environment = {
      KOITO_LISTEN_PORT = config.infra.services.ports.koito;
      KOITO_LOGIN_GATE = "false";
      KOITO_DEFAULT_USERNAME = pii.primaryUser;
      KOITO_CONFIG_DIR = "/var/lib/koito";
      KOITO_FETCH_IMAGES_DURING_IMPORT = "true";
      KOITO_ARTIST_SEPARATORS_REGEX = "\\s*([,·/;]|ft[.])\\s";
    };
    environmentFile = config.vaultix.templates."koito.env".path;
  };
}
