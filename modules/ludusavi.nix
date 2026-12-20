{
  config,
  pkgs,
  ...
}:
{
  home.packages = [ pkgs.ludusavi ];

  # Ascendara on Linux only looks for its Ludusavi helper at ~/.ascendara/ludusavi.
  home.file.".ascendara/ludusavi" = {
    source = "${pkgs.ludusavi}/bin/ludusavi";
    force = true;
  };

  # Share backups with Ascendara in the dedicated ~/.local/share/ludusavi dataset.
  xdg.configFile."ludusavi/config.yaml" = {
    text = ''
      backup:
        path: ${config.home.homeDirectory}/.local/share/ludusavi
      restore:
        path: ${config.home.homeDirectory}/.local/share/ludusavi
      redirects:
        - kind: bidirectional
          source: ${config.home.homeDirectory}
          target: /home/ascendara_user
    '';
    force = true;
  };
}
