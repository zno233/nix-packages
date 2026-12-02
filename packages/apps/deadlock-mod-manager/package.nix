# Deadlock Mod Manager — repackaged official prebuilt .deb release (Tauri
# binary; not rebuilt: webkitgtk/gtk3 stacks are distro-shared upstream).
# autoPatchelfHook handles ELF NEEDED entries; libs that the WebView dlopens
# at runtime (no NEEDED entries, invisible to autoPatchelf) go through
# runtimeDependencies. The wrapper only adds the GIO module path.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeBinaryWrapper,
  nix-update-script,

  # direct ldd dependencies
  gtk3,
  webkitgtk_4_1,
  dbus,
  openssl,

  # libayatana is dlopen'd at runtime; glib-networking is a GIO module
  # exposed through GIO_EXTRA_MODULES by the wrapper below.
  libayatana-appindicator, # tray icon
  glib-networking, # libsoup TLS backend of the WebView (GIO module)
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "deadlock-mod-manager";
  version = "2.3.0";

  src = fetchurl {
    url = "https://github.com/deadlock-mod-manager/deadlock-mod-manager/releases/download/v${finalAttrs.version}/Deadlock.Mod.Manager_${finalAttrs.version}_amd64.deb";
    hash = "sha256-LP5Apu9X67MGp450WNrWx9ICHOd1NjH42JhehpFZH5Q=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeBinaryWrapper
  ];

  # autoPatchelfHook patches linked libraries
  buildInputs = [
    stdenv.cc.cc.lib
    gtk3
    webkitgtk_4_1
    dbus
    openssl
  ];

  # Prepended to the executable's RUNPATH for the dlopen'd tray library.
  runtimeDependencies = [ libayatana-appindicator ];

  dontConfigure = true;
  dontBuild = true;

  unpackPhase = ''
    dpkg-deb -x "$src" .
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 usr/bin/deadlock-mod-manager "$out/bin/deadlock-mod-manager"

    install -Dm644 usr/share/applications/"Deadlock Mod Manager.desktop" \
      "$out/share/applications/deadlock-mod-manager.desktop"
    # plain `Exec=deadlock-mod-manager` (no action variants)
    substituteInPlace "$out/share/applications/deadlock-mod-manager.desktop" \
      --replace-fail 'Exec=deadlock-mod-manager' "Exec=$out/bin/deadlock-mod-manager"

    cp -r usr/share/icons $out/share/icons

    # glib-networking is not a shared lib but a GIO module (dlopened by
    # libglib's TLS extension point), exposed through GIO_EXTRA_MODULES.
    wrapProgram "$out/bin/deadlock-mod-manager" \
      --prefix GIO_EXTRA_MODULES : "${glib-networking}/lib/gio/modules"

    runHook postInstall
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Mod manager for the Valve game Deadlock, built with Tauri";
    homepage = "https://github.com/deadlock-mod-manager/deadlock-mod-manager";
    changelog = "https://github.com/deadlock-mod-manager/deadlock-mod-manager/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    mainProgram = "deadlock-mod-manager";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    # only amd64 is published as a deb
    platforms = [ "x86_64-linux" ];
  };
})
