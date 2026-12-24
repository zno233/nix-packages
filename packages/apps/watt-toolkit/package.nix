# Watt Toolkit (formerly Steam++) — repackaged official NativeAOT release.
# Native libraries are handled by autoPatchelfHook or the wrapper's LD_LIBRARY_PATH.
{
  lib,
  stdenv,
  bash,
  coreutils,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  libredirect,
  nix-update-script,
  # Network accelerator environment checks and runtime helpers.
  nssTools, # certutil
  jq,
  zenity,
  glib, # gsettings
  gsettings-desktop-schemas, # proxy schema
  # ELF NEEDED or dlopen'd at runtime.
  icu,
  openssl,
  fontconfig,
  gtk3,
  dbus,
  libglvnd,
  libice,
  libsm,
  vulkan-loader,
  libx11,
  libxcursor,
  libxfixes,
  libxrandr,
  libxi,
  libxext,
}:

stdenv.mkDerivation (
  finalAttrs:
  let
    # dlopen'd by name at runtime; also in buildInputs for autoPatchelf.
    dlopenLibs = [
      icu
      openssl
      gtk3
      dbus
      libglvnd
      libice
      libsm
      vulkan-loader
      libx11
      libxcursor
      libxfixes
      libxrandr
      libxi
      libxext
    ];

    runtimeTools = [
      nssTools
      jq
      zenity
      glib
    ];
  in
  {
    pname = "watt-toolkit-bin";
    version = "3.4.0";

    src = fetchurl {
      # "++" is URL-encoded as %2B%2B; 3.3.0+ uses the _aot asset.
      url = "https://github.com/BeyondDimension/SteamTools/releases/download/${finalAttrs.version}/Steam%2B%2B_v${finalAttrs.version}_linux_x64_aot.tgz";
      hash = "sha256-YdsSKbmTuH42J/zubGiL5LSSJ6jKq58oB/QHIQ3sN7U=";
    };

    strictDeps = true;
    # Flat archive with no top-level directory.
    sourceRoot = ".";
    dontBuild = true;
    dontConfigure = true;

    nativeBuildInputs = [
      autoPatchelfHook
      makeWrapper
      copyDesktopItems
      bash
    ];

    buildInputs = [
      (lib.getLib stdenv.cc.cc) # libstdc++ / libgcc_s
      fontconfig
    ]
    ++ dlopenLibs;

    desktopItems = [
      (makeDesktopItem {
        # Packaged desktop ID expected by upstream; Exec is rewritten in preFixup.
        name = "Steam++";
        desktopName = "Watt Toolkit";
        exec = "watt-toolkit";
        icon = "watt-toolkit";
        startupWMClass = "Steam++"; # actual Avalonia window WM_CLASS
        comment = "Cross-platform toolbox for Steam (formerly Steam++)";
        categories = [
          "Utility"
          "Game"
        ];
      })
    ];

    installPhase = ''
      runHook preInstall

      install -dm755 $out/opt/watt-toolkit
      # Keep archive files together; environment_check.sh is invoked from here.
      cp -r Icons modules script \
        Steam++ libSkiaSharp.so libHarfBuzzSharp.so libe_sqlite3.so \
        $out/opt/watt-toolkit/

      # Archive files are mode 0700.
      chmod -R u+rwX,go+rX $out/opt/watt-toolkit

      # Point scripts at the packaged bash.
      patchShebangs --build $out/opt/watt-toolkit/script

      install -Dm644 Icons/Watt-Toolkit.png \
        $out/share/icons/hicolor/512x512/apps/watt-toolkit.png

      runHook postInstall
    '';

    passthru.updateScript = nix-update-script { };

    preFixup = ''
      # Upstream execs hardcoded /bin/bash; redirect to packaged bash
      # (an FHS wrapper would break pkexec's setcap fallback).
      #
      # Upstream launcher path for desktop Actions and self-restart.
      makeWrapper $out/opt/watt-toolkit/Steam++ $out/opt/watt-toolkit/Steam++.sh \
        --prefix PATH : ${lib.makeBinPath runtimeTools} \
        --prefix LD_PRELOAD : ${libredirect}/lib/libredirect.so \
        --prefix XDG_DATA_DIRS : $out/share \
        --set NIX_REDIRECTS "/bin/bash=${bash}/bin/bash" \
        --set GSETTINGS_SCHEMA_DIR ${gsettings-desktop-schemas}/share/gsettings-schemas/${gsettings-desktop-schemas.name}/glib-2.0/schemas \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath dlopenLibs}:$out/opt/watt-toolkit \
        --run '${nssTools}/bin/certutil -d $HOME/.pki/nssdb -L >/dev/null 2>&1 || { mkdir -p -m 700 $HOME/.pki/nssdb; ${nssTools}/bin/certutil -d $HOME/.pki/nssdb -N --empty-password; }' \
        --run '
          # Upstream writes account-switch desktop entries into
          # $XDG_DATA_HOME/applications with the current store path embedded.
          # Give it a shadow data home whose Steam++ entry links to the real
          # application data, so those generated entries never reach the
          # launcher or become stale across store path changes.
          real_data_home="''${XDG_DATA_HOME:-$HOME/.local/share}"
          shadow_data_home="''${XDG_RUNTIME_DIR:-$HOME/.cache}/watt-toolkit-data"
          ${coreutils}/bin/mkdir -p "$real_data_home/Steam++" "$shadow_data_home"
          ${coreutils}/bin/ln -sfn "$real_data_home/Steam++" "$shadow_data_home/Steam++"
          export XDG_DATA_HOME="$shadow_data_home"
        '

      mkdir -p $out/bin
      ln -s ../opt/watt-toolkit/Steam++.sh $out/bin/watt-toolkit

      # Upstream requires Exec to match the launcher path.
      substituteInPlace "$out/share/applications/Steam++.desktop" \
        --replace-fail "Exec=watt-toolkit" "Exec=$out/opt/watt-toolkit/Steam++.sh"
    '';

    meta = {
      description = "Cross-platform toolbox for Steam (formerly Steam++)";
      longDescription = ''
        Watt Toolkit is a cross-platform Steam toolbox supporting account
        switching, authenticator, network acceleration and more. This package
        repackages the official prebuilt release.
      '';
      homepage = "https://steampp.net";
      changelog = "https://github.com/BeyondDimension/SteamTools/releases/tag/${finalAttrs.version}";
      license = lib.licenses.gpl3Only;
      mainProgram = "watt-toolkit";
      sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
      # Stable releases are x64 only.
      platforms = [ "x86_64-linux" ];
    };
  }
)
