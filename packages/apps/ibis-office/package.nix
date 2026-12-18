# TODO: remove this package once the nixpkgs PR is merged; ibis-office is
# already submitted upstream.
#
# ibisOffice — repackaged upstream prebuilt Linux AppImage (native Rust/GPUI
# office suite; not rebuilt from source). Only an x86_64 AppImage is
# published on the release page; aarch64 is only available as a Flatpak.
#
# The AppImage embeds its own type-2 runtime, so appimageTools.extract pulls
# the SquashFS payload out at build time and the installed tree is the
# regular `usr/` layout. GUI backends (Vulkan/EGL/Wayland) are dlopen'd by
# GPUI and exposed through runtimeDependencies.
{
  lib,
  stdenv,
  fetchurl,
  appimageTools,
  autoPatchelfHook,

  # direct ELF dependencies
  libxcb,
  libxkbcommon,

  # dlopen'd at runtime, absent from NEEDED
  wayland,
  libglvnd,
  vulkan-loader,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "ibis-office";
  version = "0.8.12";

  appimage = fetchurl {
    url = "https://github.com/ibisjp/ibis-office/releases/download/v${finalAttrs.version}/ibisOffice-${finalAttrs.version}-Linux.AppImage";
    hash = "sha256-ApIA5/uikkib9WvzPFiwslRH/aPCZ54/nNQdRLqPbxw=";
  };

  src = appimageTools.extract {
    inherit (finalAttrs) pname version;
    src = finalAttrs.appimage;
  };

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

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    # The extracted AppImage is an FHS usr/ tree with the binary, desktop
    # entry, icons, MIME definitions, art borders and docs inside.
    install -d "$out"
    cp -a "$src/usr/." "$out/"

    substituteInPlace "$out/share/applications/ibisoffice.desktop" \
      --replace-fail 'Exec=ibisOffice' "Exec=$out/bin/ibisOffice"

    runHook postInstall
  '';

  meta = {
    description = "Open and edit Word, Excel and PowerPoint documents";
    longDescription = ''
      ibisOffice is a native desktop office suite for opening and editing
      DOCX, XLSX, PPTX and a range of other document formats, including
      ODF, Markdown, HWP, EPUB and PDF.
    '';
    homepage = "https://github.com/ibisjp/ibis-office";
    changelog = "https://github.com/ibisjp/ibis-office/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    mainProgram = "ibisOffice";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    # only an x86_64 Linux AppImage is published as a direct download
    platforms = [ "x86_64-linux" ];
  };
})
