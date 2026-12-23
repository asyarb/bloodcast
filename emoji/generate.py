#!/usr/bin/env python3
"""Writes src/emoji_table.blood: every emoji and symbol Bloodcast offers, with its name and search words.

    python3 emoji/generate.py FOLDER

FOLDER holds the files listed in SOURCES, from the addresses in README.md. Names of symbols come from the Unicode
Character Database inside Python. Characters this Mac cannot draw are left out, so run it on the macOS version the app
is for.
"""
import ctypes
import hashlib
import json
import pathlib
import re
import sys
import unicodedata
from ctypes import c_bool, c_char_p, c_double, c_long, c_uint16, c_uint32, c_void_p

ROOT = pathlib.Path(__file__).resolve().parent.parent
EMOJI_STYLE = "\ufe0f"
JOINER = "\u200d"
SKIN_TONES = {chr(code) for code in range(0x1F3FB, 0x1F400)}

# The files the table is made from, with their SHA-256. Change these together with README.md.
SOURCES = {
    "emoji-test.txt": "8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a",
    "annotations.json": "6b6b6e0e5f211bc31cf3fa39f385d80dea6cd19ee19bbc6db9071fce3ae5d360",
    "annotationsDerived.json": "7aad034f689cb6553f8d7366bfee8c4ea2818c7776907bc5118aab575223dea3",
}

# Everyday emoji, put first by hand because equally good matches keep the order of the table. Without this, "laugh" would
# bring up three grinning faces before 😂. The rest follow in Unicode's order.
FIRST = ["😊", "😂", "❤️", "👍", "😭", "🙏", "😍", "🎉", "🔥"]

SYMBOL_BLOCKS = [
    (0x2190, 0x21FF),  # arrows
    (0x27F5, 0x27FF),  # long arrows
    (0x2200, 0x22FF),  # mathematical operators
    (0x20A0, 0x20CF),  # currency
    (0x25A0, 0x25FF),  # geometric shapes
    (0x2070, 0x209C),  # superscripts and subscripts
    (0x2150, 0x215E),  # fractions
    (0x0391, 0x03C9),  # Greek
]
SYMBOLS = (
    "–—―‐‑‘’‚“”„‹›«»…•·‣†‡§¶¡¿‽⁂′″‴‰‱№©®™℠ªº¦"
    "¢£¤¥ƒ"
    "±×÷¬°µ¹²³¼½¾⁄⟨⟩⌈⌉⌊⌋ℂℕℙℚℝℤℵℏℓℯℹ℃℉Ω℮ϑϕϖϵ"
    "⌘⌥⇧⌃⎋⏎⌤⌫⌦⌧⇥⇤⇪␣⏏⇞⇟⌨⌥⎇"
    "✓✔✕✖✗✘☐☑☒★☆✦✧✱❤♡♠♣♥♦♤♧♢♩♪♫♬♭♮♯☀☁☂☃☎☮☯☠☢☣♀♂⚠⚡☞☜"
)

# Better names and extra words where Unicode's own say what a character looks like and not what it is for.
RENAMED = {
    "⌘": ("Command key", "cmd place of interest sign looped square"),
    "⌥": ("Option key", "alt opt"),
    "⇧": ("Shift key", "upwards white arrow"),
    "⌃": ("Control key", "ctrl up arrowhead caret"),
    "⎋": ("Escape key", "esc broken circle with northwest arrow"),
    "⏎": ("Return key", "enter symbol newline"),
    "⌤": ("Enter key", "up arrowhead between two horizontal bars"),
    "⌫": ("Delete key", "backspace erase to the left"),
    "⌦": ("Forward delete key", "erase to the right"),
    "⇥": ("Tab key", "rightwards arrow to bar"),
    "⇤": ("Back tab key", "leftwards arrow to bar shift"),
    "⇪": ("Caps lock key", "upwards white arrow from bar"),
    "␣": ("Space key", "open box spacebar"),
    "⏏": ("Eject key", ""),
    "⇞": ("Page up key", "upwards arrow with double stroke"),
    "⇟": ("Page down key", "downwards arrow with double stroke"),
    "⎇": ("Alternative key", "alt"),
}
EXTRA = {
    "–": "minus range", "—": "long", "…": "dots", "•": "dot list", "·": "interpunct", "‐": "dash", "‑": "non breaking",
    "‘": "open curly smart", "’": "close curly smart apostrophe", "“": "open curly smart quotes",
    "”": "close curly smart quotes", "«": "guillemet quotes", "»": "guillemet quotes", "‹": "guillemet", "›": "guillemet",
    "¡": "spanish", "¿": "spanish", "§": "paragraph", "¶": "paragraph", "°": "temperature angle", "′": "feet minutes",
    "″": "inches seconds", "№": "number", "™": "tm trademark", "©": "(c)", "®": "(r) registered trademark",
    "±": "plus or minus", "×": "times multiply", "÷": "divide", "≠": "does not equal unequal", "≈": "approximately about",
    "≤": "at most", "≥": "at least", "√": "sqrt", "∑": "sum sigma", "∏": "pi", "∆": "delta", "∂": "derivative",
    "∈": "in", "∉": "not in", "∀": "all", "∃": "exists", "∅": "null", "¬": "negation", "→": "right", "←": "left",
    "↑": "up", "↓": "down", "↔": "left right", "⇒": "implies right", "⇔": "iff equivalent", "↩": "return undo",
    "✓": "tick done", "✔": "tick done", "✗": "cross wrong", "✘": "cross wrong", "½": "half", "¼": "quarter",
    "²": "squared", "³": "cubed", "µ": "mu micro", "Ω": "omega", "℃": "celsius", "℉": "fahrenheit", "€": "eur",
    "£": "gbp", "¥": "jpy yuan", "₹": "inr", "₽": "rub", "₩": "krw", "₿": "btc", "∞": "forever",
}


