# Emoji and symbols

`generate.py` writes `emoji_table.blood`, the table built into the app: 1,647 emoji and 758 symbols. Run it again after
a macOS or Python update, with only the Python standard library:

```bash
python3 emoji/generate.py
```

## Sources

| What | Source | Version |
|---|---|---|
| Names of characters | Unicode Character Database, in Python's `unicodedata` | 16.0.0 (Python 3.14.7) |
| Names of countries | Time zone database, `/usr/share/zoneinfo/iso3166.tab` in macOS, public domain | the copy in macOS 27.0 |
| Better names and extra words for some characters | Written by hand in `generate.py` | |

The names are © Unicode, Inc., used under the [Unicode License v3](UNICODE-LICENSE.txt). Nothing is copied from Apple:
the generator only asks CoreText, a public framework, whether this Mac can draw each character, and leaves out those it
cannot.

## What is left out

- **Skin tones and hair.** Each emoji is listed once, in its standard yellow form.
- **Emoji made of several joined ones**, such as families and most professions, and the flags of England, Scotland and
  Wales. Python has no names for them.
- **Emoji newer than Unicode 16.**

Flags of countries are listed, and found by country name, two-letter code or `flag`.

## Still to add: Unicode's keywords

Unicode's own search keywords (`party` for 🎉) are not on this Mac and need a download: `emoji-test.txt`, which also
lists the joined emoji, and the English annotations of CLDR. To add them, change `emoji()` in `generate.py` to read
those files. It yields each emoji, its name and its keywords; the table and the app stay the same.
