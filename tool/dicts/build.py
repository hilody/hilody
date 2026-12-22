#!/usr/bin/env python3
"""Builds the on-device dictionary packs and their catalog. See README.md.

    build.py ja --out DIR           the ja-ipadic pack
    build.py zh --out DIR           the zh-jieba pack
    build.py catalog --out DIR --sequence N
    build.py fixture                regenerates the zh test dictionary
"""
import argparse
import csv
import hashlib
import io
import json
import math
import subprocess
import sys
import tarfile
import tempfile
import unicodedata
import urllib.request
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
CACHE = Path.home() / ".cache" / "hilody-dict-sources"
RELEASE = "https://github.com/hilody/hilody/releases/download/dicts-v1/"

_RAW = "https://raw.githubusercontent.com/"
_JIEBA = _RAW + "fxsjy/jieba/67fa2e36e72f69d9134b8a1037b83fbb070b9775/"
_PHRASE = _RAW + "mozillazg/phrase-pinyin-data/99b9fa87503f6598c94dd7c083c170b71675410b/"
_PINYIN = _RAW + "mozillazg/pinyin-data/5294a278fbb187bd8fe966b7e83151e0416f22b3/"
_OPENCC = _RAW + "BYVoid/OpenCC/ec6a0947a51c946bfa3daac25015bf91fba94cf1/"
# name: (url pinned to a commit or a dated archive, SHA-256)
SOURCES = {
    "jieba-dict.txt": (
        _JIEBA + "jieba/dict.txt",
        "7197c3211ddd98962b036cdf40324d1ea2bfaa12bd028e68faa70111a88e12a8",
    ),
    "jieba-LICENSE": (
        _JIEBA + "LICENSE",
        "18ba0984839f85853b29fadaf992f7dba8fd0ca0fbeae34de2b8735222dc7a37",
    ),
    "large_pinyin.txt": (
        _PHRASE + "large_pinyin.txt",
        "6d88cd05ad11fcd4f855eea2a5a9c639a3c2edc3ea754d2ab402ba128dbe3d2b",
    ),
    "phrase-pinyin-data-LICENSE": (
        _PHRASE + "LICENSE",
        "89ac55df747e4776088c3e77531ef61b973a1a59dd8e6a4548a58996da9a4f70",
    ),
    "pinyin.txt": (
        _PINYIN + "pinyin.txt",
        "5242bb4fb1efe352a9eeda8276c00cb6a503560f2c4a579382e9e2691e9846dc",
    ),
    "pinyin-data-LICENSE": (
        _PINYIN + "LICENSE",
        "9c048697be2502a16e8bcb282d5d465a07295b2def0ffb05a269c5d39dbe1586",
    ),
    "TSCharacters.txt": (
        _OPENCC + "data/dictionary/TSCharacters.txt",
        "9ff46a7d30e5765375eb13d33f2b03a34d298913caf2b120380679f33ae1642d",
    ),
    "TSPhrases.txt": (
        _OPENCC + "data/dictionary/TSPhrases.txt",
        "1b1e60a3d50492bc088bcd4372152570b5f0ccbe2ded0b66c90b6b8eeb5f849f",
    ),
    "TWVariantsRevPhrases.txt": (
        _OPENCC + "data/dictionary/TWVariantsRevPhrases.txt",
        "222cb0ad3088bedf95ebafb7e21ac15a8290c0b591731d654499a2db7308e536",
    ),
    "OpenCC-LICENSE": (
        _OPENCC + "LICENSE",
        "b534e465949558eec2597b04f5092b5e161236a68dfbfd04d547592ac3964308",
    ),
    "mecab-ipadic-2.7.0-20250920.tar.gz": (
        "https://lindera.dev/mecab-ipadic-2.7.0-20250920.tar.gz",
        "a7ba9f645ffe7094e56ae1c4a81d100df8fbb1e28bbe1792622e9728e162db3d",
    ),
}


class BuildError(Exception):
    pass


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def fetch(name, url, want, cache):
    """The cached or downloaded source file, only if its SHA-256 is `want`."""
    cache = cache.resolve()
    if cache.is_relative_to(REPO):
        raise BuildError(f"the source cache must be outside the repository: {cache}")
    path = cache / name
    if not path.exists():
        cache.mkdir(parents=True, exist_ok=True)
        part = cache / (name + ".part")
        # lindera.dev refuses the default Python-urllib agent.
        request = urllib.request.Request(url, headers={"User-Agent": "dict-builder/1"})
        with urllib.request.urlopen(request, timeout=120) as response:
            part.write_bytes(response.read())
        if sha256(part) != want:
            got = sha256(part)
            part.unlink()
            raise BuildError(f"{name}: SHA-256 is {got}, pinned {want}")
        part.rename(path)
    elif sha256(path) != want:
        raise BuildError(f"{name}: cached file {path} does not match the pinned SHA-256")
    return path


