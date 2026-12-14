# Metal 4 stubs — multilingual edition / 多言語版 / 다국어판 / mehrsprachige Ausgabe / édition multilingue / edición multilingüe

Primary edition (Chinese): [`../metal4-unimplemented.md`](../metal4-unimplemented.md). Every other edition mirrors the Chinese text section for section, table for table, conclusion for conclusion; code blocks, identifiers, file paths, line numbers and measured console output stay verbatim in all languages.

| Edition | File | Status |
| --- | --- | --- |
| 中文（主） | [`../metal4-unimplemented.md`](../metal4-unimplemented.md) | complete, 796 lines / 98.2 KB, reviewed 2026-12-14 |
| English | [`metal4-unimplemented.en.md`](metal4-unimplemented.en.md) | complete — 559 lines / 105,936 B, all 8 chapters and 8.1–8.16, full prose |
| 日本語 | [`metal4-unimplemented.ja.md`](metal4-unimplemented.ja.md) | complete — 513 lines / 115,070 B, all 8 chapters and 8.1–8.16, full prose |
| 한국어 | [`metal4-unimplemented.ko.md`](metal4-unimplemented.ko.md) | complete — 514 lines / 109,883 B, all 8 chapters and 8.1–8.16, full prose |
| Deutsch | [`metal4-unimplemented.de.md`](metal4-unimplemented.de.md) | complete — 515 lines / 114,615 B, all 8 chapters and 8.1–8.16, every table row and every probe output, full prose |
| Français | [`metal4-unimplemented.fr.md`](metal4-unimplemented.fr.md) | complete — 515 lines / 116,493 B, same coverage, full prose |
| Español | [`metal4-unimplemented.es.md`](metal4-unimplemented.es.md) | complete — 515 lines / 112,648 B, same coverage, full prose |

**Per-edition scope notice**: every edition carries a language-matched disclaimer right below its introduction, stating that all implementation judgements, probe output, performance figures and conclusions were measured only on the author's single self-built configuration (Windows host + x86_64 macOS guest under QEMU + reims-vgpu, guest GPU `AMD - GeForce RTX 5060 Ti`) and are not guaranteed to work or to match on any other machine, GPU, driver version, host or guest platform.

Status is recorded honestly: an edition is `complete` only when its file exists in this directory and carries every chapter, every section of 8.1–8.16, every table (row by row) and every measured output of the Chinese edition. All seven editions are now full-prose translations of the same size class as the Chinese original (~500–590 lines, ~100–125 KB each); none is a condensed summary any more. Nothing is left half-written in the tree.

## Conventions / 統一ルール / 통일 규칙 / Konventionen / Conventions / Convenciones

- Section numbering matches the Chinese edition (`一`…`八`, `8.1`…`8.16`); in translations the numerals are written in the local form but the order and titles are identical.
- `RGFX_UNSUPPORTED`, selector names, file names, `RGFX_CMD_*` constants, VUIDs and probe output are never translated.
- Where the Chinese edition carries a dated review note (for example "2026-12-14 复核"), each translation keeps the same note and the same evidence.
- If a translation and the Chinese edition ever diverge, the Chinese edition wins; the divergence is a bug and should be fixed in the translation.
