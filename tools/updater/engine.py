"""Resolve recipe values, rewrite pins, and run the two update strategies."""

from __future__ import annotations

import base64
import hashlib
import json
import os
import re
import subprocess
import tempfile
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path

from .model import Package, Plan, ValueSpec

TOKEN = re.compile(r"\{([\w.-]+)(?::(\w+))?\}")
RELEASE_VERSION = re.compile(r"[0-9][0-9A-Za-z.+-]*")
HEX256 = re.compile(r"[0-9a-f]{64}")


class UpdateError(Exception):
    """An update could not be completed."""


class MissingValue(UpdateError):
    """A template referenced a value that may still be resolved later."""

    def __init__(self, token: str):
        super().__init__(f"unknown template value: {{{token}}}")
        self.token = token


@dataclass(frozen=True)
class PinResult:
    changed: tuple[Path, ...]
    message: str | None


@dataclass(frozen=True)
class Result:
    name: str
    strategy: str
    ok: bool
    detail: str


def log(message: str) -> None:
    print(message, flush=True)


def _run(args: list[str], root: Path, **kwargs) -> subprocess.CompletedProcess:
    log("+ " + " ".join(args))
    return subprocess.run(args, cwd=root, **kwargs)


def _git(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=root, capture_output=True, text=True)


def _sri(hex_digest: str) -> str:
    if not HEX256.fullmatch(hex_digest):
        raise UpdateError(f"not a sha256 hex digest: {hex_digest!r}")
    return "sha256-" + base64.b64encode(bytes.fromhex(hex_digest)).decode()


def _iso_date(value: str) -> str:
    try:
        stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as exc:
        raise UpdateError(f"not an ISO timestamp: {value!r}") from exc
    return stamp.astimezone(timezone.utc).strftime("%Y-%m-%d")


