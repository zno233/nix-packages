# Pin data for the honk packages, refreshed by tools/update — do not
# edit by hand!
#
# Both glibc variants are built from the same release tag: version is the
# SemVer tag and every hash is the sha256 of
# honk-core-<tag>-<arch>-unknown-linux-gnu-<asset>.tar.gz, taken from the
# digest GitHub records for that release asset (flavor "full" = the -full
# asset, "stock" = the -stock-full asset). Flat one-line entries keep each
# hash matched by exactly one recipe (update.toml).
{
  version = "0.1.0-beta.8";
  hashes.x86_64-linux.full = "sha256-QJ8vmkpfaCO8a8EeDwhPAVklbqDDrQ4y4jPKt08w0fo=";
  hashes.x86_64-linux.stock = "sha256-NmafzQMnMPHpeUaTBtLhEv8gev7MBkwGMnVs2fircNQ=";
  hashes.aarch64-linux.full = "sha256-RG96Ch3hC3in7BJDyX1g+3cvUuDUVIqVahNKX6So6d0=";
  hashes.aarch64-linux.stock = "sha256-w5oDtPQF24YhDNA4snFu/ZDQuCzdov5K28mDlh4PtXA=";
}
