#!/usr/bin/env python3
"""Import an xfconf per-channel XML file back into a running xfconf daemon.

Copying XML files into ~/.config/xfce4/xfconf/ while xfconfd is running does
not work: the daemon keeps the channel in memory and overwrites the file on
its next save.  Instead we translate the XML into xfconf-query calls.

    xfconf-import.py --file xfce4-panel.xml [--channel xfce4-panel]
                     [--reset] [--dry-run]

--reset empties the channel recursively first, so the result matches the
imported file exactly (that is what a *restore* means).

XML type attributes understood: empty, string, int, uint, double, bool,
float, char, uchar, int16, uint16, int64, uint64 and array (with typed
<value> children).
"""

from __future__ import annotations

import argparse
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SCALARS = {
    "empty": "string",  # cannot be created directly; parents are implicit
    "string": "string",
    "int": "int",
    "uint": "uint",
    "double": "double",
    "bool": "bool",
    "float": "double",
    "char": "char",
    "uchar": "uchar",
    "int16": "int",
    "uint16": "uint",
    "int64": "int64",
    "uint64": "uint64",
}


def run(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


def collect(node: ET.Element, prefix: str, out: list[tuple[str, str, list[str]]]) -> None:
    """Flatten an xfconf property tree into (path, type, values) records."""
    for prop in node.findall("property"):
        name = prop.get("name")
        ptype = (prop.get("type") or "string").lower()
        if not name:
            continue
        path = f"{prefix.rstrip('/')}/{name}"
        value = prop.get("value", "")
        if ptype == "array":
            values = [v.get("value", "") for v in prop.findall("value")]
            item_type = "string"
            first = prop.find("value")
            if first is not None and first.get("type"):
                item_type = first.get("type").lower()
            out.append((path, f"{SCALARS.get(item_type, 'string')}[]", values))
        elif ptype == "empty":
            # container only — its children carry the real values
            out.append((path, "empty", []))
        else:
            out.append((path, SCALARS.get(ptype, "string"), [value]))
        collect(prop, path, out)


def set_property(channel: str, path: str, ptype: str, values: list[str], dry_run: bool) -> bool:
    """Write one property through xfconf-query.

    Arrays use ``-a`` (*--force-array*): it creates a real array even for a
    single element.  There is no ``-f`` option in xfconf-query -- using it made
    every array import fail with "Unknown option -f".  The type is repeated for
    every value, because xfconf-query matches types to values by position:
    ``-a -t string -s one -t string -s two``.

    An empty array is skipped (there is no value that could carry a type);
    ``xfconf-restore.py``/``uninstall.sh`` reset such a property instead.
    """
    if ptype == "empty":
        return True  # created implicitly by its children
    if ptype.endswith("[]"):
        base = ptype[:-2]
        if not values:
            print(f"  skipped: {channel}{path} (empty array, nothing to write)", file=sys.stderr)
            return True
        cmd = ["xfconf-query", "-c", channel, "-p", path, "-a"]
        for v in values:
            cmd += ["-t", base, "-s", v]
    elif ptype == "bool":
        value = values[0] if values else "false"
        cmd = ["xfconf-query", "-c", channel, "-p", path, "-t", "bool", "-s",
               "true" if value.strip().lower() in ("true", "1") else "false"]
    else:
        cmd = ["xfconf-query", "-c", channel, "-p", path, "-t", ptype, "-s", values[0] if values else ""]
    cmd.append("-n")
    if dry_run:
        print("  [dry-run] " + " ".join(cmd))
        return True
    result = run(cmd)
    if result.returncode != 0:
        result = run([c for c in cmd if c != "-n"])
    if result.returncode != 0:
        detail = result.stderr.strip() or result.stdout.strip() or "no output"
        print(f"  failed: {channel}{path} ({ptype}): {detail}", file=sys.stderr)
        print(f"  command: xfconf-query {' '.join(cmd)}", file=sys.stderr)
        return False
    return True


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Import an xfconf channel XML file.")
    parser.add_argument("--file", required=True, help="per-channel XML file")
    parser.add_argument("--channel", help="channel name (default: from the XML)")
    parser.add_argument("--reset", action="store_true", help="reset the channel first")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)

    xml_path = Path(args.file)
    if not xml_path.is_file():
        print(f"file not found: {xml_path}", file=sys.stderr)
        return 1

    try:
        root = ET.parse(xml_path).getroot()
    except ET.ParseError as exc:
        print(f"cannot parse {xml_path}: {exc}", file=sys.stderr)
        return 1

    channel = args.channel or root.get("channel") or root.get("name") or ""
    if not channel:
        stem = xml_path.name
        if stem.startswith("xfce-perchannel-xml-"):
            stem = stem[len("xfce-perchannel-xml-") :]
        channel = stem[:-4] if stem.endswith(".xml") else stem
    print(f"importing {xml_path.name} -> channel '{channel}'")

    records: list[tuple[str, str, list[str]]] = []
    collect(root, "", records)
    print(f"  {len(records)} properties found")

    if args.reset:
        cmd = ["xfconf-query", "-c", channel, "-p", "/", "-r", "-R"]
        if args.dry_run:
            print("  [dry-run] " + " ".join(cmd))
        else:
            run(cmd)

    failures = 0
    applied = 0
    for path, ptype, values in records:
        if set_property(channel, path, ptype, values, args.dry_run):
            applied += 1
        else:
            failures += 1

    print(f"  {applied} properties written, {failures} failed")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
