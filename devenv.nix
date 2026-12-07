{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:

{
  packages = with pkgs; [
    git
    flatpak-builder
    appstream
    desktop-file-utils
    libarchive
    curl
    jq
    ostree
    python3
  ];

  scripts = {
    validate-flatpak.exec = ''
      set -euo pipefail
      desktop-file-validate com.larksuite.suite.desktop
      appstreamcli validate --no-net com.larksuite.suite.metainfo.xml
      echo "Validation passed."
    '';

    build-flatpak.exec = ''
      set -euo pipefail
      flatpak-builder --force-clean --repo=repo build-dir com.larksuite.suite.yaml "$@"
    '';

    install-flatpak.exec = ''
      set -euo pipefail
      flatpak-builder --force-clean --user --install --repo=repo build-dir com.larksuite.suite.yaml "$@"
    '';

    check-lark-update.exec = ''
      set -euo pipefail
      curl -fsSL https://www.larksuite.com/api/downloads | jq '{
        x86_64: .versions.Linux_deb_x64,
        aarch64: .versions.Linux_deb_arm
      }'
    '';

    update-lark.exec = ''
      set -euo pipefail
      python3 scripts/update-lark.py "$@"
    '';
  };

  enterShell = ''
    echo "Lark Flatpak packaging environment ready."
    echo "Commands: validate-flatpak | build-flatpak | install-flatpak | check-lark-update | update-lark"
  '';

  enterTest = ''
    validate-flatpak
  '';
}
