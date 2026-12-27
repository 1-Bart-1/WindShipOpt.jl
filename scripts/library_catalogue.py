#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""Write CATALOGUE.md into the research library: every held source by topic, with its
title, its files and whether it was read, then the folders and the files without a record.

Usage: scripts/library_catalogue.py [source_dir], where source_dir defaults to the library
scripts/check_sources.py checks.
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

from check_sources import PAPER, SOURCE_DIR, index_rows

CATALOGUE = "CATALOGUE.md"
HEADER = """# Research library

Written by `scripts/library_catalogue.py` in WindShipOpt.jl. Rerun it after a change.
A file whose record has not merged into main yet may stand at the end, without a record."""
ENTRY = re.compile(r"^@\w+\{([^,\s]+),(.*?)^\}", re.MULTILINE | re.DOTALL)
TITLE = re.compile(r"^\s*title\s*=\s*\{(.*?)\},?\s*$", re.MULTILINE | re.DOTALL)


def bibliography(text):
    """The title of each key in the BibTeX `text`."""
    titles = {}
    for entry in ENTRY.finditer(text):
        title = TITLE.search(entry.group(2))
        if title:
            titles[entry.group(1)] = " ".join(re.sub(r"[{}]", "", title.group(1)).split())
    return titles


def catalogue(rows, titles, source_dir):
    """The catalogue of `source_dir` as markdown, from the index `rows` and the
    bibliography's `titles`; a row's own title serves a key without an entry."""
    names = {path.name for path in source_dir.iterdir()
             if path.is_file() and path.name != CATALOGUE}
    topics, recorded = defaultdict(list), set()
    for row in rows:
        if not row["file"]:
            continue
        stem = Path(row["file"]).stem
        files = sorted(name for name in names if name.startswith(stem + "."))
        recorded.update(files)
        links = ", ".join(f"[{name.removeprefix(stem + '.')}]({name})" for name in files)
        topics[row["topic"]].append(
            f"- `{row['key']}`: {titles.get(row['key'], row['title'])}"
            f" ({links or 'not held'}; {row['status'].replace('_', ' ')})")
    sections = [f"## {topic[0].upper() + topic[1:]}\n\n" + "\n".join(sorted(topics[topic]))
                for topic in sorted(topics, key=str.lower)]
    folders = [f"- [{path.name}]({path.name}/): {summary(path)}"
               for path in sorted(source_dir.iterdir())
               if path.is_dir() and not path.name.startswith(".")]
    if folders:
        sections.append("## Folders\n\n" + "\n".join(folders))
    if names - recorded:
        sections.append("## Files without a record in paper/sources.csv\n\n" + "\n".join(
            f"- [{name}]({name})" for name in sorted(names - recorded)))
    return "\n\n".join([HEADER] + sections) + "\n"


def summary(folder):
    """The first line of the README.md in `folder`, which says what the folder holds."""
    readme = folder / "README.md"
    return readme.read_text(encoding="utf-8").splitlines()[0] if readme.is_file() else ""


def main():
    source_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else SOURCE_DIR
    titles = bibliography((PAPER / "literature.bib").read_text(encoding="utf-8"))
    text = catalogue(index_rows(PAPER), titles, source_dir)
    (source_dir / CATALOGUE).write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
