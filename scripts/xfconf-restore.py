#!/usr/bin/env python3
"""Replay an xfconf snapshot produced by lib/common.sh.

The installer records, for every property it is about to change, what the
property looked like *before* (channel, path, type, present/absent, value).
`uninstall.sh` feeds that file back into this tool, which either restores the
old value or removes a property that did not exist before.

Snapshot format (tab separated, one record per line):

    channel  path  type  state(present|absent)  value

Array values are joined with ``|`` in the snapshot; the type carries the
``[]`` suffix (``string[]``, ``int[]``).

Usage
-----
    xfconf-restore.py --snapshot FILE [--dry-run] [--only-channel CHANNEL]
                      [--skip-channel CHANNEL ...]

Exit status is 0 when every record was replayed (or skipped as unchanged),
1 when at least one record failed.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ARRAY_TYPES = {
    "string": "string",
    "int": "int",
    "uint": "uint",
    "double": "double",
    "bool": "bool",
    "int64": "int64",
    "uint64": "uint64",
}


def run(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


def read_current(channel: str, path: str, is_array: bool) -> str | None:
    result = run(["xfconf-query", "-c", channel, "-p", path])
    if result.returncode != 0:
        return None
    if is_array:
        lines = result.stdout.splitlines()
        # "Value is an array with N items:", "", item, item, …
        return "|".join(lines[2:])
    return result.stdout.strip()


def write_value(channel: str, path: str, ptype: str, value: str, dry_run: bool) -> bool:
    is_array = ptype.endswith("[]")
    base_type = ptype[:-2] if is_array else ptype

    if is_array:
        items = [item for item in value.split("|") if item != ""]
        if not items:
            # xfconf-query cannot create an array without a value: resetting is
            # the only faithful way to restore "no items".
            return reset_property(channel, path, recursive=True, dry_run=dry_run)
        # -a (--force-array) keeps a one-element array an array; -f does not
        # exist in xfconf-query and made every array restore fail.  Every value
        # carries its own -t, otherwise xfconf-query rejects the write with
        # "There are N new values, but only 1 types could be determined."
        cmd = ["xfconf-query", "-c", channel, "-p", path, "-a"]
        for item in items:
            cmd += ["-t", base_type, "-s", item]
    else:
        cmd = ["xfconf-query", "-c", channel, "-p", path, "-t", base_type, "-s", value]

    cmd.append("-n")
    if dry_run:
        print("  [dry-run] " + " ".join(cmd))
        return True
    result = run(cmd)
    if result.returncode != 0:
        # second attempt without --create (older xfconf)
        cmd = [c for c in cmd if c != "-n"]
        result = run(cmd)
    if result.returncode != 0:
        detail = result.stderr.strip() or result.stdout.strip() or "no output"
        print(f"  failed: {channel}{path} ({ptype}): {detail}", file=sys.stderr)
        print(f"  command: xfconf-query {' '.join(cmd)}", file=sys.stderr)
        return False
    return True


def reset_property(channel: str, path: str, recursive: bool, dry_run: bool) -> bool:
    cmd = ["xfconf-query", "-c", channel, "-p", path, "-r"]
    if recursive:
        cmd.append("-R")
    if dry_run:
        print("  [dry-run] " + " ".join(cmd))
        return True
    result = run(cmd)
    return result.returncode == 0


def parse_snapshot(path: Path) -> list[tuple[str, str, str, str, str]]:
    records: list[tuple[str, str, str, str, str]] = []
    for raw_line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if not raw_line or raw_line.startswith("#"):
            continue
        parts = raw_line.split("\t")
        while len(parts) < 5:
            parts.append("")
        channel, prop, ptype, state, value = parts[:5]
        if not channel or not prop:
            continue
        records.append((channel, prop, ptype or "string", state or "absent", value))
    return records


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Replay an xfconf snapshot.")
    parser.add_argument("--snapshot", required=True, help="snapshot file")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--only-channel", action="append", default=[],
                        help="only replay records of this channel (repeatable)")
    parser.add_argument("--skip-channel", action="append", default=[],
                        help="skip records of this channel (repeatable)")
    args = parser.parse_args(argv)

    snapshot = Path(args.snapshot)
    if not snapshot.is_file():
        print(f"snapshot not found: {snapshot}", file=sys.stderr)
        return 1

    records = parse_snapshot(snapshot)
    if not records:
        print("snapshot is empty — nothing to restore")
        return 0

    failures = 0
    restored = 0
    removed = 0
    unchanged = 0

    # Restore parents before children is not needed (xfconf creates missing
    # parents), but restoring in reverse order removes children first, which
    # keeps the resulting XML tidy.
    for channel, prop, ptype, state, value in reversed(records):
        if args.only_channel and channel not in args.only_channel:
            continue
        if channel in args.skip_channel:
            continue

        is_array = ptype.endswith("[]")
        current = read_current(channel, prop, is_array)

        if state == "absent":
            if current is None:
                unchanged += 1
                continue
            if reset_property(channel, prop, recursive=True, dry_run=args.dry_run):
                removed += 1
            else:
                failures += 1
            continue

        if current is not None and current == value:
            unchanged += 1
            continue

        if write_value(channel, prop, ptype, value, args.dry_run):
            restored += 1
        else:
            failures += 1

    print(
        f"xfconf restore: {restored} restored, {removed} removed, "
        f"{unchanged} unchanged, {failures} failed"
    )
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
