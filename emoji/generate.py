#!/usr/bin/env python3
"""Writes emoji_table.blood: every emoji and symbol Bloodcast offers, with its name and search words.

Run it again after a macOS update, which may add emoji:

    python3 emoji/generate.py

Names come from the Unicode Character Database inside Python, country names from the time zone database in macOS.
Characters this Mac cannot draw are left out, so run it on the macOS version the app is for. See README.md.
"""
import ctypes
import pathlib
import unicodedata
from ctypes import c_bool, c_char_p, c_double, c_long, c_uint16, c_uint32, c_void_p

ROOT = pathlib.Path(__file__).resolve().parent.parent
COUNTRIES = pathlib.Path("/usr/share/zoneinfo/iso3166.tab")
EMOJI_STYLE = "\ufe0f"

# Blocks that hold emoji, in the order they are listed: faces first, as people expect.
EMOJI_BLOCKS = [
    (0x1F600, 0x1F64F), (0x1F900, 0x1F9FF), (0x1FA70, 0x1FAFF), (0x1F300, 0x1F5FF), (0x1F680, 0x1F6FF),
    (0x1F7E0, 0x1F7FF), (0x2600, 0x27BF), (0x2B00, 0x2BFF), (0x2300, 0x24FF), (0x25A0, 0x25FF), (0x2190, 0x21FF),
    (0x2900, 0x297F), (0x1F000, 0x1F2FF), (0x3000, 0x33FF), (0x2000, 0x218F), (0xA9, 0xAE),
]
# Parts of other emoji rather than emoji: the letters of flags, skin tones and hair.
EMOJI_PARTS = {*range(0x1F1E6, 0x1F200), *range(0x1F3FB, 0x1F400), *range(0x1F9B0, 0x1F9B4)}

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
    "❤️": "red love",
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
        """An emoji this Mac does not know falls apart into several glyphs, or an empty one."""
        found = [g for g in self.glyphs(text, self.emoji_font) if g[1] != 0xFFFF]
        return len(found) == 1 and found[0][0].startswith("AppleColorEmoji") and found[0][1] != 0

    def as_text(self, text):
        found = self.glyphs(text, self.text_font)
        return bool(found) and all(glyph and "LastResort" not in name for name, glyph in found)


def plain(name):
    """Unicode shouts its names. Only Greek needs its capital back."""
    return name.lower().replace("greek", "Greek")


def emoji(drawing):
    for first, last in EMOJI_BLOCKS:
        for code in range(first, last + 1):
            char = chr(code)
            if code in EMOJI_PARTS or unicodedata.category(char)[0] not in "SPL":
                continue
            # Wide characters are emoji by themselves; others are drawn as text unless told otherwise.
            by_itself = unicodedata.east_asian_width(char) == "W" and char not in "〰〽㊗㊙🈂🈷"
            text = char if by_itself else char + EMOJI_STYLE
            if drawing.as_emoji(text):
                yield text, plain(unicodedata.name(char)), EXTRA.get(text, "")
    for digit in "0123456789*#":
        yield digit + EMOJI_STYLE + "\u20e3", f"keycap {digit}", plain(unicodedata.name(digit)).replace("digit ", "")
    countries = [line.split("\t") for line in COUNTRIES.read_text().splitlines() if line and line[0] != "#"]
    for code, name in countries + [["EU", "European Union"], ["UN", "United Nations"]]:
        flag = "".join(chr(0x1F1E6 + ord(letter) - ord("A")) for letter in code)
        if drawing.as_emoji(flag):
            unaccented = "".join(c for c in unicodedata.normalize("NFD", name) if ord(c) < 128)
            yield flag, f"flag: {name}", code.lower() if name == unaccented else f"{code.lower()} {unaccented}"


def symbols(drawing, taken):
    listed = [chr(code) for first, last in SYMBOL_BLOCKS for code in range(first, last + 1)]
    # The handpicked ones come first, since equally good matches keep the order of the table.
    for char in dict.fromkeys([*SYMBOLS, *listed]):
        if char in taken or unicodedata.category(char) in ("Cn", "Mn") or not drawing.as_text(char):
            continue
        if char in RENAMED:
            yield char, *RENAMED[char]
        else:
            yield char, plain(unicodedata.name(char)), EXTRA.get(char, "")


def lines(kind, entries):
    for text, name, words in entries:
        fields = [kind, text, name[0].upper() + name[1:], words.lower()]
        assert not any(c in field for field in fields for c in '\t\n"\\$'), fields
        yield "\t".join(fields)


def main():
    drawing = Drawing()
    pictures = list(emoji(drawing))
    rows = [*lines("e", pictures), *lines("s", symbols(drawing, {text for text, *_ in pictures}))]
    assert len({row.split("\t")[1] for row in rows}) == len(rows), "a character is listed twice"
    text = "\n".join(rows)
    (ROOT / "emoji_table.blood").write_text(
        f"""/// Every emoji and symbol, made by `emoji/generate.py` from Unicode {unicodedata.unidata_version}. Do not edit.
///
/// Copyright © 1991-2024 Unicode, Inc. The names are used under the Unicode License v3; see `emoji/README.md`.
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
