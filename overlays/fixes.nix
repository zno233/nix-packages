# Backports for nixpkgs issues that break packages in this flake. Each entry
# should be removed once the nixos-unstable revision in flake.lock carries the
# upstream fix.
_final: prev: {
  # Clang 23 breaks gnustep-base 1.29.0 configure ("Your compiler does not
  # appear to implement the -fconstant-string-class option"), which reaches us
  # through heronite -> innoextract -> unar. Backport the patches from nixpkgs
  # master (4b62218817f765e2df429936bfb870c226d7184d, gnustep/libs-base
  # #589 and #809).
  # TODO: remove once nixos-unstable contains that nixpkgs commit.
  gnustep-base = prev.gnustep-base.overrideAttrs (old: {
    patches = old.patches ++ [
      # https://github.com/gnustep/libs-base/issues/589
      (prev.fetchpatch {
        url = "https://github.com/gnustep/libs-base/commit/bace6f54fd5fb882cb3adc79c87cc82d5c6d9c70.patch";
        hash = "sha256-+dYOpMulyB2A4O2yILrE0EhrerEmhmN1jY4xwgdxcYo=";
      })
      # https://github.com/gnustep/libs-base/issues/809
      (prev.fetchpatch {
        url = "https://github.com/gnustep/libs-base/commit/4a61eee44f537e5f83f68d447c29a6e5b6e40fdc.patch";
        hash = "sha256-f3v4JxHnUnIoyfecXx4B051OKyWXLLpHrUZbP9N4WYI=";
      })
    ];
  });
}
