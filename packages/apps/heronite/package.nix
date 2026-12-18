# TODO: remove this package once the nixpkgs PR is merged; heronite is
# already submitted upstream.
#
# Heronite — repackaged upstream prebuilt .deb (native Rust/GPUI game
# launcher; not rebuilt from source). Only an amd64 deb is published.
#
# The deb ships heronite-rs, heronite-ext-host and the WebKitGTK
# heronite-epic-login helper. The binary wrappers and runtime tool set mirror
# upstream's own Nix recipe (packaging/nix/package.nix): game tools are put
# on PATH, and the two store CLIs are exposed through Heronite's env vars.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeBinaryWrapper,
  wrapGAppsHook3,

  # direct ELF dependencies of heronite-rs
  udev,
  libxcb,
  libxkbcommon,

  # dlopen'd at runtime, absent from NEEDED
  wayland,
  fontconfig,
  vulkan-loader,
  libglvnd,

  # heronite-epic-login (WebKitGTK)
  gtk3,
  webkitgtk_4_1,
  libsoup_3,
  glib-networking,

  # Run by the app (found on PATH).
  bubblewrap,
  xdg-utils,
  vulkan-tools,
  p7zip,
  cabextract,
  unzip,
  gnutar,
  curl,

  # Store tools; without them the app would try to download its own copies,
  # which do not run on NixOS.
  umu-launcher,
  legendary-gl,
  gogdl,
  nile,
  fuse-overlayfs,
  rclone,
  innoextract,
  winetricks,
  ludusavi,
  comet-gog,
  butler,
}:

let
  # Loaded with dlopen at runtime, so the linker cannot see them. They go on
  # heronite-rs's RUNPATH (not LD_LIBRARY_PATH, which games would inherit).
  runtimeLibs = [
    vulkan-loader
    wayland
    fontconfig.lib
    libglvnd
  ];

  runtimeTools = [
    bubblewrap
    xdg-utils
    vulkan-tools
    p7zip
    cabextract
    unzip
    gnutar
    curl
    umu-launcher
    legendary-gl
    gogdl
    nile
    fuse-overlayfs
    rclone
    innoextract
    winetricks
    ludusavi
  ];

  wrapperArgs = [
    "--suffix"
    "PATH"
    ":"
    (lib.makeBinPath runtimeTools)
    "--set-default"
    "HERONITE_COMET_BIN"
    (lib.getExe comet-gog)
    "--set-default"
    "HERONITE_BUTLER"
    (lib.getExe butler)
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "heronite";
  version = "2.2.0";

  src = fetchurl {
    url = "https://github.com/RafaelGoulartB/Heronite/releases/download/v${finalAttrs.version}/heronite_${finalAttrs.version}-1_amd64.deb";
    hash = "sha256-D8Ml8jF6JHIjx/SA2Pfpwm0KL/Qu/GD9oFaqv8tN75U=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeBinaryWrapper
    wrapGAppsHook3
  ];

  buildInputs = [
    stdenv.cc.cc.lib
    udev
    libxcb
    libxkbcommon
    gtk3
    webkitgtk_4_1
    libsoup_3
    glib-networking
  ];

  # autoPatchelfHook prepends these to the RUNPATH of the installed binaries.
  runtimeDependencies = runtimeLibs;

  dontConfigure = true;
  dontBuild = true;
  # The GTK environment is for the login helper only: heronite-rs passes its
  # environment to every game, and heronite-ext-host runs with an empty one.
  dontWrapGApps = true;

  unpackPhase = ''
    dpkg-deb -x "$src" .
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 usr/bin/heronite-rs "$out/bin/heronite-rs"
    install -Dm755 usr/bin/heronite-ext-host "$out/bin/heronite-ext-host"
    install -Dm755 usr/bin/heronite-epic-login "$out/bin/heronite-epic-login"

    install -Dm644 usr/share/applications/app.heronite.Heronite.desktop \
      "$out/share/applications/app.heronite.Heronite.desktop"
    substituteInPlace "$out/share/applications/app.heronite.Heronite.desktop" \
      --replace-fail 'Exec=heronite-rs' "Exec=$out/bin/heronite-rs"

    install -Dm644 usr/share/icons/hicolor/256x256/apps/app.heronite.Heronite.png \
      "$out/share/icons/hicolor/256x256/apps/app.heronite.Heronite.png"
    install -Dm644 usr/share/metainfo/app.heronite.Heronite.metainfo.xml \
      "$out/share/metainfo/app.heronite.Heronite.metainfo.xml"

    install -Dm644 usr/share/doc/heronite/LICENSE \
      "$out/share/doc/heronite/LICENSE"
    install -Dm644 usr/share/doc/heronite/THIRD-PARTY-NOTICES.md \
      "$out/share/doc/heronite/THIRD-PARTY-NOTICES.md"
    cp -a usr/share/doc/heronite/licenses "$out/share/doc/heronite/licenses"

    # Tells the app that Nix manages it (Package::MARKER in crates/update):
    # it may announce a new version but never replaces its own files.
    install -dm0755 "$out/share/heronite"
    echo nix > "$out/share/heronite/package-format"

    runHook postInstall
  '';

  postFixup = ''
    wrapProgram "$out/bin/heronite-rs" ${lib.escapeShellArgs wrapperArgs}
    wrapProgram "$out/bin/heronite-epic-login" "''${gappsWrapperArgs[@]}"
  '';
  # heronite-ext-host is not wrapped: the app starts it with an empty
  # environment, in the sandbox.

  meta = {
    description = "Fast native game launcher for Steam, Epic, GOG, emulators and more";
    longDescription = ''
      Every game you own in one Collection: Steam, Epic Games, GOG, Amazon
      Games, Battle.net, EA app, Ubisoft Connect, Rockstar Games, emulated
      ROMs, and native Linux and Windows games, launched natively, with Wine
      or Proton, or through an emulator. Records every session, with play
      time statistics and a controller-first console mode.
    '';
    homepage = "https://heronite.app";
    changelog = "https://github.com/RafaelGoulartB/Heronite/releases";
    license = lib.licenses.gpl3Only;
    mainProgram = "heronite-rs";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
})
