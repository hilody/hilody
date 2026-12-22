#!/usr/bin/env python3
"""python3 tool/dicts/test_build.py (no network, no cargo, temporary keys)."""
import contextlib
import hashlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build  # noqa: E402


def quiet(function, *args):
    with contextlib.redirect_stdout(io.StringIO()):
        return function(*args)


class BuildTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.dir = Path(self.temporary.name)
        self.addCleanup(self.temporary.cleanup)

    def write(self, name, text):
        path = self.dir / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def test_first_phrase_entry_wins(self):
        table = self.write("p.txt", "# c\n那些: nà xiē\n那些: nèi xiē\n坏: huài huài\n")
        self.assertEqual(build.phrase_pinyin(table), {"那些": ["nà", "xiē"]})

    def test_first_character_reading(self):
        table = self.write("c.txt", "U+884C: xíng,háng  # 行\n")
        self.assertEqual(build.char_pinyin(table), {"行": "xíng"})

    def test_opencc_first_candidate_and_protected_phrases(self):
        table = self.write("t.txt", "# c\n乾\t干 乾\n么\t么\n")
        self.assertEqual(build.opencc_table(table, False), {"乾": "干"})
        self.assertEqual(build.opencc_table(table, True), {"乾": "干", "么": "么"})

    def test_lexicon(self):
        chars = {"银": "yín", "行": "xíng", "长": "cháng", "那": "nà", "些": "xiē"}
        phrases = {"银行": ["yín", "háng"], "行长": ["háng", "zhǎng"], "那些": ["nà", "xiē"]}
        jieba = [("银行行长", 3, "n"), ("那些", 5, "r"), ("行", 2, "v")]
        rows = {row[0]: row for row in build.lexicon(jieba, phrases, chars)}
        # Sub-phrases, left to right, for a word the phrase table lacks.
        self.assertEqual(rows["银行行长"][5], "yín háng háng zhǎng")
        # Same as reading character by character: not stored.
        self.assertEqual(rows["那些"][5], "*")
        self.assertEqual(rows["行"][3:], [1609, "v", "xíng"])
        # A character jieba does not list, at the cost of frequency 1.
        self.assertEqual(rows["银"][3:], [2303, "x", "yín"])

    def test_source_must_match_its_hash(self):
        origin = self.write("origin", "data")
        good = hashlib.sha256(b"data").hexdigest()
        cache = self.dir / "cache"
        with self.assertRaisesRegex(build.BuildError, "SHA-256"):
            build.fetch("a", origin.as_uri(), "0" * 64, cache)
        self.assertEqual(list(cache.iterdir()), [])
        self.assertEqual(build.fetch("a", origin.as_uri(), good, cache).read_bytes(), b"data")
        (cache / "a").write_text("changed")
        with self.assertRaisesRegex(build.BuildError, "does not match"):
            build.fetch("a", origin.as_uri(), good, cache)

    def test_sources_stay_outside_the_repository(self):
        with self.assertRaisesRegex(build.BuildError, "outside"):
            build.fetch("a", "file:///nowhere", "0" * 64, build.REPO / "cache")

    def test_every_source_is_pinned(self):
        for name, (url, digest) in build.SOURCES.items():
            self.assertRegex(digest, r"^[0-9a-f]{64}$", name)
            self.assertRegex(url, r"/[0-9a-f]{40}/|-\d{8}\.tar\.gz$", name)

    def pack(self, out, mtime):
        for name, text in {"metadata.json": '{"format_version": 3}', "b": "bb" * 100}.items():
            path = self.write(f"dict{mtime}/{name}", text)
            path.touch()
            import os
            os.utime(path, (mtime, mtime))
        return quiet(build.package, self.dir / f"dict{mtime}", out, "zh-jieba", "zh", "MIT")

    def test_package_is_reproducible_and_installable(self):
        first = self.pack(self.dir / "one", 10**9)
        second = self.pack(self.dir / "two", 2 * 10**9)
        self.assertEqual(first, second)
        data = (self.dir / "one" / first["url"].rsplit("/", 1)[1]).read_bytes()
        self.assertEqual(data, (self.dir / "two" / first["url"].rsplit("/", 1)[1]).read_bytes())
        self.assertEqual(first["sha256"], hashlib.sha256(data).hexdigest())
        self.assertEqual(first["sizeBytes"], len(data))
        self.assertEqual(first["unpackedBytes"], 221)
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            self.assertEqual(archive.namelist(), ["b", "metadata.json"])
            for info in archive.infolist():
                self.assertEqual(info.external_attr >> 16, 0o100644)
                self.assertEqual(info.date_time, (1980, 1, 1, 0, 0, 0))

    def test_catalog(self):
        out = self.dir / "out"
        entry = self.pack(out, 10**9)
        for bad in (0, -1):
            with self.assertRaisesRegex(build.BuildError, "positive"):
                build.build_catalog(out, bad)
        (out / "dicts.json.sig").write_text("old")
        quiet(build.build_catalog, out, 7)
        self.assertFalse((out / "dicts.json.sig").exists())
        catalog = json.loads((out / "dicts.json").read_bytes())
        self.assertEqual(catalog, {"version": 1, "sequence": 7, "dicts": [entry]})
        self.assertEqual(
            list(entry),
            ["id", "language", "format_version", "url", "sizeBytes", "unpackedBytes",
             "sha256", "licence"],
        )
        self.assertRegex(
            entry["url"],
            r"^https://github\.com/hilody/hilody/releases/download/dicts-v1/zh-jieba-[0-9a-f]{8}\.zip$",
        )
        with self.assertRaisesRegex(build.BuildError, "above"):
            build.build_catalog(out, 7)
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
            build.main(["catalog", "--out", str(out)])

    def test_sign_writes_a_raw_ed25519_signature(self):
        def openssl(*args):
            return subprocess.run(["openssl", *args], check=True, capture_output=True)

        def sign(key, file):
            return subprocess.run(
                [str(build.HERE / "sign.sh"), str(key), str(file)], capture_output=True
            )

        key, public = self.dir / "key.pem", self.dir / "public.pem"
        openssl("genpkey", "-algorithm", "ed25519", "-out", str(key))
        openssl("pkey", "-in", str(key), "-pubout", "-out", str(public))
        catalog = self.write("dicts.json", '{"version": 1}\n')
        signature = self.dir / "dicts.json.sig"
        self.assertEqual(sign(key, catalog).returncode, 0)
        self.assertEqual(len(signature.read_bytes()), 64)
        openssl("pkeyutl", "-verify", "-rawin", "-pubin", "-inkey", str(public),
                "-in", str(catalog), "-sigfile", str(signature))
        signature.unlink()
        rsa = self.dir / "rsa.pem"
        openssl("genpkey", "-algorithm", "rsa", "-out", str(rsa))
        self.assertNotEqual(sign(rsa, catalog).returncode, 0)
        self.assertEqual(sorted(p.name for p in self.dir.glob("dicts.json*")), ["dicts.json"])


if __name__ == "__main__":
    unittest.main()
