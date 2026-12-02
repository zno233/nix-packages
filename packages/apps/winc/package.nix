# Winc — repackaged upstream prebuilt .deb release (native Rust editor with
# its own rendering engine; not rebuilt from source). Both amd64 and arm64
# debs are published on the official site and on GitHub releases (same
# files, same digests).
#
# The launcher links only libc/libgcc/libdl; every GUI backend library is
# dlopen'd by name at runtime (X11, XCB, XKB, Wayland, fontconfig), so
# runtimeDependencies puts them on the executable's RUNPATH. `winc-pty` is
# looked up next to the main executable, so both stay in $out/bin.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeBinaryWrapper,
  dbus, # `dbus-send` fallback used by winit
  nix-update-script,

  # dlopen'd at runtime (see runtimeDependencies below)
  fontconfig,
  libxkbcommon,
  libxcb,
  libx11,
  libxcursor,
  libxi,
  libxrandr,
  wayland,
}:

let
  # upstream deb asset naming
  debArch = {
    x86_64-linux = "x64";
    aarch64-linux = "arm64";
  };

  # refreshed by tools/update-pins — do not edit by hand!
  hashes = {
    x86_64-linux = "sha256-xR1S03MQA3i3MZigzBP4cu4N0d918RsC4UZ8cr7ITyI=";
    aarch64-linux = "sha256-JHPPA/wB5zYXUJOfD5KFAaA+eswAgrGUnDcMI0shOsQ=";
  };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "winc";
  version = "0.2.145";

  src = fetchurl {
    # GitHub release first; the official site carries the same files (and
    # digests) as a fallback when GitHub is unreachable.
    urls = [
      "https://github.com/DEEIX-AI/Winc/releases/download/v${finalAttrs.version}/Winc-${finalAttrs.version}-linux-${
        debArch.${stdenv.hostPlatform.system}
      }.deb"
      "https://winc.si/releases/Winc-${finalAttrs.version}-linux-${
        debArch.${stdenv.hostPlatform.system}
      }.deb"
    ];
    hash = hashes.${stdenv.hostPlatform.system};
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeBinaryWrapper
  ];

  # Satisfies DT_NEEDED during autoPatchelfHook
  buildInputs = [
    stdenv.cc.cc.lib
  ];

  # Prepended to the executable's RUNPATH for the dlopen'd GUI libraries.
  runtimeDependencies = [
    fontconfig.lib
    libxkbcommon
    libxcb
    libx11
    libxcursor
    libxi
    libxrandr
    wayland
  ];

  dontConfigure = true;
  dontBuild = true;

  unpackPhase = ''
    dpkg-deb -x "$src" .
  '';

  installPhase = ''
    runHook preInstall

    # winc-pty is resolved next to the main executable, not from PATH.
    install -Dm755 usr/bin/winc "$out/bin/winc"
    install -Dm755 usr/bin/winc-pty "$out/bin/winc-pty"

    # Remote (SSH) helper binaries for every supported host system; the app
    # looks for them in `<prefix>/lib/winc` next to `bin` and uploads the one
    # matching the remote host when a connection is opened.
    install -d "$out/lib/winc"
    cp -a usr/lib/winc/. "$out/lib/winc/"

    install -Dm644 usr/share/applications/winc.desktop \
      "$out/share/applications/winc.desktop"
    install -Dm644 usr/share/applications/winc-url-handler.desktop \
      "$out/share/applications/winc-url-handler.desktop"

    # absolute Exec paths in both entries
    substituteInPlace "$out/share/applications/winc.desktop" \
      --replace-fail 'Exec=winc' "Exec=$out/bin/winc"
    substituteInPlace "$out/share/applications/winc-url-handler.desktop" \
      --replace-fail 'Exec=winc' "Exec=$out/bin/winc"

    cp -r usr/share/icons "$out/share/icons"
    install -Dm644 usr/share/mime/packages/winc.xml \
      "$out/share/mime/packages/winc.xml"

    install -Dm644 usr/share/doc/winc/LICENSE "$out/share/doc/winc/LICENSE"
    install -Dm644 usr/share/doc/winc/NOTICE "$out/share/doc/winc/NOTICE"

    # The dlopen'd libraries are on the RUNPATH via runtimeDependencies;
    # wrapProgram is only needed to put `dbus-send` on PATH. The binary
    # wrapper avoids a shell startup cost.
    wrapProgram "$out/bin/winc" \
      --prefix PATH : "${lib.makeBinPath [ dbus ]}"

    runHook postInstall
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "A lighter, faster desktop code editor, built in Rust";
    longDescription = ''
      Winc is a code editor built in Rust on its own rendering engine. It
      provides multiple cursors, find and replace, side-by-side diffs, Git
      integration, an integrated terminal, Markdown/PDF/EPUB previews and
      SSH/WSL workspaces.

      File dialogs use the XDG desktop portal; a desktop environment
      providing xdg-desktop-portal is required to open files and folders
      through them.
    '';
    homepage = "https://winc.si/";
    changelog = "https://winc.si/downloads/#changelog";
    license = lib.licenses.gpl3Plus;
    mainProgram = "winc";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