def source(name, cache):
    return fetch(name, *SOURCES[name], cache)


def lines(path):
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                yield line


def nfc(text):
    return unicodedata.normalize("NFC", text)


def char_pinyin(path):
    """pinyin-data: the first (most common) reading of every character."""
    out = {}
    for line in lines(path):
        code, rest = line.split(":", 1)
        first = rest.split("#")[0].strip().split(",")[0]
        out[chr(int(code.strip()[2:], 16))] = nfc(first)
    return out


def phrase_pinyin(path):
    """phrase-pinyin-data. The first entry of a repeated key wins (那些)."""
    out = {}
    for line in lines(path):
        phrase, reading = line.split(":", 1)
        phrase = phrase.strip()
        syllables = nfc(reading.split("#")[0]).split()
        if len(syllables) == len(phrase):
            out.setdefault(phrase, syllables)
    return out


def word_pinyin(word, phrases, chars, longest):
    """The phrase reading, else longest sub-phrases left to right, else None."""
    if word in phrases:
        return phrases[word]
    out, i = [], 0
    while i < len(word):
        for j in range(min(len(word), i + longest), i + 1, -1):
            if word[i:j] in phrases:
                out += phrases[word[i:j]]
                i = j
                break
        else:
            if word[i] not in chars:
                return None
            out.append(chars[word[i]])
            i += 1
    return out


def lexicon(jieba, phrases, chars):
    """lex.csv rows. The pinyin column stays `*` when reading the characters one
    by one already gives the answer."""
    total = sum(freq for _, freq, _ in jieba)
    longest = max(map(len, phrases), default=1)

    def cost(freq):
        return max(-32000, min(32000, round(-1000 * math.log(freq / total))))

    seen = set()
    for word, freq, pos in jieba:
        if any(c in word for c in ',"\r\n'):
            continue
        reading = "*"
        if len(word) == 1:
            reading = chars.get(word, "*")
        else:
            found = word_pinyin(word, phrases, chars, longest)
            if found and all(c in chars for c in word) and found != [chars[c] for c in word]:
                reading = " ".join(found)
        seen.add(word)
        yield [word, 0, 0, cost(max(freq, 1)), pos, reading]
    for char, reading in chars.items():
        if char not in seen and char not in ',"\r\n':
            yield [char, 0, 0, cost(1), "x", reading]


def jieba_entries(path):
    out = []
    for line in lines(path):
        parts = line.split()
        out.append((parts[0], int(parts[1]), parts[2] if len(parts) > 2 else "x"))
    return out


def opencc_table(path, keep_identity):
    """OpenCC: the first candidate. Identity entries of the phrase table protect
    their characters (乾坤)."""
    out = {}
    for line in lines(path):
        key, values = line.split("\t", 1)
        value = values.split()[0]
        if keep_identity or key != value:
            out[key] = value
    return out


# Taiwan writes the particle 着 as 著, so ts_chars maps 著 to 着 and these words
# keep 著 (zhù). The scan is greedy from the left: a phrase starting with 著
# would also take 看著白雲 or 拿著書, so those OpenCC entries are dropped, and a
# suffix word that is common as verb + 著 (夾雜著) is not listed.
ZHU_DROPPED = {"著白", "著書", "著於", "著式", "著志"}
ZHU_EXTRA = (
    "原著 土著 專著 論著 編著 譯著 遺著 拙著 撰著 卓著 彰著 新著 見微知著 彰明較著 著書立說"
).split()
# Longer than a protected word, so the particle wins.
ZHE_OVERRIDES = "著名字 議論著 翻譯著 合著眼 合著雙眼".split()


