{ inputs, config, pkgs, ... }:
let
  gameDir = "/home/gatinho/GOG Games/Stardew Valley";

  stardew-valley = pkgs.writeShellScriptBin "stardew-valley" ''
    export TMPDIR=/tmp
    # .NET self-contained apps are happiest with a writable, known extract dir
    export "''${XDG_CACHE_HOME:-$HOME/.cache}/dotnet-bundle"

    # Desktop launchers have no terminal, so keep a log
    logdir="''${XDG_STATE_HOME:-$HOME/.local/state}/stardew-valley"
    mkdir -p "$logdir" "$DOTNET_BUNDLE_EXTRACT_BASE_DIR"
    exec >"$logdir/launch.log" 2>&1

    cd "${gameDir}"
    exec ${pkgs.steam-run}/bin/steam-run ./start.sh "$@"
  '';
in

{
  home.username = "gatinho";
  home.homeDirectory = "/home/gatinho";
  nixpkgs.config.allowUnfree = true;

  home.stateVersion = "26.05"; 
   
  home.pointerCursor = {
  package = pkgs.capitaine-cursors;
  name = "capitaine-cursors";
  size = 25;
  gtk.enable = true;
  x11.enable = true;
};

gtk.gtk3.extraConfig.gtk-im-module = "fcitx";
gtk.gtk4.extraConfig.gtk-im-module = "fcitx";

  home.packages = with pkgs; [
  pkgs.fzf
  (pkgs.callPackage ./pkgs/tango/package.nix { })
  stardew-valley
  jq
  whitesur-gtk-theme

  (import ./ocr-scan.nix { inherit pkgs; })
  ];
  
gtk.enable = true;


xdg.configFile."mpv/scripts/skip.lua".source =
  "${pkgs.ani-skip}/share/mpv/scripts/skip.lua";

  i18n.inputMethod = {
  enable = true;
  type = "fcitx5";
  fcitx5 = {
    waylandFrontend = true;
    addons = with pkgs; [
      fcitx5-mozc
      fcitx5-hangul
      fcitx5-gtk
    ];
  };
}; 


  programs.home-manager.enable = true;programs.fish = {
  enable = true;
  interactiveShellInit = ''
    set -g fish_greeting ""
  '';
  shellAliases = {
    ls = "lsd";
    t = "tango";
    l = "ls -l";
    ac = "ani-cli";
    la = "ls -a";
    lt = "ls --tree";
    cat = "bat";
    ff = "fastfetch";
    krz = "sudo nixos-rebuild switch";
    vld = "home-manager switch --flake /etc/nixos#gatinho -b backup";
  };
};
xdg.configFile."fontconfig/fonts.conf".text = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <!-- Anti-aliasing, Hinting, Subpixel RGB, LCD Filter -->
      <match target="font">
        <edit name="antialias" mode="assign"><bool>true</bool></edit>
        <edit name="hinting" mode="assign"><bool>true</bool></edit>
        <edit name="hintstyle" mode="assign"><const>hintslight</const></edit>
        <edit name="rgba" mode="assign"><const>rgb</const></edit>
        <edit name="lcdfilter" mode="assign"><const>lcddefault</const></edit>
      </match>

      <!-- Default font preferences & Emoji fallback -->
      <alias>
        <family>serif</family>
        <prefer>
          <family>Noto Serif</family>
          <family>Noto Color Emoji</family>
        </prefer>
      </alias>
      <alias>
        <family>sans-serif</family>
        <prefer>
          <family>Noto Sans</family>
          <family>Noto Color Emoji</family>
        </prefer>
      </alias>
      <alias>
        <family>monospace</family>
        <prefer>
          <family>Noto Sans Mono</family>
          <family>Noto Color Emoji</family>
        </prefer>
      </alias>

      <!-- Disable embedded bitmaps for crisp fonts, EXCEPT Noto Color Emoji -->
      <match target="font">
        <edit name="embeddedbitmap" mode="assign"><bool>false</bool></edit>
      </match>
      <match target="font">
        <test name="family" qual="any"><string>Noto Color Emoji</string></test>
        <edit name="embeddedbitmap" mode="assign"><bool>true</bool></edit>
      </match>
    </fontconfig>
  '';
  home.sessionVariables = {
    FREETYPE_PROPERTIES = "truetype:interpreter-version=40 cff:no-stem-darkening=0 autofitter:no-stem-darkening=0";
  };
  xresources.properties = {
    "Xft.lcdfilter" = "lcddefault";
    "Xft.hintstyle" = "hintslight";
    "Xft.hinting" = 1;
    "Xft.antialias" = 1;
    "Xft.rgba" = "rgb";
};
  xdg.desktopEntries.stardew-valley-nix = {
    name = "Stardew Valley";
    exec = "${stardew-valley}/bin/stardew-valley";
    icon = "/home/gatinho/.local/share/macos-like/prebuilt/Light/apps/scalable/stardew-valley.svg";
    categories = [ "Game" ];
    terminal = false;
  };

   programs.bat = {
   enable = true;
   config = {
     theme = "Nord"; 
     };
   };
   xdg.configFile."mpv/scripts/mpvacious".source =
   config.lib.file.mkOutOfStoreSymlink "/home/gatinho/mpvacious";
}

