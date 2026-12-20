# shell-rs — repackaged upstream prebuilt portable tarball (native Rust/GPUI
# SSH client; not rebuilt from source). Both x86_64 and aarch64 tarballs are
# published, containing only the `shellrs` binary and its `data/` folder.
#
# Upstream's portable layout uses a `data/` directory next to the binary when
# present; installing the binary without that sibling keeps normal installed
# mode (XDG data directory) instead of trying to write into the store. Since
# `$out/bin` has no `data/` sibling, the binary can be installed there
# directly and needs no wrapper.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  writeText,

  # direct ELF dependencies
  libxcb,
  libxkbcommon,

  # dlopen'd at runtime, absent from NEEDED
  wayland,
  libglvnd,
  vulkan-loader,
}:

let
  version = "0.1.25";

  tarArch = {
    x86_64-linux = "x86_64";
    aarch64-linux = "aarch64";
  };

  # refreshed by tools/update — do not edit by hand!
  hashes = {
    x86_64-linux = "sha256-XDNBFc5213iUYIOt2NEQHsT1Xfxx9Ig0MTD6lOGsBnU=";
    aarch64-linux = "sha256-RddeGIrXNH2pQ6/08ZQtdQpoVt3XK19TcD8dlu90O+w=";
  };

  # Upstream does not ship a desktop entry or icon in the portable tarball;
  # these are taken from the tagged source tree. The icon URL follows the
  # package version; if upstream changes the icon, refresh its hash below.
  icon = fetchurl {
    url = "https://raw.githubusercontent.com/since2006/shell-rs/v${version}/assets/logo/shellrs.png";
    hash = "sha256-g9cSu9AnfZE5pk5OCv4ECbCMeiRVTH3RSmzlPT9pHYQ=";
  };

  desktop = writeText "shellrs.desktop" ''
    [Desktop Entry]
    Type=Application
    Name=ShellRS
    Comment=SSH host manager: terminal, SFTP and port forwarding
    Comment[zh_CN]=SSH 主机管理：终端、SFTP 与端口转发
    Comment[ja]=SSH ホスト管理：ターミナル、SFTP、ポートフォワーディング
    Exec=shellrs
    Icon=shellrs
    Terminal=false
    Categories=Network;RemoteAccess;Development;
    StartupWMClass=shellrs
  '';
in
stdenv.mkDerivation (finalAttrs: {
  pname = "shell-rs";
  inherit version;

  src = fetchurl {
    url = "https://github.com/since2006/shell-rs/releases/download/v${finalAttrs.version}/ShellRS-${finalAttrs.version}-linux-${
      tarArch.${stdenv.hostPlatform.system}
    }-portable.tar.gz";
    hash = hashes.${stdenv.hostPlatform.system};
  };

  sourceRoot = "ShellRS";

  nativeBuildInputs = [
    autoPatchelfHook
  ];

  buildInputs = [
    stdenv.cc.cc.lib
    libxcb
    libxkbcommon
  ];

  runtimeDependencies = [
    wayland
    libglvnd
    vulkan-loader
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    # Deliberately do not install the tarball's data/ directory: its presence
    # next to the binary switches the app into portable mode under $out.
    install -Dm755 shellrs "$out/bin/shellrs"

    install -Dm644 ${desktop} "$out/share/applications/shellrs.desktop"
    substituteInPlace "$out/share/applications/shellrs.desktop" \
      --replace-fail 'Exec=shellrs' "Exec=$out/bin/shellrs"

    install -Dm644 ${icon} \
      "$out/share/icons/hicolor/256x256/apps/shellrs.png"

    runHook postInstall
  '';

  meta = {
    description = "SSH host manager with terminal, SFTP and port forwarding";
    longDescription = ''
      ShellRS is a native desktop SSH client for managing hosts, terminals,
      SFTP transfers, port forwards and remote system status.
    '';
    homepage = "https://github.com/since2006/shell-rs";
    changelog = "https://github.com/since2006/shell-rs/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    mainProgram = "shellrs";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