class Range(ctypes.Structure):
    _fields_ = [("location", c_long), ("length", c_long)]


class Drawing:
    """Asks CoreText what this Mac can draw."""

    def __init__(self):
        self.cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
        self.ct = ctypes.CDLL("/System/Library/Frameworks/CoreText.framework/CoreText")
        for lib, name, result, args in [
            (self.cf, "CFStringCreateWithCString", c_void_p, [c_void_p, c_char_p, c_uint32]),
            (self.cf, "CFStringGetCString", c_bool, [c_void_p, c_char_p, c_long, c_uint32]),
            (self.cf, "CFDictionaryCreate", c_void_p, [c_void_p, c_void_p, c_void_p, c_long, c_void_p, c_void_p]),
            (self.cf, "CFDictionaryGetValue", c_void_p, [c_void_p, c_void_p]),
            (self.cf, "CFAttributedStringCreate", c_void_p, [c_void_p, c_void_p, c_void_p]),
            (self.cf, "CFArrayGetCount", c_long, [c_void_p]),
            (self.cf, "CFArrayGetValueAtIndex", c_void_p, [c_void_p, c_long]),
            (self.cf, "CFRelease", None, [c_void_p]),
            (self.ct, "CTFontCreateWithName", c_void_p, [c_void_p, c_double, c_void_p]),
            (self.ct, "CTFontCreateUIFontForLanguage", c_void_p, [c_uint32, c_double, c_void_p]),
            (self.ct, "CTFontCopyPostScriptName", c_void_p, [c_void_p]),
            (self.ct, "CTLineCreateWithAttributedString", c_void_p, [c_void_p]),
            (self.ct, "CTLineGetGlyphRuns", c_void_p, [c_void_p]),
            (self.ct, "CTRunGetGlyphCount", c_long, [c_void_p]),
            (self.ct, "CTRunGetGlyphs", None, [c_void_p, Range, c_void_p]),
            (self.ct, "CTRunGetAttributes", c_void_p, [c_void_p]),
        ]:
            fn = getattr(lib, name)
            fn.restype, fn.argtypes = result, args
        self.font_key = c_void_p.in_dll(self.ct, "kCTFontAttributeName")
        self.emoji_font = self.ct.CTFontCreateWithName(self.string("AppleColorEmoji"), 32.0, None)
        self.text_font = self.ct.CTFontCreateUIFontForLanguage(2, 24.0, None)  # the system font

    def string(self, text):
        return self.cf.CFStringCreateWithCString(None, text.encode(), 0x08000100)

    def glyphs(self, text, font):
        """The (font name, glyph) pairs `text` is drawn with."""
        keys, values = (c_void_p * 1)(self.font_key), (c_void_p * 1)(font)
        copy_key = ctypes.addressof(ctypes.c_char.in_dll(self.cf, "kCFTypeDictionaryKeyCallBacks"))
        copy_value = ctypes.addressof(ctypes.c_char.in_dll(self.cf, "kCFTypeDictionaryValueCallBacks"))
        attributes = self.cf.CFDictionaryCreate(None, keys, values, 1, copy_key, copy_value)
        source = self.string(text)
        styled = self.cf.CFAttributedStringCreate(None, source, attributes)
        line = self.ct.CTLineCreateWithAttributedString(styled)
        runs = self.ct.CTLineGetGlyphRuns(line)
        found = []
        for i in range(self.cf.CFArrayGetCount(runs)):
            run = self.cf.CFArrayGetValueAtIndex(runs, i)
            used = self.cf.CFDictionaryGetValue(self.ct.CTRunGetAttributes(run), self.font_key)
            name = self.ct.CTFontCopyPostScriptName(used)
            buffer = ctypes.create_string_buffer(256)
            self.cf.CFStringGetCString(name, buffer, 256, 0x08000100)
            self.cf.CFRelease(name)
            glyphs = (c_uint16 * self.ct.CTRunGetGlyphCount(run))()
            self.ct.CTRunGetGlyphs(run, Range(0, 0), glyphs)
            found += [(buffer.value.decode(), glyph) for glyph in glyphs]
        for made in (line, styled, source, attributes):
            self.cf.CFRelease(made)
        return found

    def as_emoji(self, text):
        """An emoji this Mac does not know falls apart into its joined parts, or is an empty glyph. Couples are drawn as
        two halves, which is still fewer than their parts."""
        found = [g for g in self.glyphs(text, self.emoji_font) if g[1] != 0xFFFF]
        most = max(1, text.count(JOINER))
        return 0 < len(found) <= most and all(name.startswith("AppleColorEmoji") and glyph for name, glyph in found)

    def as_text(self, text):
        found = self.glyphs(text, self.text_font)
        return bool(found) and all(glyph and "LastResort" not in name for name, glyph in found)


