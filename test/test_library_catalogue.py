# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""Tests of scripts/library_catalogue.py. Run: python3 test/test_library_catalogue.py"""
import sys
import tempfile
import unittest
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from check_sources import PAPER, index_rows
from library_catalogue import bibliography, catalogue

BIB = """@article{kite2013,
  title = {Control of {Towing} Kites},
  year = {2013}
}
"""


def row(key, file, title="", topic="towing kites"):
    return {"key": key, "file": file, "status": "held_unread", "title": title,
            "topic": topic}


class LibraryCatalogue(unittest.TestCase):
    def write(self, rows, files, folders=()):
        with tempfile.TemporaryDirectory() as tmp:
            library = Path(tmp)
            for name in files:
                (library / name).write_text("text")
            for name in folders:
                (library / name).mkdir()
                (library / name / "README.md").write_text("What it holds.\nMore.\n")
            return catalogue(rows, bibliography(BIB), library)

    def test_source_stands_under_its_topic_with_title_and_every_file(self):
        text = self.write([row("kite2013", "kite2013.pdf")],
                          ["kite2013.pdf", "kite2013.txt", "kite2013b.pdf"])
        self.assertIn("## Towing kites\n\n- `kite2013`: Control of Towing Kites "
                      "([pdf](kite2013.pdf), [txt](kite2013.txt); held unread)", text)

    def test_source_outside_the_bibliography_uses_its_own_title(self):
        text = self.write([row("plan", "plan.pdf", "A plan", "ships")], ["plan.pdf"])
        self.assertIn("## Ships\n\n- `plan`: A plan ([pdf](plan.pdf)", text)

    def test_file_without_a_record_is_listed(self):
        text = self.write([], ["loose.pdf"])
        self.assertIn("without a record in paper/sources.csv\n\n- [loose.pdf]", text)

    def test_source_that_is_gone_says_so(self):
        self.assertIn("(not held;", self.write([row("kite2013", "kite2013.pdf")], []))

    def test_folder_is_described_by_its_readme(self):
        text = self.write([], [], ["notes"])
        self.assertIn("- [notes](notes/): What it holds.\n", text)

    def test_every_held_source_has_a_title(self):
        titles = bibliography((PAPER / "literature.bib").read_text(encoding="utf-8"))
        unnamed = [source["key"] for source in index_rows(PAPER)
                   if source["file"] and not titles.get(source["key"], source["title"])]
        self.assertEqual(unnamed, [])

    def test_every_source_has_a_topic_shared_with_others(self):
        sources = Counter(source["topic"] for source in index_rows(PAPER))
        self.assertNotIn("", sources)
        self.assertEqual([topic for topic, count in sources.items() if count < 5], [])

    def test_paper_has_one_record(self):
        papers = Counter(source["doi"].lower() for source in index_rows(PAPER))
        del papers[""]
        self.assertEqual([doi for doi, count in papers.items() if count > 1], [])


if __name__ == "__main__":
    unittest.main()
