{
  lib,
  fetchurl,
  appimageTools,
  asar,
  python3,
  nix-update-script,
  sources ? (builtins.fromTOML (builtins.readFile ../../versions.toml)).ascendara,
}:
let
  pname = "ascendara";
  inherit (sources) version hash;
  src = fetchurl {
    url = "https://github.com/ascendara/ascendara/releases/download/${version}/Ascendara-${version}.AppImage";
    inherit hash;
  };

  appimageContents = appimageTools.extract {
    inherit pname src version;
    postExtract = ''
      ${lib.getExe asar} extract $out/resources/app.asar app
      ${python3}/bin/python3 ${./patch-app.py} app
      ${lib.getExe asar} pack app $out/resources/app.asar
      rm -rf app
    '';
  };

  meta = {
    description = "Game downloader and launcher with debrid, torrent, and store integrations";
    homepage = "https://github.com/ascendara/ascendara";
    changelog = "https://github.com/ascendara/ascendara/releases/tag/${version}";
    license = lib.licenses.mit;
    mainProgram = "ascendara";
    platforms = lib.platforms.linux;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };

  passthru.updateScript = nix-update-script { };
in
appimageTools.wrapAppImage {
  inherit
    pname
    version
    meta
    passthru
    ;

  src = appimageContents;

  extraInstallCommands = ''
    install -Dm644 ${appimageContents}/usr/share/icons/hicolor/512x512/apps/ascendara.png \
      $out/share/icons/hicolor/512x512/apps/ascendara.png

    install -Dm644 ${appimageContents}/ascendara.desktop \
      $out/share/applications/ascendara.desktop
    substituteInPlace $out/share/applications/ascendara.desktop \
      --replace-fail 'Exec=AppRun' 'Exec=${placeholder "out"}/bin/ascendara'
  '';
}
