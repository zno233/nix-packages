# Lyren — repackaged upstream prebuilt Arch Linux package (.pkg.tar.zst).
# Only x86_64 is published in the release; the package carries the `lyren`
# executable, desktop entry, SVG icon and MIT license.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  zstd,

  # direct ELF dependencies
  curl,
  flac,
  fontconfig,
  freetype,
  giflib,
  harfbuzz,
  fdk_aac,
  libjpeg8,
  libogg,
  libpng,
  libvorbis,
  libwebp,
  libxkbcommon,
  mpg123,
  openssl_4_1,
  libopus,
  pipewire,
  qrencode,
  sqlite,
  systemdMinimal,
  taglib,
  vulkan-loader,
  wayland,
  zlib,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "lyren";
  version = "0.1.12";

  src = fetchurl {
    url = "https://github.com/huxint/lyren/releases/download/v${finalAttrs.version}/lyren-${finalAttrs.version}-1-x86_64.pkg.tar.zst";
    hash = "sha256-Ezbg9hJewQEcG4lD/3DzeT6uW9IxgQ6NQzyefbL+Bv4=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    zstd
  ];

  # Matches the DT_NEEDED entries of the prebuilt executable.
  buildInputs = [
    stdenv.cc.cc.lib
    curl
    flac
    fontconfig
    freetype
    giflib
    harfbuzz
    fdk_aac
    # The binary expects the libjpeg 8 ABI (libjpeg.so.8).
    libjpeg8
    libogg
    libpng
    libvorbis
    libwebp
    libxkbcommon
    mpg123
    # The release binary is linked against libcrypto.so.4 (OpenSSL 4);
    # nixpkgs' default openssl is still 3.x.
    openssl_4_1
    libopus
    pipewire
    qrencode
    sqlite
    systemdMinimal
    taglib
    vulkan-loader
    wayland
    zlib
  ];

  dontConfigure = true;
  dontBuild = true;

  unpackPhase = ''
    runHook preUnpack
    tar --zstd -xf "$src"
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 usr/bin/lyren "$out/bin/lyren"
    install -Dm644 usr/share/applications/lyren.desktop \
      "$out/share/applications/lyren.desktop"
    install -Dm644 usr/share/icons/hicolor/scalable/apps/lyren.svg \
      "$out/share/icons/hicolor/scalable/apps/lyren.svg"
    install -Dm644 usr/share/licenses/lyren/LICENSE \
      "$out/share/licenses/lyren/LICENSE"

    substituteInPlace "$out/share/applications/lyren.desktop" \
      --replace-fail 'Exec=lyren' "Exec=$out/bin/lyren" \
      --replace-fail 'Icon=/usr/share/icons/hicolor/scalable/apps/lyren.svg' \
        "Icon=lyren"

    runHook postInstall
  '';

  meta = {
    description = "Lightweight Wayland music player built with C++26, Vulkan and PipeWire";
    homepage = "https://github.com/huxint/lyren";
    changelog = "https://github.com/huxint/lyren/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "lyren";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
})
