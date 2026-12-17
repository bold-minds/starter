#!/usr/bin/env -S uv run --script
# Copyright 2026 Bold Minds
# /// script
# requires-python = "==3.14.*"
# dependencies = []
# ///
"""Put the same start into an app's repo: its commands, its checks, a program and a site that start.

Usage (the first line runs it through uv, which fetches the pinned Python):
    start_app.py <folder> [--program <name>]... [--site <name>]

`<folder>` is a git repo. A name is in lower case, its words joined by hyphens, such as `chores-program`; at least one
program or the site is given, and an app has one site at most. Each file of `standard/` beside this folder is copied,
the names filled in where `__PROGRAM__`, `__SITE__` and `__MODULE__` stand:
- `app/`, every app's: its Taskfile, scripts, GitHub workflows, .gitignore and compose.yaml.
- `go/`, an app's with a program: go.mod, the Go lint, the server and the runner of the .feature files.
- `program/`, each program's: `cmd/<program>/` and `docker/<program>.Dockerfile`.
- `site/`, the site's, into `<site>/`.
`__MODULE__` is the repo's address on GitHub when its remote `origin` is there, else the folder's name.

A file that is there already is kept. compose.yaml is the one file it changes: each program and the site get a
service in it, from `services/`, after the services it has, unless it has a service of that name.

Prints `Added: <path>` or `Kept: <path>`, a line each in the order of their paths, `Added: compose.yaml (<names>)`
when compose.yaml was there and gained services, and exits 0; else prints one line that says what is wrong, and
exits 1, having written nothing when the folder isn't a git repo, a name is wrong, or there would be two sites. It
installs nothing and calls nothing on the network.
"""

import argparse
import itertools
import re
import shutil
import subprocess  # ruff: ignore[suspicious-subprocess-import]: runs git, never a shell
import sys
from pathlib import Path