class Fetcher:
    """Network and Nix access with process-wide caching.

    A multi-file recipe resolves values once per file so that each file can
    derive values from its own captured pins.  Caching by request means the
    shared inputs (release API responses, prefetches, downloads) are still
    fetched only once.
    """

    def __init__(self, root: Path):
        self.root = root
        self._documents: dict[str, bytes] = {}
        self._releases: dict[tuple[str, str | None], dict] = {}
        self._prefetches: dict[str, dict] = {}
        self._downloads: dict[str, str] = {}

    def document(self, url: str) -> bytes:
        if url in self._documents:
            return self._documents[url]
        last = ""
        for _ in range(5):
            args = [
                "curl",
                "-fsSL",
                "--connect-timeout",
                "30",
                "-A",
                "nix-packages/update",
                *self._auth(url),
                url,
            ]
            result = subprocess.run(args, capture_output=True)
            if result.returncode == 0:
                self._documents[url] = result.stdout
                return result.stdout
            last = result.stderr.decode(errors="replace")[-300:]
            if b"error: 403" in result.stderr:
                if url.startswith("https://api.github.com/"):
                    raise UpdateError(
                        f"could not fetch {url}: {last.strip()}"
                        " (GitHub API rate limit; export GH_TOKEN to authenticate)"
                    )
                break
        raise UpdateError(f"could not fetch {url}: {last}")

    @staticmethod
    def _auth(url: str) -> list[str]:
        if not url.startswith("https://api.github.com/"):
            return []
        token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
        return ["-H", f"Authorization: Bearer {token}"] if token else []

    def json(self, url: str):
        try:
            return json.loads(self.document(url))
        except json.JSONDecodeError as exc:
            raise UpdateError(f"invalid JSON from {url}: {exc}") from exc

    def github_release(self, repo: str, tag_pattern: str | None) -> dict:
        key = (repo, tag_pattern)
        if key in self._releases:
            return self._releases[key]
        if tag_pattern:
            url = f"https://api.github.com/repos/{repo}/releases?per_page=100"
            releases = self.json(url)
            if not isinstance(releases, list):
                raise UpdateError(f"expected a release list from {url}")
            release = next(
                (
                    item
                    for item in releases
                    if isinstance(item, dict)
                    and re.fullmatch(tag_pattern, str(item.get("tag_name", "")))
                ),
                None,
            )
            if release is None:
                raise UpdateError(f"{repo}: no release matched tag regex {tag_pattern!r}")
        else:
            url = f"https://api.github.com/repos/{repo}/releases/latest"
            release = self.json(url)
        if not isinstance(release, dict):
            raise UpdateError(f"{repo}: invalid release document")
        tag = str(release.get("tag_name", ""))
        version = tag[1:] if tag.startswith("v") else tag
        if not RELEASE_VERSION.fullmatch(version):
            raise UpdateError(f"{repo}: unusable release tag {tag!r}")
        annotated = {**release, "tag": tag, "version": version}
        self._releases[key] = annotated
        return annotated

    def prefetch(self, ref: str) -> dict:
        if ref in self._prefetches:
            return self._prefetches[ref]
        result = subprocess.run(
            ["nix", "flake", "prefetch", "--json", ref],
            cwd=self.root,
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            raise UpdateError(f"nix flake prefetch failed for {ref}: {result.stderr.strip()}")
        try:
            data = json.loads(result.stdout)
        except json.JSONDecodeError as exc:
            raise UpdateError(f"invalid prefetch output for {ref}: {exc}") from exc
        self._prefetches[ref] = data
        return data

    def download_sri(self, url: str) -> str:
        if url in self._downloads:
            return self._downloads[url]
        with tempfile.NamedTemporaryFile() as tmp:
            for _ in range(5):
                result = subprocess.run(
                    ["curl", "-fsSL", "--connect-timeout", "30", "-o", tmp.name, url],
                    capture_output=True,
                )
                if result.returncode == 0:
                    break
            else:
                raise UpdateError(f"download failed after retries: {url}")
            digest = hashlib.sha256(Path(tmp.name).read_bytes()).hexdigest()
        self._downloads[url] = _sri(digest)
        return self._downloads[url]


def _json_path(node, path: str):
    for part in path.split("."):
        try:
            node = node[int(part)] if part.isdigit() else node[part]
        except (KeyError, IndexError, TypeError) as exc:
            raise UpdateError(f"JSON path {path!r} does not exist") from exc
    return node


def _lookup(namespace: dict, name: str):
    """Flat names first, then dotted paths into an already-resolved document."""
    if name in namespace:
        return namespace[name]
    parts = name.split(".")
    for cut in range(len(parts) - 1, 0, -1):
        key = ".".join(parts[:cut])
        if key not in namespace:
            continue
        node = namespace[key]
        for part in parts[cut:]:
            try:
                node = node[int(part)] if part.isdigit() else node[part]
            except (KeyError, IndexError, TypeError) as exc:
                raise UpdateError(f"unknown template value: {{{name}}}") from exc
        return node
    raise MissingValue(name)


def _transform(value, kind: str, fetcher: Fetcher):
    if kind == "sri":
        return _sri(str(value))
    if kind == "dmghash":
        return fetcher.download_sri(str(value))
    if kind == "short":
        return str(value)[:7]
    if kind == "iso":
        return _iso_date(str(value))
    raise UpdateError(f"unknown transform: {kind}")


def render(template: str, namespace: dict, fetcher: Fetcher, *, lenient: bool = False) -> str:
    def token(match: re.Match) -> str:
        key, transform = match.group(1), match.group(2)
        try:
            value = _lookup(namespace, key)
        except MissingValue:
            if lenient:
                # Regex templates contain quantifiers such as {64}; only
                # tokens matching an actual namespace entry are substituted.
                return match.group(0)
            raise
        if isinstance(value, (dict, list)) and not transform:
            raise UpdateError(f"template value {{{key}}} is not a scalar")
        if transform:
            value = _transform(value, transform, fetcher)
        return str(value)

    return TOKEN.sub(token, template)


def _scalar(spec: ValueSpec, value, fetcher: Fetcher):
    validate = spec.data.get("validate")
    if validate and not re.fullmatch(validate, str(value)):
        raise UpdateError(f"{spec.name} failed validation: {value!r}")
    transform = spec.data.get("transform")
    if transform:
        value = _transform(value, transform, fetcher)
    return value


def _resolve_one(spec: ValueSpec, namespace: dict, fetcher: Fetcher):
    data = spec.data
    kind = spec.kind

    if kind == "github-release":
        return fetcher.github_release(data["repo"], data.get("tag"))

    if kind == "url":
        url = render(data["url"], namespace, fetcher)
        if data.get("json"):
            document = fetcher.json(url)
            if "json_path" in data:
                return _scalar(spec, _json_path(document, data["json_path"]), fetcher)
            if data.get("validate") or data.get("transform"):
                raise UpdateError(f"{spec.name}: validate/transform need json_path")
            return document
        if "json_path" in data:
            raise UpdateError(f"{spec.name}: json_path requires json = true")
        return _scalar(spec, fetcher.document(url).decode().strip(), fetcher)

    if kind == "prefetch":
        ref = render(data["ref"], namespace, fetcher)
        document = fetcher.prefetch(ref)
        if "json_path" in data:
            return _scalar(spec, _json_path(document, data["json_path"]), fetcher)
        if data.get("validate") or data.get("transform"):
            raise UpdateError(f"{spec.name}: validate/transform need json_path")
        return document

    if kind == "derive":
        source = _lookup(namespace, data["from"])
        if "json_path" in data:
            return _scalar(spec, _json_path(source, data["json_path"]), fetcher)
        pattern = render(data["regex"], namespace, fetcher, lenient=True)
        if not isinstance(source, str):
            raise UpdateError(f"{spec.name}: regex source must be a string")
        match = re.search(pattern, source)
        if match is None:
            raise UpdateError(f"{spec.name}: regex did not match")
        return _scalar(spec, match.group(1), fetcher)

    if kind == "asset":
        release = _lookup(namespace, data["release"])
        if not isinstance(release, dict):
            raise UpdateError(f"{spec.name}: release source is not an object")
        asset_name = render(data["asset"], namespace, fetcher)
        asset = next(
            (item for item in release.get("assets", []) if item.get("name") == asset_name),
            None,
        )
        if asset is None:
            raise UpdateError(f"{spec.name}: release has no asset {asset_name!r}")
        digest = str(asset.get("digest") or "")
        if not digest.startswith("sha256:"):
            raise UpdateError(f"{spec.name}: asset {asset_name!r} has no sha256 digest")
        return _scalar(spec, digest.removeprefix("sha256:"), fetcher)

    raise UpdateError(f"{spec.name}: unknown value kind {kind!r}")


def _token_roots(spec: ValueSpec) -> set[str]:
    roots: set[str] = set()
    for value in spec.data.values():
        if isinstance(value, str):
            roots.update(match.group(1).split(".")[0] for match in TOKEN.finditer(value))
    return roots


def resolve_values(specs: tuple[ValueSpec, ...], namespace: dict, fetcher: Fetcher) -> None:
    """Resolve values in dependency order instead of declaration order."""
    pending = {spec.name: spec for spec in specs}
    while pending:
        progressed = False
        missing: MissingValue | None = None
        for name, spec in list(pending.items()):
            # Regex templates are rendered leniently so quantifiers such as
            # {64} survive.  That also means a real dependency would stay
            # literal, so wait for all referenced value names up front.
            if _token_roots(spec) & set(pending):
                continue
            try:
                namespace[name] = _resolve_one(spec, namespace, fetcher)
            except MissingValue as exc:
                missing = missing or exc
                continue
            del pending[name]
            progressed = True
        if not progressed:
            waiting = ", ".join(pending)
            detail = f" (waiting for {{{missing.token}}})" if missing else ""
            raise UpdateError(f"unresolved values: {waiting}{detail}")


def _atomic_write(path: Path, text: str) -> None:
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w") as handle:
            handle.write(text)
        os.replace(temp, path)
    except BaseException:
        try:
            os.unlink(temp)
        except FileNotFoundError:
            pass
        raise


def process_pins(package: Package, fetcher: Fetcher, *, write: bool) -> PinResult:
    if package.strategy != "pins":
        raise ValueError(f"{package.name} is not a pins package")
    if not package.paths or not package.pins:
        raise UpdateError(f"{package.name}: recipe has no files or pins")

    changed: list[tuple[Path, str]] = []
    last_namespace: dict = {}

    for path in package.paths:
        try:
            text = path.read_text()
        except OSError as exc:
            raise UpdateError(f"could not read {path}: {exc}") from exc

        matches: dict[str, re.Match] = {}
        old: dict[str, str] = {}
        for pin in package.pins:
            found = list(pin.regex.finditer(text))
            if len(found) != 1:
                raise UpdateError(
                    f"{path}: pin {pin.name!r} matched {len(found)} times (expected 1)"
                )
            match = found[0]
            value = match.group(1)
            if pin.validate and not re.fullmatch(pin.validate, value):
                raise UpdateError(f"{path}: pin {pin.name!r} failed validation: {value!r}")
            matches[pin.name] = match
            old[pin.name] = value

        namespace: dict = {"old": old}
        resolve_values(package.values, namespace, fetcher)
        last_namespace = namespace

        new_text = text
        # Replace from the end so earlier capture offsets stay valid.
        ordered = sorted(
            (pin for pin in package.pins if pin.value is not None),
            key=lambda pin: matches[pin.name].start(1),
            reverse=True,
        )
        for pin in ordered:
            match = matches[pin.name]
            value = render(pin.value, namespace, fetcher)
            new_text = new_text[: match.start(1)] + value + new_text[match.end(1) :]

        if new_text != text:
            changed.append((path, new_text))

    if not changed:
        return PinResult((), None)

    if write:
        for path, text in changed:
            _atomic_write(path, text)

    namespace = dict(last_namespace)
    namespace["changed"] = " ".join(sorted({path.parent.name for path, _ in changed}))
    message = render(package.commit, namespace, fetcher)
    trailers = []
    if package.diff:
        trailers.append(f"Diff: {render(package.diff, namespace, fetcher)}")
    if package.changelog:
        trailers.append(f"Changelog: {render(package.changelog, namespace, fetcher)}")
    if trailers:
        message += "\n\n" + "\n".join(trailers)

    if write:
        rels = [str(path.relative_to(fetcher.root)) for path, _ in changed]
        _git(fetcher.root, "add", "--", *rels)
        commit = _git(fetcher.root, "commit", "-m", message)
        if commit.returncode != 0:
            raise UpdateError(f"git commit failed: {commit.stderr.strip()}")
        log(message.splitlines()[0])
    return PinResult(tuple(path for path, _ in changed), message)


def rollback(root: Path, paths: tuple[Path, ...]) -> None:
    rels = [str(path.relative_to(root)) for path in paths]
    if not rels:
        return
    _git(root, "checkout", "HEAD", "--", *rels)
    _git(root, "clean", "-fdq", "--", *rels)


def flake_update(root: Path) -> None:
    result = _run(["nix", "flake", "update"], root)
    if result.returncode != 0:
        raise UpdateError("nix flake update failed")
    if _git(root, "status", "--porcelain", "--", "flake.lock").stdout.strip():
        _git(root, "add", "--", "flake.lock")
        commit = _git(root, "commit", "-m", "lock: update flake inputs")
        if commit.returncode != 0:
            raise UpdateError(f"git commit failed: {commit.stderr.strip()}")
        log("flake.lock: updated")


def nix_update(package: Package, root: Path) -> None:
    result = _run(
        [
            "nix",
            "run",
            ".#nix-update",
            "--",
            "--commit",
            "--flake",
            *package.flags,
            package.name,
        ],
        root,
    )
    if result.returncode != 0:
        raise UpdateError("nix-update failed")


def run(
    plan: Plan,
    packages: tuple[Package, ...],
    *,
    no_flake: bool,
    include_flake: bool,
) -> list[Result]:
    results: list[Result] = []

    if include_flake and not no_flake:
        try:
            flake_update(plan.root)
            results.append(Result("flake.lock", "lock", True, "updated"))
        except UpdateError as exc:
            results.append(Result("flake.lock", "lock", False, str(exc)))

    fetcher = Fetcher(plan.root)
    ordered = sorted(packages, key=lambda package: package.strategy != "pins")
    for package in ordered:
        if package.strategy == "none":
            results.append(Result(package.name, "none", True, "skipped"))
            continue
        log(f"==> {package.label}")
        try:
            if package.strategy == "pins":
                result = process_pins(package, fetcher, write=True)
                if result.changed:
                    detail = f"updated {len(result.changed)} file(s)"
                else:
                    detail = "already current"
            else:
                nix_update(package, plan.root)
                detail = "updated"
            results.append(Result(package.name, package.strategy, True, detail))
        except (UpdateError, OSError) as exc:
            rollback(plan.root, package.paths or (package.directory,))
            log(f"!! {package.name}: {exc}; rolled back")
            results.append(Result(package.name, package.strategy, False, str(exc)))
    return results


def check(plan: Plan, packages: tuple[Package, ...]) -> list[Result]:
    fetcher = Fetcher(plan.root)
    results: list[Result] = []
    for package in packages:
        if package.strategy == "none":
            results.append(Result(package.name, "none", True, "skipped"))
        elif package.strategy == "nix-update":
            results.append(Result(package.name, "nix-update", True, "not checked"))
        else:
            try:
                result = process_pins(package, fetcher, write=False)
                detail = "would update" if result.changed else "current"
                results.append(Result(package.name, "pins", True, detail))
            except (UpdateError, OSError) as exc:
                results.append(Result(package.name, "pins", False, str(exc)))
    return results