def zhu_phrases(tw_rev, ts_chars, ts_phrases):
    """Phrase entries around 著, keyed in both scripts. Values are simplified
    here because the engine converts in one pass."""
    def simplified(word):
        return ts_phrases.get(word) or "".join(ts_chars.get(c, c) for c in word)

    words = {k: v for k, v in tw_rev.items() if "著" in k and k not in ZHU_DROPPED}
    words.update((w, w) for w in ZHU_EXTRA)
    words.update((w, w.replace("著", "着")) for w in ZHE_OVERRIDES)
    out = {}
    for key, value in words.items():
        out[key] = out[simplified(key)] = simplified(value)
    return out


def write_csv(path, rows):
    with open(path, "w", encoding="utf-8", newline="") as f:
        csv.writer(f, lineterminator="\n").writerows(rows)


def write_table(path, table):
    path.write_text("".join(f"{k}\t{v}\n" for k, v in table.items()), encoding="utf-8")


def mkdict(source_dir, out_dir):
    subprocess.run(
        ["nice", "-n", "19", "cargo", "run", "--release", "--locked", "-j", "1",
         "--manifest-path", str(REPO / "rust" / "Cargo.toml"),
         "-p", "hilody_text", "--example", "mkdict", "--", str(source_dir), str(out_dir)],
        check=True,
    )


def package(dict_dir, out, dict_id, language, licence):
    """Zips the flat `dict_dir` byte for byte reproducibly and writes the
    catalog entry beside it."""
    out.mkdir(parents=True, exist_ok=True)
    files = sorted(dict_dir.iterdir(), key=lambda p: p.name)
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for path in files:
            info = zipfile.ZipInfo(path.name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, path.read_bytes(), compresslevel=9)
    data = buffer.getvalue()
    digest = hashlib.sha256(data).hexdigest()
    name = f"{dict_id}-{digest[:8]}.zip"
    (out / name).write_bytes(data)
    entry = {
        "id": dict_id,
        "language": language,
        "format_version": json.loads((dict_dir / "metadata.json").read_bytes())["format_version"],
        "url": RELEASE + name,
        "sizeBytes": len(data),
        "unpackedBytes": sum(p.stat().st_size for p in files),
        "sha256": digest,
        "licence": licence,
    }
    (out / f"{dict_id}.json").write_text(json.dumps(entry, indent=2) + "\n", encoding="utf-8")
    print(f"{out / name}\n  sha256 {digest}\n  zip {entry['sizeBytes']} unpacked {entry['unpackedBytes']}")
    return entry


def utf8_notice(notice):
    """COPYING ends in two stray bytes; the app reads the notice as UTF-8."""
    notice = notice.replace(b"\xf7\xf7", b"")
    try:
        notice.decode("utf-8")
    except UnicodeDecodeError as error:
        raise BuildError(f"mecab-ipadic COPYING is not UTF-8: {error}") from None
    return notice


def build_ja(out, cache):
    archive = source("mecab-ipadic-2.7.0-20250920.tar.gz", cache)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        src, built = tmp / "src", tmp / "dict"
        src.mkdir()
        notice = None
        with tarfile.open(archive) as tar:
            for member in tar:
                name = member.name.rsplit("/", 1)[-1]
                if not member.isfile():
                    continue
                if name == "COPYING":
                    notice = tar.extractfile(member).read()
                elif name.endswith((".csv", ".def")):
                    (src / name).write_bytes(tar.extractfile(member).read())
        if notice is None:
            raise BuildError("mecab-ipadic has no COPYING")
        notice = utf8_notice(notice)
        (src / "metadata.json").write_bytes((HERE / "ipadic-metadata.json").read_bytes())
        mkdict(src, built)
        (built / "NOTICE.txt").write_bytes(notice)
        return package(built, out, "ja-ipadic", "ja", "NAIST (mecab-ipadic)")


def zh_data(cache):
    jieba = jieba_entries(source("jieba-dict.txt", cache))
    phrases = phrase_pinyin(source("large_pinyin.txt", cache))
    chars = char_pinyin(source("pinyin.txt", cache))
    ts_chars = opencc_table(source("TSCharacters.txt", cache), False)
    ts_phrases = opencc_table(source("TSPhrases.txt", cache), True)
    # 嗰 would become 𠮶, which has no reading.
    ts_chars = {k: v for k, v in ts_chars.items() if v in chars or k not in chars}
    tw_rev = opencc_table(source("TWVariantsRevPhrases.txt", cache), True)
    ts_phrases.update(zhu_phrases(tw_rev, ts_chars, ts_phrases))
    ts_chars["著"] = "着"
    return jieba, phrases, chars, ts_chars, ts_phrases


