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

Written by `scripts/library_catalogue.py` in WindShipOpt.jl. Rerun it after a change."""
HEADING = re.compile(r"^% -{4,} (.+)$", re.MULTILINE)
ENTRY = re.compile(r"^@\w+\{([^,\s]+),(.*?)^\}", re.MULTILINE | re.DOTALL)
TITLE = re.compile(r"^\s*title\s*=\s*\{(.*?)\},?\s*$", re.MULTILINE | re.DOTALL)


def bibliography(text):
    """The (title, topic) of each key in the BibTeX `text`, where the topic is the comment
    heading the entry stands under."""
    headings = [(match.start(), match.group(1)) for match in HEADING.finditer(text)]
    entries = {}
    for entry in ENTRY.finditer(text):
        title = TITLE.search(entry.group(2))
        topics = [topic for start, topic in headings if start < entry.start()]
        words = re.sub(r"[{}]", "", title.group(1)).split() if title else []
        entries[entry.group(1)] = (" ".join(words), topics[-1] if topics else "")
    return entries


def catalogue(rows, entries, source_dir):
    """The catalogue of `source_dir` as markdown, from the index `rows` and the
    bibliography `entries`; a row's own title and topic serve a key without an entry."""
    unrecorded = {path.name for path in source_dir.iterdir()
                  if path.is_file() and path.name != CATALOGUE}
    topics, recorded = defaultdict(list), set()
    for row in rows:
        if not row["file"]:
            continue
        stem = Path(row["file"]).stem
        files = sorted(name for name in unrecorded if name.startswith(stem + "."))
        recorded.update(files)
        title, topic = entries.get(row["key"], (row.get("title"), row.get("topic")))
        links = ", ".join(f"[{name.removeprefix(stem + '.')}]({name})" for name in files)
        topics[topic or "other"].append(
            f"- `{row['key']}`: {title or 'no title'} ({links or 'not held'};"
            f" {row['status'].replace('_', ' ')})")
    sections = [f"## {topic[0].upper() + topic[1:]}\n\n" + "\n".join(sorted(lines))
                for topic, lines in sorted(topics.items())]
    folders = [f"- [{path.name}]({path.name}/): {summary(path)}"
               for path in sorted(source_dir.iterdir())
               if path.is_dir() and not path.name.startswith(".")]
    if folders:
        sections.append("## Folders\n\n" + "\n".join(folders))
    if unrecorded - recorded:
        sections.append("## Files without a record in paper/sources.csv\n\n" + "\n".join(
            f"- [{name}]({name})" for name in sorted(unrecorded - recorded)))
    return "\n\n".join([HEADER] + sections) + "\n"


def summary(folder):
    """The first line of the README.md in `folder`, which says what the folder holds."""
    readme = folder / "README.md"
    return readme.read_text(encoding="utf-8").splitlines()[0] if readme.is_file() else ""


def main():
    source_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else SOURCE_DIR
    entries = bibliography((PAPER / "literature.bib").read_text(encoding="utf-8"))
    text = catalogue(index_rows(PAPER), entries, source_dir)
    (source_dir / CATALOGUE).write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
