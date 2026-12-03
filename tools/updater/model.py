"""Load and validate update recipes.

The schema is intentionally small and strict: a typo in a recipe is a hard
error, not a silently ignored field.  Recipes are discovered from
`packages/apps/*/update.toml` and `packages/fonts/*/update.toml`; every app
without a recipe keeps the conventional nix-update strategy.
"""

from __future__ import annotations

import re
import tomllib
from dataclasses import dataclass
from pathlib import Path

APP_ROOT = Path("packages/apps")
FONT_ROOT = Path("packages/fonts")
RECIPE = "update.toml"

TRANSFORMS = frozenset({"sri", "dmghash", "short", "iso"})

NIX_UPDATE_FIELDS = {"strategy", "flags"}
PINS_FIELDS = {
    "strategy",
    "paths",
    "commit",
    "diff",
    "changelog",
    "values",
    "pins",
}
PIN_FIELDS = {"pattern", "value", "validate"}

# Per-kind fields.  `validate`/`transform` are accepted only where the kind
# produces a scalar; a release document cannot be transformed into a string.
VALUE_FIELDS = {
    "url": {"kind", "url", "json", "json_path", "validate", "transform"},
    "github-release": {"kind", "repo", "tag"},
    "asset": {"kind", "release", "asset", "validate", "transform"},
    "prefetch": {"kind", "ref", "json_path", "validate", "transform"},
    "derive": {"kind", "from", "json_path", "regex", "validate", "transform"},
}

NAME = re.compile(r"[\w.-]+")


class ConfigError(Exception):
    """A recipe is malformed or points at something that does not exist."""


@dataclass(frozen=True)
class ValueSpec:
    name: str
    kind: str
    data: dict


@dataclass(frozen=True)
class PinSpec:
    name: str
    pattern: str
    regex: re.Pattern[str]
    value: str | None
    validate: str | None


@dataclass(frozen=True)
class Package:
    name: str
    group: str  # "app" or "font"
    directory: Path
    config_path: Path | None
    strategy: str  # "pins", "nix-update", or "none"
    flags: tuple[str, ...] = ()
    paths: tuple[Path, ...] = ()
    commit: str | None = None
    diff: str | None = None
    changelog: str | None = None
    values: tuple[ValueSpec, ...] = ()
    pins: tuple[PinSpec, ...] = ()

    @property
    def label(self) -> str:
        return f"{self.group} {self.name}"


@dataclass(frozen=True)
class Plan:
    root: Path
    packages: tuple[Package, ...]

    def select(self, names: list[str]) -> tuple[Package, ...]:
        if not names:
            return self.packages
        wanted = set(names)
        known = {package.name for package in self.packages}
        unknown = sorted(wanted - known)
        if unknown:
            raise ConfigError("unknown package(s): " + " ".join(unknown))
        return tuple(package for package in self.packages if package.name in wanted)


def _expect(condition: bool, where: str, message: str) -> None:
    if not condition:
        raise ConfigError(f"{where}: {message}")


def _string(table: dict, key: str, where: str, *, required: bool = False) -> str | None:
    value = table.get(key)
    if value is None:
        if required:
            raise ConfigError(f"{where}: missing {key!r}")
        return None
    _expect(isinstance(value, str) and value != "", where, f"{key!r} must be a non-empty string")
    return value


def _string_list(table: dict, key: str, where: str) -> list[str]:
    value = table.get(key)
    _expect(isinstance(value, list) and value, where, f"{key!r} must be a non-empty array")
    for item in value:
        _expect(isinstance(item, str) and item != "", where, f"{key!r} must contain strings")
    return value


def _table(value, where: str) -> dict:
    _expect(isinstance(value, dict), where, "must be a table")
    return value


def _regex(value: str, where: str) -> str:
    try:
        re.compile(value)
    except re.error as exc:
        raise ConfigError(f"{where}: invalid regex: {exc}") from exc
    return value


