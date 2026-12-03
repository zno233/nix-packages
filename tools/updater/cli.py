"""Command line for the update engine."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from .engine import Result, check, run
from .model import ConfigError, Package, Plan, load_plan

DEFAULT_ROOT = Path(__file__).resolve().parents[2]


def _display(package: Package, root: Path) -> str:
    if package.config_path:
        config = package.config_path.relative_to(root)
    else:
        config = "-"
    if package.strategy == "pins":
        files = ", ".join(str(path.relative_to(root)) for path in package.paths)
        detail = f"{len(package.paths)} file(s): {files}"
    elif package.strategy == "nix-update":
        detail = " ".join(package.flags) or "default flags"
    else:
        detail = "disabled"
    return f"{package.group:<4} {package.name:<24} {package.strategy:<10} {detail}  [{config}]"


def _print_results(results: list[Result]) -> None:
    for result in results:
        mark = "ok" if result.ok else "FAILED"
        print(f"{mark:<6} {result.name:<24} {result.strategy:<10} {result.detail}", flush=True)


def _write_failed(path: str | None, results: list[Result]) -> None:
    if not path:
        return
    failed = [result.name for result in results if not result.ok]
    Path(path).write_text(" ".join(failed) + ("\n" if failed else ""))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Update this flake's packages.")
    parser.add_argument(
        "--root",
        type=Path,
        default=DEFAULT_ROOT,
        help=argparse.SUPPRESS,
    )
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("plan", help="show each package's update strategy")
    check_parser = commands.add_parser("check", help="resolve pin recipes without writing")
    check_parser.add_argument("packages", nargs="*", help="only these packages")
    apply_parser = commands.add_parser("apply", help="apply updates")
    apply_parser.add_argument(
        "--no-flake", action="store_true", help="leave flake.lock untouched"
    )
    apply_parser.add_argument(
        "--failed-file", help="write the failed package names here"
    )
    apply_parser.add_argument("packages", nargs="*", help="only these packages")
    args = parser.parse_args(argv)

    try:
        plan: Plan = load_plan(args.root)
        if args.command == "plan":
            for package in plan.packages:
                print(_display(package, plan.root))
            return 0

        selected = getattr(args, "packages", [])
        packages = plan.select(selected)
        if args.command == "check":
            results = check(plan, packages)
        else:
            results = run(
                plan,
                packages,
                no_flake=args.no_flake,
                include_flake=not selected,
            )
            _write_failed(args.failed_file, results)
    except ConfigError as exc:
        print(f"update: {exc}", file=sys.stderr)
        return 2

    _print_results(results)
    return 1 if any(not result.ok for result in results) else 0


if __name__ == "__main__":
    sys.exit(main())
