#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""Check paper/sources.csv against the citations in paper/sections and the held files,
and that the notes of the input table name every source by its key.

Usage: scripts/check_sources.py [source_dir], where source_dir defaults to
/var/lib/windship/literature_pdfs. Prints each problem and exits 1 if there are any.
"""
import csv
import hashlib
import re
import sys
from pathlib import Path

PAPER = Path(__file__).resolve().parent.parent / "paper"
SOURCE_DIR = Path("/var/lib/windship/literature_pdfs")
STATUSES = {"read_in_full", "own", "partial", "abstract_only", "held_unread", "missing"}
CITABLE = {"read_in_full", "own"}
NEEDS_FILE = {"read_in_full", "held_unread"}
CITE = re.compile(r"\\[A-Za-z]*cite[A-Za-z]*\*?(?:\[[^\]]*\])*\{([^}]*)\}")
COMMENT = re.compile(r"(?<!\\)%.*")
NOTE_TABLES = ("input_tables.tex",)
SPACE = re.compile(r"(?:\s|~|\\textasciitilde\{\})+")
YEAR = r"(?<!\{)(?:1[89]|20)\d\d[a-z]?\b"
NOT_A_MONTH = r"(?!(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\b)"
FREE_TEXT_SOURCE = re.compile(
    rf"\b{NOT_A_MONTH}[A-Z][\w-]+(?: et al\.?| (?:and|\\&) [A-Z][\w-]+)?,? \(?{YEAR}\)?"
    rf"|\b{YEAR}(?: [\w-]+){{0,2}} (?:datasheet|data sheet|brochure|catalogue|press release"
    r"|product guide|project guide)\b"
)


def cited_keys(sections):
    """The keys cited in the .tex files of `sections`, ignoring LaTeX comments."""
    keys = set()
    for tex in sections.glob("*.tex"):
        text = COMMENT.sub("", tex.read_text(encoding="utf-8"))
        for group in CITE.findall(text):
            keys.update(key.strip() for key in group.split(",") if key.strip())
    return keys


def free_text_sources(sections):
    """A problem for each source the note tables in `sections` name in words, not by key,
    where a year in braces, as in `IMO {2020}`, is marked as no source."""
    found = []
    for name in NOTE_TABLES:
        table = sections / name
        if not table.is_file():
            found.append(f"{name}: no such note table in {sections}")
            continue
        text = CITE.sub("", COMMENT.sub("", table.read_text(encoding="utf-8")))
        text = SPACE.sub(" ", text)
        found += [f"{name}: names a source without its key, or a year in braces is no "
                  f"source: {match.group()!r}"
                  for match in FREE_TEXT_SOURCE.finditer(text)]
    return found


def row_problems(row, source_dir):
    """What is wrong with one row of the index, checking a held file against its hash."""
    key, name, status = row["key"], row["file"], row["status"]
    if status not in STATUSES:
        return [f"{key}: unknown status {status!r}"]
    if not name:
        return [f"{key}: status {status} names no file"] if status in NEEDS_FILE else []
    if status == "missing":
        return [f"{key}: status missing but names {name}"]
    path = source_dir / name
    if not path.is_file():
        return [f"{key}: {name} is not in {source_dir}"]
    if hashlib.sha256(path.read_bytes()).hexdigest() != row["sha256"]:
        return [f"{key}: {name} does not match its sha256"]
    return []


def index_rows(paper):
    """The rows of the index sources.csv in `paper`."""
    with (paper / "sources.csv").open(newline="", encoding="utf-8") as index:
        return list(csv.DictReader(index))


def citation_problems(rows, sections):
    """A problem for each key with two of the index `rows`, and for each cited in
    `sections` with none or with one not read in full."""
    found = []
    status_of = {}
    for row in rows:
        if row["key"] in status_of:
            found.append(f"{row['key']}: more than one row")
        status_of[row["key"]] = row["status"]
    for key in sorted(cited_keys(sections)):
        if key not in status_of:
            found.append(f"{key}: cited but has no row")
        elif status_of[key] not in CITABLE:
            found.append(f"{key}: cited but {status_of[key]}")
    return found


def problems(paper, source_dir):
    """What is wrong with the index in `paper`, the keys its sections cite and its notes."""
    rows, sections = index_rows(paper), paper / "sections"
    found = [line for row in rows for line in row_problems(row, source_dir)]
    return found + citation_problems(rows, sections) + free_text_sources(sections)


def main():
    source_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else SOURCE_DIR
    if not source_dir.is_dir():
        sys.exit(f"no source directory at {source_dir}")
    found = problems(PAPER, source_dir)
    print("\n".join(found) if found else "sources.csv: all clear")
    sys.exit(1 if found else 0)


if __name__ == "__main__":
    main()
