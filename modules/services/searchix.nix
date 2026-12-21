{
  config,
  myUtils,
  ...
}:
let
in
{
  imports = [
    (myUtils.mkCaddyModule "searchix" {
      authelia = false;
    })
  ];
  services.searchix = {
    enable = true;
    settings = {
      importer.updateAt = "12:00:00";
      web = {
        port = config.infra.services.ports.searchix;
        baseURL = "https://${config.infra.services.hostnames.searchix}";
        environment = "production";
      };
    };
  };
}
