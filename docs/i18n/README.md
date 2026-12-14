# Metal 4 stubs — multilingual edition / 多言語版 / 다국어판 / mehrsprachige Ausgabe / édition multilingue / edición multilingüe

Primary edition (Chinese): [`../metal4-unimplemented.md`](../metal4-unimplemented.md). Every other edition mirrors the Chinese text section for section, table for table, conclusion for conclusion; code blocks, identifiers, file paths, line numbers and measured console output stay verbatim in all languages.

| Edition | File | Status |
| --- | --- | --- |
| 中文（主） | [`../metal4-unimplemented.md`](../metal4-unimplemented.md) | complete, 796 lines / 98.2 KB, reviewed 2026-12-14 |
| English | [`metal4-unimplemented.en.md`](metal4-unimplemented.en.md) | complete — 559 lines / 105,936 B, all 8 chapters and 8.1–8.16 |
| 日本語 | [`metal4-unimplemented.ja.md`](metal4-unimplemented.ja.md) | complete — 513 lines / 115,070 B, all 8 chapters and 8.1–8.16 |
| 한국어 | [`metal4-unimplemented.ko.md`](metal4-unimplemented.ko.md) | complete — 514 lines / 109,883 B, all 8 chapters and 8.1–8.16, full prose |
| Deutsch | [`metal4-unimplemented.de.md`](metal4-unimplemented.de.md) | complete — 230 lines / 49,246 B, all 8 chapters, all 8.1–8.16, every table row and every probe output; prose condensed, no content dropped |
| Français | [`metal4-unimplemented.fr.md`](metal4-unimplemented.fr.md) | complete — 230 lines / 50,225 B, same coverage, condensed prose |
| Español | [`metal4-unimplemented.es.md`](metal4-unimplemented.es.md) | complete — 230 lines / 48,833 B, same coverage, condensed prose |

Status is recorded honestly: an edition is `complete` only when its file exists in this directory and carries every chapter, every section of 8.1–8.16, every table (row by row) and every measured output of the Chinese edition. Chinese, English, Japanese and Korean are full-prose translations; German, French and Spanish keep every section, table row and probe output but compress the connective prose (the three are ~50 KB instead of ~110 KB). Nothing is left half-written in the tree.

## Conventions / 統一ルール / 통일 규칙 / Konventionen / Conventions / Convenciones

- Section numbering matches the Chinese edition (`一`…`八`, `8.1`…`8.16`); in translations the numerals are written in the local form but the order and titles are identical.
- `RGFX_UNSUPPORTED`, selector names, file names, `RGFX_CMD_*` constants, VUIDs and probe output are never translated.
- Where the Chinese edition carries a dated review note (for example "2026-12-14 复核"), each translation keeps the same note and the same evidence.
- If a translation and the Chinese edition ever diverge, the Chinese edition wins; the divergence is a bug and should be fixed in the translation.
