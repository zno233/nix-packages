# nix-packages

A repo to store personal nix packages.

## Usage

```nix
{
  inputs.nix-packages.url = "github:zno233/nix-packages";

  outputs = { nixpkgs, nix-packages, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        nix-packages.nixosModules.default
        { nixpkgs.overlays = [ nix-packages.overlays.default ]; }
      ];
    };
  };
}
```

- The overlay adds all packages as plain attributes to the host's `pkgs`.
  Without applying it, reference `packages.<system>.<name>` directly;
  `legacyPackages` exposes the whole prepared `pkgs` set.
- Applications are auto-discovered from `packages/apps/<name>/package.nix` —
  adding one is just a new directory (exported under the directory name plus
  any re-export variants declared in `overlays/apps.nix`, e.g. `honk` /
  `honk-stock`). Packages published for a subset of systems only appear on
  those (`packages`/`checks` are filtered per platform); unsupported
  building platforms are not exposed at all (x86_64-darwin was dropped
  along with upstream nixpkgs support for it).
- Fonts live in `packages/fonts/<vendor>/<font>/package.nix` under a
  per-vendor `<vendor>Packages` scope, with one `<vendor>-fonts` aggregate
  bundle per vendor on top; scopes where a single font carries the vendor
  are promoted as plain `pkgs.<font>` attributes. Windows editions are
  additionally curated as `windows-fonts-zh-cn` (complete set, as shipped by
  a zh-CN install) and `windows-fonts-en-us` (everything but the zh-CN-only
  SimHei/KaiTi/FangSong trio and DengXian an en-US image does not bundle).
  Both have `-slim` variants carrying the Office core/theme and classic
  document faces plus Segoe UI's UI/emoji variants (exotic-script fonts such
  as Tibetan, Mongolian, Yi, Tai, PhagsPa, Myanmar, Javanese, Indian and
  other rare scripts are only in the full aggregates); the zh-CN slim set
  additionally carries 宋体/黑体/楷体/仿宋/微软雅黑/等线 — the Traditional
  Chinese, Japanese, and Korean faces are kept out of it on purpose, they
  account for most of the size and are not needed for zh-CN documents.
- `nixosModules.honk` configures the honk proxy engine service;
  `nixosModules.default` imports every module provided by this flake.

## Licensing

Most Chinese-language fonts are restrictive (`redistributable = false`,
personal/non-commercial use only) and the microsoft fonts are unfree — check
a package's `meta.license` before binary caching or redistributing beyond
personal machines.

## Font updates

22 of the 25 vendor trees mirror
[brsvh/chinese-fonts-overlay](https://github.com/brsvh/chinese-fonts-overlay),
refreshed daily by `sync-fonts.yml`; `apple/`, `microsoft/`, and `zno/` are
maintained here. The microsoft tree is built from
`tools/gen-ms-sources/sources.nix`, which is generated from the
[uinv/windows-fonts](https://github.com/uinv/windows-fonts) `windows11`
snapshot: package `files` lists must match its exact-case file names, and
`gen.sh` regenerates `sources.nix` from the current branch tip (or a
pinned commit via `GEN_MS_SOURCES_PIN`) after verifying that coverage.

## CI

- `check.yml`: formatting (`nix fmt -- --fail-on-change`), the `tools/tests`
  regression tests, `shellcheck` on the shell sources, `statix`/`deadnix`
  Nix lint, an eval-only `--all-systems` flake check, and a build of the
  x86_64 packages and `nixosConfigurations` smoke test on push / PR
- `update.yml`: daily flake.lock bump and package updates through
  `tools/update`, which reads the `update.toml` recipe next to each app or
  font vendor and falls back to the flake's lockfile-pinned nix-update for
  apps without one; a failed package is rolled back before the next one
  starts, and any font aggregates whose vendor tree a commit touched are
  built. Everything is pushed only after a passing check
- `sync-fonts.yml`: daily font-tree sync from upstream mirrors, local trees
  excluded, pushed only after a passing check; the check builds the font
  aggregate of every vendor actually changed by the sync
- `.github/dependabot.yml` keeps the GitHub Actions in the workflows current;
  Nix itself is not pinned either — it follows the install-nix-action default,
  so the weekly action bumps carry the Nix version forward as well

## Package updates

`tools/update` discovers every directory under `packages/apps`. An app
without an `update.toml` uses the flake's lockfile-pinned `nix-update` with
its default flags. To pass flags, add a recipe that declares the strategy:

```toml
strategy = "nix-update"
flags = ["--version-regex=^v([0-9]+[.][0-9]+[.][0-9]+)$"]
```

Apps whose upstream needs custom asset names, a rolling branch, or a
non-GitHub release feed use a declarative `pins` recipe instead. Version
lookups and hash lookups are separate values, so a recipe can read release
digests from the GitHub API without downloading assets:

```toml
strategy = "pins"
paths = ["package.nix"]
commit = "demo: {old.version} -> {release.version}"

[values.release]
kind = "github-release"
repo = "owner/demo"

[values.hash-x86]
kind = "asset"
release = "release"
asset = "demo-{release.version}-linux-x86_64.tar.gz"

[pins.version]
pattern = '  version = "(.*)";'
value = "{release.version}"

[pins.hash-x86]
pattern = '    x86_64-linux = "(.*)";'
value = "{hash-x86}"
```

Values resolve in dependency order, not declaration order. A pin without a
`value` only captures its current text for use as `{old.<pin>}` (the Apple
font recipe hashes the captured URL). Pins are written atomically after
every file in a multi-file recipe resolves, and a failed package is rolled
back before the next one starts. Font vendors are updated only when
`packages/fonts/<vendor>/update.toml` exists.

`./tools/update plan` lists the resolved strategies,
`./tools/update check [package...]` resolves recipes without writing, and
`./tools/update apply [--no-flake] [package...]` runs the update. The test
suite lives at `tools/tests/test-update`.

## Development

`nix fmt` (nixfmt via treefmt) and `nix flake check` are the base loop;
`nix develop` provides `nixfmt-tree`, `statix`, `deadnix`, `shellcheck`,
`python3`, and `nix-update`; `python3 tools/tests/test-update` exercises the
recipe resolver and the update orchestration against local fixtures.
`./tools/update plan` shows each package's strategy, `./tools/update check`
resolves recipes without writing, and `./tools/update apply` runs the daily
update locally (add a package name to limit it).