def plain(name):
    """Unicode shouts its names. Only Greek needs its capital back."""
    return name.lower().replace("greek", "Greek")


def read(folder, name):
    data = (folder / name).read_bytes()
    if hashlib.sha256(data).hexdigest() != SOURCES[name]:
        sys.exit(f"{name} is not the version listed in SOURCES")
    return data.decode()


def keywords(folder):
    """Unicode's English name and search words for each character, without its emoji style mark."""
    found = {}
    for file, key in [("annotations.json", "annotations"), ("annotationsDerived.json", "annotationsDerived")]:
        for text, entry in json.loads(read(folder, file))[key]["annotations"].items():
            found[text.replace(EMOJI_STYLE, "")] = [*entry.get("default", []), *entry.get("tts", [])]
    return found


def emoji(folder, drawing, known):
    for line in read(folder, "emoji-test.txt").splitlines():
        # Such as: 1F600 ; fully-qualified # 😀 E1.0 grinning face
        if "; fully-qualified" not in line:
            continue
        codes, _, comment = line.partition(";")
        text = "".join(chr(int(code, 16)) for code in codes.split())
        if SKIN_TONES & set(text) or not drawing.as_emoji(text):
            continue
        name = comment.split("#", 1)[1].split(None, 2)[2]
        words = list(known.get(text.replace(EMOJI_STYLE, ""), []))
        if name.startswith("flag: "):
            # People may type a country without its accents, or its code.
            words.append("".join(c for c in unicodedata.normalize("NFD", name) if ord(c) < 128))
            words += ["".join(chr(ord(c) - 0x1F1E6 + ord("a")) for c in text if 0x1F1E6 <= ord(c) <= 0x1F1FF)]
        yield text, name, " ".join(words)


def symbols(drawing, taken, known):
    listed = [chr(code) for first, last in SYMBOL_BLOCKS for code in range(first, last + 1)]
    # The handpicked ones come first, since equally good matches keep the order of the table.
    for char in dict.fromkeys([*SYMBOLS, *listed]):
        if char in taken or unicodedata.category(char) in ("Cn", "Mn") or not drawing.as_text(char):
            continue
        name, words = RENAMED.get(char) or (plain(unicodedata.name(char)), EXTRA.get(char, ""))
        yield char, name, " ".join([words, *known.get(char, [])])


def lines(kind, entries):
    for text, name, words in entries:
        # Each word once, and none that the name already has.
        named = re.split(r"[\s:,]+", name.lower())
        extra = dict.fromkeys(word for word in re.split(r"[\s:,]+", words.lower()) if word and word not in named)
        fields = [kind, text, name[0].upper() + name[1:], " ".join(w for w in extra if not set(w) & set('"\\$'))]
        assert not any(c in field for field in fields for c in '\t\n"\\$'), fields
        yield "\t".join(fields)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = pathlib.Path(sys.argv[1])
    drawing = Drawing()
    known = keywords(folder)
    pictures = list(emoji(folder, drawing, known))
    assert set(FIRST) <= {text for text, *_ in pictures}
    pictures.sort(key=lambda entry: FIRST.index(entry[0]) if entry[0] in FIRST else len(FIRST))
    rows = [*lines("e", pictures), *lines("s", symbols(drawing, {text for text, *_ in pictures}, known))]
    assert len({row.split("\t")[1] for row in rows}) == len(rows), "a character is listed twice"
    text = "\n".join(rows)
    (ROOT / "src" / "emoji_table.blood").write_text(
        f"""/// Every emoji and symbol, made by `emoji/generate.py` from Emoji 18.0, CLDR 49.0.0 and Unicode
/// {unicodedata.unidata_version}. Do not edit.
///
/// Copyright © 1991-2026 Unicode, Inc. Names and keywords are used under the Unicode License v3; see `emoji/README.md`.
namespace bloodcast.emoji

/// One line each: `e` for emoji or `s` for symbol, the character, its name, and more words to find it by, with tabs
/// in between.
const TABLE: str = \"\"\"
{text}
\"\"\"
"""
    )
    count = sum(row[0] == "e" for row in rows)
    print(f"{count} emoji and {len(rows) - count} symbols, {len(text.encode())} bytes")


if __name__ == "__main__":
    main()
