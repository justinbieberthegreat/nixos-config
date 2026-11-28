{ stdenvNoCC, src }:

stdenvNoCC.mkDerivation {
  pname = "echo-sddm";
  version = "git";
  inherit src;
  dontBuild = true;
postPatch = ''
  substituteInPlace Main.qml \
    --replace-fail 'property string realDistro: "Arch Linux"' 'property string realDistro: "NixOS"' \
    --replace-fail "◀" "" \
    --replace-fail "▶" "" \
    --replace-fail 'font.family: cfgFont' 'font.features: ({ "liga": 0, "calt": 0 }); font.family: cfgFont'
'';


  installPhase = ''
    runHook preInstall
    dir=$out/share/sddm/themes/echo
    mkdir -p $dir
    cp -r --no-preserve=mode Main.qml metadata.desktop LICENSE assets $dir/
    mkdir -p $dir/assets/backgrounds
    cp ${./echo/theme.conf} $dir/theme.conf
    cp ${./echo/wallpapers}/* $dir/assets/backgrounds/
    runHook postInstall
  '';
}
