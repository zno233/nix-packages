{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  nix-update-script,

  # direct ldd dependencies
  alsa-lib,
  libxcb,
  libxkbcommon,
  libgcc,

  # dlopen'd at runtime by gpui/glutin/blade; absent from NEEDED (see
  # runtimeDependencies below)
  vulkan-loader,
  wayland,
  libglvnd,
  libx11,
  libxrender,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "rox";
  version = "1.36.5";

  src = fetchurl {
    url = "https://github.com/zealsprince/rox/releases/download/v${finalAttrs.version}/rox_${finalAttrs.version}_amd64.deb";
    hash = "sha256-Vi/vZ/k0WJtuepHkpcGG52QaLd8T1zlfJq+kTdhvcYk=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
  ];

  # autoPatchelfHook patches linked libraries
  buildInputs = [
    stdenv.cc.cc.lib
    libgcc
    alsa-lib
    libxcb
    libxkbcommon
  ];

  # Prepended to the executable's RUNPATH for the dlopen'd GUI libraries.
  runtimeDependencies = [
    vulkan-loader
    wayland
    libglvnd
    libxkbcommon
    libx11
    libxrender
  ];

  dontConfigure = true;
  dontBuild = true;

  unpackPhase = ''
    dpkg-deb -x "$src" .
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 usr/bin/rox "$out/bin/rox"
    install -Dm755 usr/bin/rox-mcp "$out/bin/rox-mcp"

    install -Dm644 usr/share/applications/rox.desktop "$out/share/applications/rox.desktop"
    install -Dm644 usr/share/icons/hicolor/scalable/apps/rox.svg \
      "$out/share/icons/hicolor/scalable/apps/rox.svg"
    install -Dm644 usr/share/pixmaps/rox.png "$out/share/pixmaps/rox.png"
    install -Dm644 usr/share/metainfo/rox.metainfo.xml "$out/share/metainfo/rox.metainfo.xml"
    install -Dm644 usr/share/doc/rox/copyright "$out/share/doc/rox/copyright"

    # both `Exec=rox %F` and the Enqueue action's `Exec=rox --enqueue %F`
    substituteInPlace "$out/share/applications/rox.desktop" \
      --replace-fail 'Exec=rox' "Exec=$out/bin/rox"

    runHook postInstall
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "A desktop music player for large, carefully tagged local libraries";
    homepage = "https://github.com/zealsprince/rox";
    changelog = "https://github.com/zealsprince/rox/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    mainProgram = "rox";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    # only amd64 is published as a deb
    platforms = [ "x86_64-linux" ];
  };
})
