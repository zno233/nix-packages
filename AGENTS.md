# AGENTS.md

Agent-facing guide for this repository. `README.md` documents public usage;
this file documents how to change the repo safely and what to run before
finishing. Keep both in sync when behavior changes.

## What this repo is

A personal Nix flake containing:

- prebuilt desktop apps under `packages/apps/<name>/package.nix`
- font vendor trees under `packages/fonts/<vendor>/<font>/package.nix`
- NixOS modules under `modules/nixosModules/`
- a composed overlay, font aggregates, and helper library

Supported systems are `x86_64-linux`, `aarch64-linux`, and
`aarch64-darwin`. Do not re-add `x86_64-darwin`; upstream nixpkgs no longer
supports it.

## Fast commands

| Task | Command |
|---|---|
| Format check | `nix fmt -- --fail-on-change` |
| Update-engine tests | `python3 tools/tests/test-update` |
| Validate update recipes | `./tools/update plan` |
| Resolve update recipes without writing | `./tools/update check <package>` |
| Build one package | `nix build .#<name>` |
| Eval-only flake check | `nix flake check --no-build` |
| Statix | `nix run .#statix -- check` |
| Deadnix | `nix run .#deadnix -- -L --fail -- .` |
| Shellcheck | `nix run .#shellcheck -- tools/gen-ms-sources/gen.sh` |

CI additionally runs `nix flake check --all-systems --no-build` and a full
build of the x86_64 packages/checks. Use the narrowest check that covers
your change; do not build all font aggregates unless a font vendor changed.
`nix develop` provides the formatter and lint tools if they are not on PATH.
`tools/update check` contacts upstream APIs; `tools/tests/test-update` is
offline.

## Architecture map

| Path | Responsibility |
|---|---|
| `flake.nix` | Outputs, supported systems, one `pkgsFor` per system |
| `overlays/apps.nix` | App discovery, app variants, lazy overlay |
| `overlays/fonts*` | Font scopes, aggregates, Windows editions |
| `packages/apps/` | One directory per app; auto-discovered |
| `packages/fonts/` | Vendor trees; auto-discovered and aggregated |
| `modules/` | NixOS modules; `default` imports all |
| `lib/` | Derivation, license, and overlay helpers |
| `tools/update` | Declarative package-update engine |
| `tools/gen-ms-sources/` | Generator for the Microsoft font manifest |
| `.github/workflows/` | Check, package update, and font sync CI |

### Apps

- Adding an app is just `packages/apps/<name>/package.nix`; no `flake.nix`
  edit is needed. Use `callPackage`, `finalAttrs`, and the package's real
  upstream release asset.
- If one directory exposes variants, declare them in the static `reexports`
  table in `overlays/apps.nix`. Overlay keys must stay static: nixpkgs
  re-applies overlays during stdenv bootstrap, so forcing a package while
  constructing the overlay recurses.
- Keep `meta.description`, `meta.homepage`, `meta.license`, and
  `meta.platforms` accurate. Unsupported platforms are filtered by the
  flake's existing `filterSupported`; do not add evaluation-time throws for
  platforms you do not package.

### Fonts

- Most vendor trees mirror `brsvh/chinese-fonts-overlay` and are replaced by
  `sync-fonts.yml`. Do not hand-edit mirrored vendor trees; change the
  upstream source instead unless the vendor is local.
- Local vendors are `apple/`, `microsoft/`, and `zno/`.
- `tools/gen-ms-sources/sources.nix` is generated. Regenerate it with
  `tools/gen-ms-sources/gen.sh`; do not edit it manually.
- Fonts are unfree or non-redistributable in many cases. Preserve
  `meta.license` and do not add binary caching/redistribution assumptions.
- `lib/licenses.nix` is generated with the vendor trees by `sync-fonts.yml`;
  do not hand-edit it. `checks.<system>.font-licenses` forces every font
  license, so a missing entry fails evaluation.

## Package updates

Recipes live next to what they update:

- `packages/apps/<app>/update.toml`
- `packages/fonts/<vendor>/update.toml`

An app without a recipe uses `nix-update` with default flags. A recipe with
`strategy = "nix-update"` only adds flags. A recipe with
`strategy = "pins"` declares values and file pins:

- values resolve in dependency order
- `asset` values read GitHub release digests without downloading
- a pin without `value` is capture-only, referenced as `{old.<pin>}`
- multi-file recipes write atomically after all files resolve
- failed packages roll back before the next package starts

Useful commands:

```bash
./tools/update plan
./tools/update check <package>
./tools/update apply --no-flake <package>
```

`apply` rewrites files and creates commits. Do not run it unless the user
asked for an actual package update. Use `check` for validation and tests for
logic changes.

When adding a package, prefer the default `nix-update` path. Add a `pins`
recipe only when version discovery, asset naming, hash source, or write-back
location cannot be expressed by `nix-update` flags. Do not add
`passthru.updateScript` to a package covered by a `pins` recipe; it can make
a direct `nix-update` choose the wrong asset.

## Editing rules

- Run `nix fmt` before committing. Nix code is formatted by `nixfmt-tree`.
- Keep overlay results lazy and keys static. Do not use `mapAttrs` to build
  overlay names; the existing `reexports` pattern exists for this reason.
- Prefer `lib` helpers and existing `callPackage` conventions over ad-hoc
  imports.
- Do not edit `flake.lock` by hand. CI/workflows update it.
- Do not commit secrets, tokens, build outputs, or `__pycache__`.
- Avoid broad rewrites of `packages/fonts/`; it is large and mostly synced.
  Read only the relevant vendor/font files.

## Verification

Minimum for most changes:

```bash
nix fmt -- --fail-on-change
nix flake check --no-build
```

For update-engine changes:

```bash
python3 tools/tests/test-update
./tools/update plan
```

For package changes, build the affected package:

```bash
nix build .#<name>
```

For font changes, evaluate first; build only the affected aggregate:

```bash
nix flake check --no-build
nix build .#<vendor>-fonts --no-link
```

Before finishing, run `git diff --check` and report exactly which checks
passed. If a check is too expensive or requires network/credentials, say so
instead of claiming it passed.

## Commits

Use conventional commits in the existing style:

```text
type(scope): short imperative summary
```

Examples: `feat(winc): init at 0.2.145`, `refactor(tools): ...`,
`fix(ci): ...`. Explain the motivation and tradeoff in the body; keep one
logical change per commit. Package-update commits generated by
`tools/update` include `Diff:` and `Changelog:` trailers; preserve that
convention when committing manually. Do not push unless asked.
