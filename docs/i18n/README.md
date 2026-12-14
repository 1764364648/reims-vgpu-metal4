# Metal 4 stubs — multilingual edition / 多言語版 / 다국어판 / mehrsprachige Ausgabe / édition multilingue / edición multilingüe

Primary edition (Chinese): [`../metal4-unimplemented.md`](../metal4-unimplemented.md). Every other edition mirrors the Chinese text section for section, table for table, conclusion for conclusion; code blocks, identifiers, file paths, line numbers and measured console output stay verbatim in all languages.

| Edition | File | Status |
| --- | --- | --- |
| 中文（主） | [`../metal4-unimplemented.md`](../metal4-unimplemented.md) | complete, reviewed 2026-12-14 |
| English | [`metal4-unimplemented.en.md`](metal4-unimplemented.en.md) | complete (751-line equivalent, all 8 chapters and 8.1–8.16) |
| 日本語 | [`metal4-unimplemented.ja.md`](metal4-unimplemented.ja.md) | complete (751 lines, all 8 chapters and 8.1–8.16) |
| 한국어 | [`metal4-unimplemented.ko.md`](metal4-unimplemented.ko.md) | in progress — file not yet in the tree |
| Deutsch | [`metal4-unimplemented.de.md`](metal4-unimplemented.de.md) | in progress — file not yet in the tree |
| Français | [`metal4-unimplemented.fr.md`](metal4-unimplemented.fr.md) | in progress — file not yet in the tree |
| Español | [`metal4-unimplemented.es.md`](metal4-unimplemented.es.md) | in progress — file not yet in the tree |

Status is recorded honestly: only an edition whose file exists in this directory and carries every section of the Chinese edition is marked `complete`. The remaining editions are translated on the same template — same numbering, same tables row by row, same probe output — and are added one file at a time so that nothing is left half-written in the tree.

## Conventions / 統一ルール / 통일 규칙 / Konventionen / Conventions / Convenciones

- Section numbering matches the Chinese edition (`一`…`八`, `8.1`…`8.16`); in translations the numerals are written in the local form but the order and titles are identical.
- `RGFX_UNSUPPORTED`, selector names, file names, `RGFX_CMD_*` constants, VUIDs and probe output are never translated.
- Where the Chinese edition carries a dated review note (for example "2026-12-14 复核"), each translation keeps the same note and the same evidence.
- If a translation and the Chinese edition ever diverge, the Chinese edition wins; the divergence is a bug and should be fixed in the translation.