def _expand(directory: Path, patterns: list[str], where: str) -> tuple[Path, ...]:
    files: list[Path] = []
    for pattern in patterns:
        _expect(not Path(pattern).is_absolute(), where, f"path {pattern!r} must be relative")
        matches = sorted(path for path in directory.glob(pattern) if path.is_file())
        _expect(bool(matches), where, f"path {pattern!r} matches no files")
        for path in matches:
            resolved = path.resolve()
            _expect(
                directory.resolve() in resolved.parents,
                where,
                f"path {pattern!r} escapes {directory}",
            )
            files.append(resolved)
    # A path may be selected by two patterns; process each file once.
    return tuple(dict.fromkeys(files))


def _parse_value(name: str, raw, where: str) -> ValueSpec:
    table = _table(raw, where)
    kind = _string(table, "kind", where, required=True)
    _expect(kind in VALUE_FIELDS, where, f"unknown value kind {kind!r}")
    unknown = set(table) - VALUE_FIELDS[kind]
    _expect(not unknown, where, "unknown field(s): " + ", ".join(sorted(unknown)))

    data = dict(table)
    if kind == "url":
        _string(table, "url", where, required=True)
        json_mode = table.get("json", False)
        _expect(isinstance(json_mode, bool), where, "'json' must be a boolean")
        if "json_path" in table:
            _expect(json_mode, where, "'json_path' requires 'json = true'")
            _string(table, "json_path", where)
        elif json_mode and (table.get("validate") or table.get("transform")):
            raise ConfigError(f"{where}: validate/transform need json_path")
    elif kind == "github-release":
        _string(table, "repo", where, required=True)
        tag = _string(table, "tag", where)
        if tag:
            _regex(tag, where)
    elif kind == "asset":
        _string(table, "release", where, required=True)
        _string(table, "asset", where, required=True)
        data.setdefault("transform", "sri")
    elif kind == "prefetch":
        _string(table, "ref", where, required=True)
        if "json_path" in table:
            _string(table, "json_path", where)
        elif table.get("validate") or table.get("transform"):
            raise ConfigError(f"{where}: validate/transform need json_path")
    elif kind == "derive":
        _string(table, "from", where, required=True)
        fields = [key for key in ("json_path", "regex") if key in table]
        _expect(len(fields) == 1, where, "derive needs exactly one of 'json_path' or 'regex'")
        if "json_path" in table:
            _string(table, "json_path", where, required=True)
        else:
            _regex(_string(table, "regex", where, required=True), where)

    if "validate" in table:
        _regex(_string(table, "validate", where, required=True), where)
    if "transform" in table:
        transform = _string(table, "transform", where, required=True)
        _expect(transform in TRANSFORMS, where, f"unknown transform {transform!r}")
    return ValueSpec(name=name, kind=kind, data=data)


def _parse_pin(name: str, raw, where: str) -> PinSpec:
    table = _table(raw, where)
    unknown = set(table) - PIN_FIELDS
    _expect(not unknown, where, "unknown field(s): " + ", ".join(sorted(unknown)))
    pattern = _string(table, "pattern", where, required=True)
    try:
        regex = re.compile(pattern, re.MULTILINE)
    except re.error as exc:
        raise ConfigError(f"{where}: invalid pattern: {exc}") from exc
    _expect(regex.groups == 1, where, "pattern must contain exactly one capture group")
    value = _string(table, "value", where)
    validate = _string(table, "validate", where)
    if validate:
        _regex(validate, where)
    return PinSpec(name=name, pattern=pattern, regex=regex, value=value, validate=validate)