STANDARD = Path(__file__).resolve().parent.parent / "standard"
NAME = re.compile(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*")
GITHUB = re.compile(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$")
SERVICES = re.compile(r"services:[ \t]*(?:#.*)?\n")  # compose.yaml's line that its services follow
TOP_LEVEL = re.compile(r"[^\s#]")  # a line that starts compose.yaml's next key, after its services


def refusal(folder: Path, programs: list[str], sites: list[str]) -> str:
    """Say why the app can't start this way, or give "" when it can."""
    names = [*programs, *sites]
    wrong = [name for name in names if not NAME.fullmatch(name)]
    twice = sorted({name for name in names if names.count(name) > 1})
    had_sites = {config.parent.name for config in folder.glob("*/astro.config.mjs")}
    had_programs = {main.parent.name for main in folder.glob("cmd/*/main.go")}
    taken = sorted((set(programs) & had_sites) | (set(sites) & had_programs))
    there = sorted(had_sites | set(sites))
    reasons = [
        (not names, "give at least one --program or the --site"),
        (wrong, f"a name is lower case letters and digits, its words joined by hyphens: {', '.join(wrong)}"),
        (twice, f"a name is given twice: {', '.join(twice)}"),
        (taken, f"a program and the site can't share a name, and the app has one already: {', '.join(taken)}"),
        (len(there) > 1, f"there would be two sites: {', '.join(there)}"),
        (not (folder / ".git").exists(), f"not a git repo: {folder}"),
    ]
    return next((reason for refused, reason in reasons if refused), "")


def module_of(folder: Path) -> str:
    """Give the Go module's name: the repo's address on GitHub when its remote `origin` is there, else the folder's."""
    git = shutil.which("git") or "git"
    remote = subprocess.run(  # ruff: ignore[subprocess-without-shell-equals-true]: git, the folder its one argument
        [git, "-C", str(folder), "config", "--get", "remote.origin.url"], capture_output=True, text=True, check=False
    )
    found = GITHUB.search(remote.stdout.strip())
    return f"github.com/{found[1]}" if found else folder.name


def fill(text: str, names: dict[str, str]) -> str:
    """Put each name where its placeholder stands."""
    for placeholder, name in names.items():
        text = text.replace(placeholder, name)
    return text


def files(part: str, names: dict[str, str], into: str = "") -> dict[str, tuple[Path, dict[str, str]]]:
    """Give each file of one part of the standard, by where it goes in the app, with its source and its names."""
    root = STANDARD / part
    sources = (path for path in root.rglob("*") if path.is_file())
    return {into + fill(path.relative_to(root).as_posix(), names): (path, names) for path in sources}


def put(folder: Path, path: str, source: Path, names: dict[str, str]) -> str:
    """Copy a file of the standard into the app with its names filled in, unless the app has one there."""
    target = folder / path
    if target.exists():
        return f"Kept: {path}"
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(fill(source.read_bytes().decode(), names).encode())
    shutil.copymode(source, target)
    return f"Added: {path}"


def compose(folder: Path, services: dict[str, tuple[str, str]]) -> str:
    """Give compose.yaml a service for each program and the site it lacks, after the services it has.

    A service goes after the last line of the services that isn't a comment, so the comments that close them stay last,
    a blank line between it and the service before it, and between it and what follows.
    """
    target = folder / "compose.yaml"
    existed = target.exists()
    text = (target if existed else STANDARD / "app" / "compose.yaml").read_bytes().decode()
    new = [name for name in services if not re.search(rf"^  {re.escape(name)}:", text, re.MULTILINE)]
    if existed and not new:
        return "Kept: compose.yaml"
    lines = [line if line.endswith("\n") else f"{line}\n" for line in text.splitlines(keepends=True)]
    start = next((number for number, line in enumerate(lines, 1) if SERVICES.fullmatch(line)), None)
    if start is None:
        lines.append("services:\n")
        start = len(lines)
    under = itertools.takewhile(lambda line: not TOP_LEVEL.match(line), lines[start:])
    said = [number for number, line in enumerate(under, start + 1) if line.strip() and line.lstrip()[0] != "#"]
    at = said[-1] if said else start
    blocks = [
        fill((STANDARD / "services" / f"{kind}.yaml").read_bytes().decode(), {placeholder: name})
        for name, (kind, placeholder) in services.items()
        if name in new
    ]
    before = ["\n"] if said else []
    after = ["\n"] if lines[at:] and lines[at].strip() else []
    lines[at:at] = [*before, "\n".join(blocks), *after]
    target.write_bytes("".join(lines).encode())
    return f"Added: compose.yaml ({', '.join(new)})" if existed else "Added: compose.yaml"


def start(folder: Path, programs: list[str], site: str) -> list[str]:
    """Put the standard into the app; gives a line for each file, Added or Kept, in the order of their paths."""
    module = {"__MODULE__": module_of(folder)}
    wanted = files("app", module)
    del wanted["compose.yaml"]
    if programs:
        wanted |= files("go", module)
    for program in programs:
        wanted |= files("program", module | {"__PROGRAM__": program})
    if site:
        wanted |= files("site", module | {"__SITE__": site}, f"{site}/")
    services = dict.fromkeys(programs, ("program", "__PROGRAM__"))
    services |= {site: ("site", "__SITE__")} if site else {}
    lines = {path: put(folder, path, *wanted[path]) for path in sorted(wanted)}
    lines["compose.yaml"] = compose(folder, services)
    return [lines[path] for path in sorted(lines)]


def main(argv: list[str] | None = None) -> int:
    """Start the app the command line names; prints a line for each file, or the line that says what is wrong."""
    parser = argparse.ArgumentParser(prog="start-app", description=__doc__.partition("\n")[0])
    parser.add_argument("folder", type=Path, help="the app's git repo")
    parser.add_argument("--program", action="append", default=[], help="a Go program, such as chores-program")
    parser.add_argument("--site", action="append", default=[], help="the site, such as chores-site")
    args = parser.parse_args(argv)
    folder = args.folder.resolve()
    reason = refusal(folder, args.program, args.site)
    if reason:
        sys.stdout.write(f"start-app: {reason}\n")
        return 1
    try:
        lines = start(folder, args.program, next(iter(args.site), ""))
    except OSError as error:
        sys.stdout.write(f"start-app: {error.filename}: {error.strerror}\n")
        return 1
    sys.stdout.write("".join(f"{line}\n" for line in lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