LICENCES = {
    "LICENSE-jieba.txt": "jieba-LICENSE",
    "LICENSE-phrase-pinyin-data.txt": "phrase-pinyin-data-LICENSE",
    "LICENSE-pinyin-data.txt": "pinyin-data-LICENSE",
    "LICENSE-OpenCC.txt": "OpenCC-LICENSE",
}


def build_zh(out, cache):
    jieba, phrases, chars, ts_chars, ts_phrases = zh_data(cache)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        src, built = tmp / "src", tmp / "dict"
        src.mkdir()
        for name in ("metadata.json", "matrix.def", "char.def", "unk.def"):
            (src / name).write_bytes((HERE / "zh" / name).read_bytes())
        write_csv(src / "lex.csv", lexicon(jieba, phrases, chars))
        mkdict(src, built)
        write_table(built / "ts_chars.tsv", ts_chars)
        write_table(built / "ts_phrases.tsv", ts_phrases)
        for name, src_name in LICENCES.items():
            (built / name).write_bytes(source(src_name, cache).read_bytes())
        return package(built, out, "zh-jieba", "zh", "MIT AND Apache-2.0")


def catalog_entry(out, dict_id):
    """The entry of a pack whose zip is beside it and still matches."""
    path = out / f"{dict_id}.json"
    if not path.exists():
        raise BuildError(f"no {dict_id} pack in {out}: the catalog needs every pack")
    entry = json.loads(path.read_bytes())
    zipped = out / entry["url"].rsplit("/", 1)[1]
    if not zipped.is_file():
        raise BuildError(f"missing {zipped}")
    if zipped.stat().st_size != entry["sizeBytes"] or sha256(zipped) != entry["sha256"]:
        raise BuildError(f"{zipped} does not match {path}")
    return entry


def build_catalog(out, sequence):
    if sequence <= 0:
        raise BuildError("--sequence must be a positive integer")
    target = out / "dicts.json"
    if target.exists() and json.loads(target.read_bytes())["sequence"] >= sequence:
        raise BuildError(f"--sequence must be above the one in {target}")
    entries = [catalog_entry(out, i) for i in ("ja-ipadic", "zh-jieba")]
    catalog = {"version": 1, "sequence": sequence, "dicts": entries}
    # A signature of the previous bytes must not survive.
    (out / "dicts.json.sig").unlink(missing_ok=True)
    target.write_text(json.dumps(catalog, indent=2) + "\n", encoding="utf-8")
    print(target)


FIXTURE = REPO / "rust" / "crates" / "hilody_text" / "tests"


def build_fixture(cache):
    """The zh dictionary of the Rust tests: only the entries that occur in the
    test sentences, at the costs of the full pack, so they segment the same."""
    jieba, phrases, chars, ts_chars, ts_phrases = zh_data(cache)
    text = "".join((FIXTURE / "fixtures" / n).read_text(encoding="utf-8")
                   for n in ("zh_poly.tsv", "chinese.tsv", "zh_lines.txt"))
    text += "".join(ts_chars.get(c, c) for c in text)
    used_phrases = {k: v for k, v in ts_phrases.items() if k in text}
    text += "".join(used_phrases.values())
    dest = FIXTURE / "jieba"
    dest.mkdir(exist_ok=True)
    write_csv(dest / "lex.csv",
              (row for row in lexicon(jieba, phrases, chars) if row[0] in text))
    write_table(dest / "ts_chars.tsv", {k: v for k, v in ts_chars.items() if k in text})
    write_table(dest / "ts_phrases.tsv", used_phrases)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("command", choices=["ja", "zh", "catalog", "fixture"])
    parser.add_argument("--out", type=Path, help="output directory")
    parser.add_argument("--sequence", type=int, help="catalog release number, higher every release")
    parser.add_argument("--cache", type=Path, default=CACHE, help="downloaded sources")
    args = parser.parse_args(argv)
    if args.command != "fixture" and args.out is None:
        parser.error("--out is required")
    if args.command == "catalog" and args.sequence is None:
        parser.error("--sequence is required")
    try:
        if args.command == "ja":
            build_ja(args.out, args.cache)
        elif args.command == "zh":
            build_zh(args.out, args.cache)
        elif args.command == "catalog":
            build_catalog(args.out, args.sequence)
        else:
            build_fixture(args.cache)
    except (BuildError, OSError) as error:
        sys.exit(f"build.py: {error}")


if __name__ == "__main__":
    main()