def _parse_recipe(path: Path, root: Path, group: str) -> Package:
    try:
        raw = tomllib.loads(path.read_text())
    except (OSError, tomllib.TOMLDecodeError) as exc:
        raise ConfigError(f"{path}: {exc}") from exc

    where = str(path.relative_to(root))
    strategy = _string(raw, "strategy", where, required=True)
    name = path.parent.name

    if strategy == "none":
        unknown = set(raw) - {"strategy"}
        _expect(not unknown, where, "unknown field(s): " + ", ".join(sorted(unknown)))
        return Package(name, group, path.parent, path, "none")

    if strategy == "nix-update":
        unknown = set(raw) - NIX_UPDATE_FIELDS
        _expect(not unknown, where, "unknown field(s): " + ", ".join(sorted(unknown)))
        flags: tuple[str, ...] = ()
        if "flags" in raw:
            flags = tuple(_string_list(raw, "flags", where))
        return Package(name, group, path.parent, path, "nix-update", flags=flags)

    _expect(strategy == "pins", where, "strategy must be 'pins', 'nix-update' or 'none'")
    unknown = set(raw) - PINS_FIELDS
    _expect(not unknown, where, "unknown field(s): " + ", ".join(sorted(unknown)))

    paths = _expand(path.parent, _string_list(raw, "paths", where), where)
    commit = _string(raw, "commit", where, required=True)
    diff = _string(raw, "diff", where)
    changelog = _string(raw, "changelog", where)

    values_table = _table(raw.get("values", {}), f"{where}: values")
    pins_table = _table(raw.get("pins", {}), f"{where}: pins")
    _expect(bool(pins_table), where, "pins must not be empty")

    values = tuple(
        _parse_value(value_name, raw_value, f"{where}: values.{value_name}")
        for value_name, raw_value in values_table.items()
    )
    pins = tuple(
        _parse_pin(pin_name, raw_pin, f"{where}: pins.{pin_name}")
        for pin_name, raw_pin in pins_table.items()
    )
    for value in values:
        _expect(bool(NAME.fullmatch(value.name)), where, f"bad value name {value.name!r}")
        _expect(value.name != "old", where, "value name 'old' is reserved")
    value_names = {value.name for value in values}
    for value in values:
        if value.kind == "derive":
            root = value.data["from"].split(".")[0]
            _expect(root in value_names, where, f"value {value.name!r} reads unknown value {root!r}")
        elif value.kind == "asset":
            _expect(
                value.data["release"] in value_names,
                where,
                f"value {value.name!r} reads unknown release {value.data['release']!r}",
            )
    for pin in pins:
        _expect(bool(NAME.fullmatch(pin.name)), where, f"bad pin name {pin.name!r}")
    if not any(pin.value is not None for pin in pins):
        raise ConfigError(f"{where}: at least one pin must have a 'value'")

    # A multi-file recipe captures one old value per file.  Referencing
    # `old.*` from the shared commit message would be ambiguous, so reject it.
    if len(paths) > 1:
        for label, template in (("commit", commit), ("diff", diff), ("changelog", changelog)):
            if template and "{old." in template:
                raise ConfigError(
                    f"{where}: {label} may not reference old.* in a multi-file recipe"
                )

    return Package(
        name,
        group,
        path.parent,
        path,
        "pins",
        paths=paths,
        commit=commit,
        diff=diff,
        changelog=changelog,
        values=values,
        pins=pins,
    )


def load_plan(root: Path) -> Plan:
    root = root.resolve()
    packages: list[Package] = []

    app_root = root / APP_ROOT
    _expect(app_root.is_dir(), str(APP_ROOT), "directory does not exist")
    for directory in sorted(path for path in app_root.iterdir() if path.is_dir()):
        recipe = directory / RECIPE
        if recipe.is_file():
            packages.append(_parse_recipe(recipe, root, "app"))
        else:
            packages.append(Package(directory.name, "app", directory, None, "nix-update"))

    font_root = root / FONT_ROOT
    if font_root.is_dir():
        for directory in sorted(path for path in font_root.iterdir() if path.is_dir()):
            recipe = directory / RECIPE
            if recipe.is_file():
                packages.append(_parse_recipe(recipe, root, "font"))

    names = [package.name for package in packages]
    duplicates = sorted({name for name in names if names.count(name) > 1})
    _expect(not duplicates, "update plan", "duplicate package name(s): " + ", ".join(duplicates))
    return Plan(root, tuple(sorted(packages, key=lambda package: (package.group, package.name))))
