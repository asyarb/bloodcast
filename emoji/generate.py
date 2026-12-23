#!/usr/bin/env python3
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

SOURCES = {
    "emoji-test.txt": "8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a",
    "annotations.json": "6b6b6e0e5f211bc31cf3fa39f385d80dea6cd19ee19bbc6db9071fce3ae5d360",
    "annotationsDerived.json": "7aad034f689cb6553f8d7366bfee8c4ea2818c7776907bc5118aab575223dea3",
}

EVERYDAY_EMOJI_THAT_WIN_TIES = ["😊", "😂", "❤️", "👍", "😭", "🙏", "😍", "🎉", "🔥"]

SYMBOL_BLOCKS = {
    "arrows": (0x2190, 0x21FF),
    "long arrows": (0x27F5, 0x27FF),
    "mathematical operators": (0x2200, 0x22FF),
    "currency": (0x20A0, 0x20CF),
    "geometric shapes": (0x25A0, 0x25FF),
    "superscripts and subscripts": (0x2070, 0x209C),
    "fractions": (0x2150, 0x215E),
    "Greek": (0x0391, 0x03C9),
}
HANDPICKED_SYMBOLS_THAT_WIN_TIES = (
    "–—―‐‑‘’‚“”„‹›«»…•·‣†‡§¶¡¿‽⁂′″‴‰‱№©®™℠ªº¦"
    "¢£¤¥ƒ"
    "±×÷¬°µ¹²³¼½¾⁄⟨⟩⌈⌉⌊⌋ℂℕℙℚℝℤℵℏℓℯℹ℃℉Ω℮ϑϕϖϵ"
    "⌘⌥⇧⌃⎋⏎⌤⌫⌦⌧⇥⇤⇪␣⏏⇞⇟⌨⌥⎇"
    "✓✔✕✖✗✘☐☑☒★☆✦✧✱❤♡♠♣♥♦♤♧♢♩♪♫♬♭♮♯☀☁☂☃☎☮☯☠☢☣♀♂⚠⚡☞☜"
)

NAMED_FOR_THEIR_USE_NOT_THEIR_LOOKS = {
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
WORDS_FOR_THEIR_USE = {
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


SYSTEM_FONT = 2
DELETED_GLYPH = 0xFFFF


class Range(ctypes.Structure):
    _fields_ = [("location", c_long), ("length", c_long)]


class Drawing:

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
        self.text_font = self.ct.CTFontCreateUIFontForLanguage(SYSTEM_FONT, 24.0, None)

    def string(self, text):
        return self.cf.CFStringCreateWithCString(None, text.encode(), 0x08000100)

    def glyphs(self, text, font):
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
        found = [g for g in self.glyphs(text, self.emoji_font) if g[1] != DELETED_GLYPH]
        joined_parts = text.count(JOINER) + 1
        fell_apart = len(found) > 1 and len(found) >= joined_parts
        return bool(found) and not fell_apart and all(name.startswith("AppleColorEmoji") and glyph for name, glyph in found)

    def as_text(self, text):
        found = self.glyphs(text, self.text_font)
        return bool(found) and all(glyph and "LastResort" not in name for name, glyph in found)


def plain(name):
    return name.lower().replace("greek", "Greek")


def read(folder, name):
    data = (folder / name).read_bytes()
    if hashlib.sha256(data).hexdigest() != SOURCES[name]:
        sys.exit(f"{name} is not the version listed in SOURCES")
    return data.decode()


def keywords(folder):
    found = {}
    for file, key in [("annotations.json", "annotations"), ("annotationsDerived.json", "annotationsDerived")]:
        for text, entry in json.loads(read(folder, file))[key]["annotations"].items():
            found[text.replace(EMOJI_STYLE, "")] = [*entry.get("default", []), *entry.get("tts", [])]
    return found


def without_accents(name):
    return "".join(c for c in unicodedata.normalize("NFD", name) if ord(c) < 128)


def country_code(flag):
    return "".join(chr(ord(c) - 0x1F1E6 + ord("a")) for c in flag if 0x1F1E6 <= ord(c) <= 0x1F1FF)


def emoji(folder, drawing, known):
    for line in read(folder, "emoji-test.txt").splitlines():
        if "; fully-qualified" not in line:
            continue
        codes, _, comment = line.partition(";")
        text = "".join(chr(int(code, 16)) for code in codes.split())
        if SKIN_TONES & set(text) or not drawing.as_emoji(text):
            continue
        name = comment.split("#", 1)[1].split(None, 2)[2]
        words = list(known.get(text.replace(EMOJI_STYLE, ""), []))
        if name.startswith("flag: "):
            words += [without_accents(name), country_code(text)]
        yield text, name, " ".join(words)


def symbols(drawing, taken, known):
    listed = [chr(code) for first, last in SYMBOL_BLOCKS.values() for code in range(first, last + 1)]
    for char in dict.fromkeys([*HANDPICKED_SYMBOLS_THAT_WIN_TIES, *listed]):
        if char in taken or unicodedata.category(char) in ("Cn", "Mn") or not drawing.as_text(char):
            continue
        name, words = NAMED_FOR_THEIR_USE_NOT_THEIR_LOOKS.get(char) or (plain(unicodedata.name(char)), WORDS_FOR_THEIR_USE.get(char, ""))
        yield char, name, " ".join([words, *known.get(char, [])])


def lines(kind, entries):
    for text, name, words in entries:
        named = re.split(r"[\s:,]+", name.lower())
        extra = dict.fromkeys(word for word in re.split(r"[\s:,]+", words.lower()) if word and word not in named)
        fields = [kind, text, name[0].upper() + name[1:], " ".join(w for w in extra if not set(w) & set('"\\$'))]
        assert not any(c in field for field in fields for c in '\t\n"\\$'), fields
        yield "\t".join(fields)


def main():
    if len(sys.argv) != 2:
        sys.exit(f"usage: python3 emoji/generate.py <folder with {', '.join(SOURCES)}>")
    folder = pathlib.Path(sys.argv[1])
    drawing = Drawing()
    known = keywords(folder)
    pictures = list(emoji(folder, drawing, known))
    everyday = EVERYDAY_EMOJI_THAT_WIN_TIES
    assert set(everyday) <= {text for text, *_ in pictures}
    pictures.sort(key=lambda entry: everyday.index(entry[0]) if entry[0] in everyday else len(everyday))
    rows = [*lines("e", pictures), *lines("s", symbols(drawing, {text for text, *_ in pictures}, known))]
    assert len({row.split("\t")[1] for row in rows}) == len(rows), "a character is listed twice"
    text = "\n".join(rows)
    (ROOT / "src" / "emoji_table.blood").write_text(
        f"""// Copyright © 1991-2026 Unicode, Inc. Unicode License v3: emoji/UNICODE-LICENSE.txt
namespace bloodcast.emoji

const GENERATED_KIND_TEXT_NAME_WORDS: str = \"\"\"
{text}
\"\"\"
"""
    )
    count = sum(row[0] == "e" for row in rows)
    print(f"{count} emoji and {len(rows) - count} symbols, {len(text.encode())} bytes")


if __name__ == "__main__":
    main()
