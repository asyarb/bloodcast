# Emoji and symbols

`generate.py` writes `src/emoji_table.blood`, the table built into the app: 1,914 emoji and 758 symbols, with their names
and the words they are found by. It needs only the Python standard library.

## Sources

| File | Version | Size | SHA-256 |
|---|---|---|---|
| [`emoji-test.txt`](https://www.unicode.org/Public/18.0.0/emoji/emoji-test.txt): the emoji and their names | Emoji 18.0, 2026-04-30 | 671,655 | `8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a` |
| [`annotations.json`](https://raw.githubusercontent.com/unicode-org/cldr-json/49.0.0/cldr-json/cldr-annotations-full/annotations/en/annotations.json): English keywords | CLDR 49.0.0 | 440,667 | `6b6b6e0e5f211bc31cf3fa39f385d80dea6cd19ee19bbc6db9071fce3ae5d360` |
| [`annotationsDerived.json`](https://raw.githubusercontent.com/unicode-org/cldr-json/49.0.0/cldr-json/cldr-annotations-derived-full/annotationsDerived/en/annotations.json): the same for joined emoji and flags | CLDR 49.0.0 | 785,793 | `7aad034f689cb6553f8d7366bfee8c4ea2818c7776907bc5118aab575223dea3` |
| [`CLDR-LICENSE.txt`](https://raw.githubusercontent.com/unicode-org/cldr-json/49.0.0/LICENSE): the licence of the two above, kept here | CLDR 49.0.0 | 2,033 | `220ba0e1c43b99530d2d5bdb892a99dca0989414f51ab695ecd90163eaa1ec3b` |

Names of symbols come from the Unicode Character Database in Python's `unicodedata`: Unicode 16.0.0, in Python 3.14.7.
Better names and extra words for some symbols, and the few everyday emoji that come first, were chosen by hand in
`generate.py`.

The data is © Unicode, Inc., used under the Unicode License v3: [notice for the emoji list and the character
database](UNICODE-LICENSE.txt), [notice for CLDR](CLDR-LICENSE.txt). Nothing is copied from Apple: the generator only
asks CoreText, a public framework, whether this Mac can draw each character, and leaves out those it cannot.

## Writing the table again

Do this after a macOS update that adds emoji. The first three files are not kept here. Save them in an empty folder under
the names above (the third is called `annotations.json` at its address), then:

```bash
python3 -I emoji/generate.py FOLDER
```

It stops if a file is not the version above. For a newer version, change the checksums in `generate.py` and this page.
With the same files, Python and macOS it writes the same table.

## What is left out

- **Skin tones.** Each emoji is listed once, in its standard yellow form.
- **Emoji this macOS cannot draw.** In macOS 27.0 those are the ones new in Emoji 18.

Flags of countries are listed, and found by country name, two-letter code or `flag`.
