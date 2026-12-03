# Package updates

`tools/update` discovers every directory under `packages/apps`. An app
without an `update.toml` uses the flake's lockfile-pinned `nix-update` with
its default flags.

## nix-update recipes

To pass flags, add a recipe that declares the strategy:

```toml
strategy = "nix-update"
flags = ["--version-regex=^v([0-9]+[.][0-9]+[.][0-9]+)$"]
```

## Custom recipes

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
`value` only captures its current text for use as `{old.<pin>}`; the Apple
font recipe uses that to hash the captured DMG URL. Pins are written
atomically after every file in a multi-file recipe resolves, and a failed
package is rolled back before the next one starts.

Supported value kinds:

- `url` - fetch a document, optionally as JSON
- `github-release` - latest release, or the newest tag matching a regex
- `asset` - a release asset's `sha256` digest (no download)
- `prefetch` - `nix flake prefetch --json`
- `derive` - extract from another value with `json_path` or `regex`

`validate` is a full-match regex for scalar values. `transform` supports
`sri`, `dmghash`, `short`, and `iso`; `asset` defaults to `sri`. Pin patterns
must contain exactly one capture group. Use `{changed}` in a multi-file
recipe's commit message for the changed directories.

Font vendors are updated only when `packages/fonts/<vendor>/update.toml`
exists.

## Commands

```bash
./tools/update plan
./tools/update check [package...]
./tools/update apply [--no-flake] [package...]
```

`plan` lists the resolved strategy for every package. `check` resolves
recipes without writing, but it contacts upstream APIs. `apply` rewrites
files and creates commits; it also updates `flake.lock` when no package
selection is given, unless `--no-flake` is set. The offline test suite is
`python3 tools/tests/test-update`.
