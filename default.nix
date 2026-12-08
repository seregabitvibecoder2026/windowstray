# nix-env -if default.nix      (or: nix profile install --impure --expr 'import ./default.nix {}')
# Builds against <nixpkgs> on purpose: the plugin must use the same Qt as your plasmashell.
{ pkgs ? import <nixpkgs> { } }:

pkgs.stdenv.mkDerivation {
  pname = "windowstray";
  version = "1.0.0";

  src = pkgs.lib.cleanSourceWith {
    src = ./.;
    filter = path: type: !(pkgs.lib.hasPrefix "result" (baseNameOf path)) && baseNameOf path != "build";
  };

  nativeBuildInputs = [ pkgs.cmake ];
  buildInputs = with pkgs.kdePackages; [ qtbase qtdeclarative kwindowsystem ];
  dontWrapQtApps = true;

  cmakeFlags = [ "-DQML_INSTALL_DIR=lib/qt-6/qml" ];

  meta = {
    description = "Windows-style overflow tray plasmoid for KDE Plasma 6";
    license = pkgs.lib.licenses.mit;
    platforms = pkgs.lib.platforms.linux;
  };
}
