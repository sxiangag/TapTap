"""Compile an ECDICT CSV into the read-only, bundled TapTap dictionary."""
import argparse
import csv
import os
import re
from pathlib import Path
import sqlite3
import tempfile


def compile_lexicon(sources, destination):
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        db_path = Path(tmp) / "words.sqlite"
        db = sqlite3.connect(db_path)
        try:
            db.executescript("""
                PRAGMA journal_mode=OFF;
                PRAGMA synchronous=OFF;
                PRAGMA cache_size=-65536;
                CREATE TABLE words (
                    word TEXT PRIMARY KEY COLLATE NOCASE,
                    phonetic TEXT NOT NULL, meaning TEXT NOT NULL,
                    lemma TEXT NOT NULL
                ) WITHOUT ROWID;
            """)
            for index, source in enumerate(sources):
                with source.open(encoding="utf-8-sig", newline="") as stream:
                    rows = csv.DictReader(stream)
                    required = {"word", "phonetic", "translation", "exchange"}
                    if not required.issubset(rows.fieldnames or []):
                        raise ValueError("Expected ECDICT CSV header")
                    for i, row in enumerate(rows, 2):
                        if None in row or row["exchange"] is None:
                            raise ValueError(f"Malformed CSV record {i}")
                        word = row["word"].strip()
                        if not word or (index and not re.fullmatch(r"[A-Za-z]+(?:[-'][A-Za-z]+)*", word)):
                            continue
                        lemma = next((p[2:].split("/")[0] for p in row["exchange"].split("/") if p.startswith("0:")), "")
                        meaning = row["translation"].replace(r"\n", "\n").strip()
                        db.execute("INSERT OR IGNORE INTO words VALUES (?,?,?,?)",
                                   (word, row["phonetic"].strip(), meaning, lemma))
            db.commit()
            count = db.execute("SELECT COUNT(*) FROM words").fetchone()[0]
            if not count:
                raise ValueError("Empty dictionary")
            db.execute("VACUUM")
            if db.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
                raise ValueError("Invalid dictionary")
        finally:
            db.close()
        os.replace(db_path, destination)
        print(f"Imported {count:,} indexed entries into {destination}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("sources", type=Path, nargs="+")
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    compile_lexicon(args.sources, args.destination)
