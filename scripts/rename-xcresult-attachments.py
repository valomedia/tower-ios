#!/usr/bin/env python3
"""Give exported UI checkpoint PNGs their named attachment slugs."""

from __future__ import annotations

import re
import sys
from pathlib import Path

# xcresulttool appends a sequence number and UUID to the suggested attachment name.
GENERATED_SUFFIX = re.compile(
    r"_[0-9]+_[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"
)
EXPORT_ENTRY = re.compile(r'File:\s*(?P<file>[^,\s]+\.png),\s*suggested name:\s*"(?P<name>[^"]+\.png)"')
SLUG = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*\Z")


def rename(directory: Path) -> int:
    """Rename named checkpoints; leave XCTest's automatic failure screenshots intact."""
    log = (directory / "export.log").read_text(encoding="utf-8")
    count = 0
    for match in EXPORT_ENTRY.finditer(log):
        slug = GENERATED_SUFFIX.sub("", Path(match["name"]).stem)
        if not SLUG.fullmatch(slug):
            continue
        source = directory / Path(match["file"]).name
        destination = directory / f"{slug}.png"
        if not source.is_file():
            raise ValueError(f"Missing exported screenshot: {source}")
        if destination.exists():
            raise ValueError(f"Duplicate screenshot name: {destination}")
        source.rename(destination)
        count += 1
    if not count:
        raise ValueError(f"No named checkpoint screenshots found in {directory}")
    print(f"Renamed {count} checkpoint screenshot(s) in {directory}.")
    return count


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: rename-xcresult-attachments.py <screenshots-directory>")
    try:
        rename(Path(sys.argv[1]))
    except (OSError, ValueError) as error:
        raise SystemExit(str(error)) from error
