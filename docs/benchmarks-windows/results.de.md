Languages: [中文](results.md) · [English](results.en.md) · [日本語](results.ja.md) · [한국어](results.ko.md) · **Deutsch** · [Español](results.es.md) · [Français](results.fr.md)

# Benchmark-Details

Für öffentliche Zahlen wird ausschließlich **Geekbench 7** verwendet (Begründung am Ende dieser Datei, „Warum öffentliche Zahlen nur Geekbench 7 verwenden").
Die Geekbench-6-Abschnitte unten bleiben als Aufzeichnung jenes Tages erhalten und werden nie mit GB7 vermischt.

## Zwei Messungen auf dieser Maschine

| Runde | Datum | Bedingungen | Metal-Punktzahl |
| --- | --- | --- | --- |
| 1 | 2026-12-10 | Host unter normaler Alltagslast | 109.598 |
| 2 | 2026-12-10 | Host frisch neu gestartet, nur die VM | 133.342 |

Zuwachs: `(133342 - 109598) / 109598 ≈ 21.7%`

## Systeminformationen zur Laufzeit (2. Lauf)

| Feld | Wert |
| --- | --- |
| Punktzahltyp | Geekbench 6.5.0 for macOS AVX2 · Metal Score |
| Operating System | macOS 26.7.3 (Build 25G342) |
| Model | iMac (27-inch Retina Mid 2020) |
| Model ID | iMac20,1 |
| Motherboard | Acidanthera Mac-CFF7D910A743CAAF iMac20,1 |
| Hochgeladen | December 10 2026 02:20 PM |

## Apple-Seite zum Vergleich (Geekbench 6 Metal)

| Chip | GPU-Kerne | Punktzahl | Quelle |
| --- | --- | --- | --- |
| M5 | 10 | 78.872 / 78.113; Notebookcheck-Mittel 75.932 (Bereich 74.568–77.007) | Geekbench-Ergebnisseiten / Notebookcheck |
| M6 | 12 | 94.273 (MacNerd, GB6.7.1); 96.729 (Geekbench-Bibliothek, GB6.5.0) | macnerd.xyz / browser.geekbench.com |
| M5 Pro | 20 | 135.924 (offizieller Mittelwert); 137.187 (Notebookcheck) | Geekbench / Notebookcheck |
| M5 Max | 32 | 193.938–195.085 | Geekbench-Ergebnisseiten |
| M5 Max | 40 | 222.275 / 219.787 | Geekbench-Ergebnisseiten |

## Zahlen, die nicht vermischt werden dürfen

- **Geekbench 7**: M6 GPU Metal 80.624 / 89.613; M5 Pro 137.117; M6 OpenCL 57.560. Andere Version, darf nicht mit GB6 in eine Tabelle.
- **OpenCL vs. Metal**: unter nativem Windows erreicht die 5060 Ti in GB6 OpenCL 146.658 / 165.722 / 162.519 (16-GB-Mittel etwa 148.626, 8-GB-Mittel etwa 141.028). Gleiche Karte, andere API — nur als Größenordnungsreferenz.
- Die Vulkan 140.147 / OpenCL 146.234 aus dem Medienbericht am Launch-Tag sind ebenso wenig direkt vergleichbar.

## Bekannte Lücken

- Die vollständigen Hardware-/GPU-Unterpunkte des 2. Laufs sind noch nicht Punkt für Punkt abgeschrieben.
- Es wurde kein reiner CPU-Lauf gemacht (Geekbench CPU und Metal sind zwei unabhängige Pipelines).

## Geekbench 7 Metal (2026-12-11)

Gleicher Gast (Windows-Host + WHPX, macOS 26.7.3 25G342 / iMac20,1, 8 GB, 6 vCPU, 2560×1440), gleicher Build, `-M q35,sata=off,pic=off`:

| Bedingungen | Metal-Punktzahl |
| --- | --- |
| Basislinie (ursprüngliche Startparameter) | 109.846 |
| Basislinie + `REIMS_MAC_SINGLE_ROUND=1` | 111.130 / 110.372 / 110.107 |
| Basislinie + dasselbe, wiederholt | 108.852 |
| `pic=off` | 110.309 / 111.043 / 111.029 / 111.201 / 111.420 / 111.486 (Mittel 111.081) |
| `pic=off` + 8 vCPU | 111.504 / 109.912 |

Alle Stichproben desselben Codes liegen zwischen 108.852 und 111.504, eine Rauschbreite von etwa ±1,1 %.

Apple-Seite zum Vergleich (Geekbench 7 Metal): M5 Pro 20 Kerne 141.336; MBP16 (18 Kerne) 138.052; MBP14 (15 Kerne) 125.833; M6 80.624; M4 10 Kerne 54.630; M5 Max 235.302. In GB7 entspricht 100.000 ungefähr einer nativen RTX 4060.

Laufzeitdaten innerhalb des Benchmark-Fensters (zur Bottleneck-Bestimmung): Die GPU ist nur 10–11 % beschäftigt, `presents` 3,7–7,1/s, kein einziger `waits ≥ 5 ms`, Gast-vCPU 39–64 %, unser eigener Code nur 4–14 %. Die Punktzahl wird also vom macOS-Metal-Stack im Gast begrenzt (PSO-/Shader-Kompilierung und Kommando-Encoding), nicht von Exit-, Interrupt- oder Present-Pfaden des Hosts.

## Die vier Zahlen vom Tagesabschluss

Gleicher Build, gleiche Startparameter, von morgens bis abends:

| Bedingungen | Metal-Punktzahl | Anmerkung |
| --- | --- | --- |
| Basislinie (`-M q35,sata=off,pic=off`, 6 vCPU, `REIMS_MAC_SINGLE_ROUND=1`) | 113.939 | die Arbeitsbasislinie jenes Tages |
| Endzustand der Konfiguration (gleich) | 114.914 | höchster Wert, als das Tuning aufhörte |
| gleicher Build, kein Core-Pinning | **117.956** | Höchstwert dieser Maschine |
| gesamter Prozess auf 0x555 gepinnt | 101.215 | 14,2 % unter ungepinnt; Maske auf 4095 zurückgesetzt |

Die letzte Zeile ist Gegenbeweis, kein Optimierungspunkt: Pinnt man ganz QEMU auf 0x555, fällt die Punktzahl um 14,2 %,
was heißt: Core-Pinning ist auf dieser Maschine ein Nettoverlust. 117.956 wurde **ungepinnt** gemessen,
das Pinning bleibt nur als Kontrollexperiment in der Tabelle.

## Warum öffentliche Zahlen nur Geekbench 7 verwenden

Am Tag davor wurde Geekbench 6.5.0 zweimal gefahren: 109.598 bei Alltagslast auf dem Host,
133.342 nach einem Neustart mit ausschließlich laufender VM. Dazwischen gab es **überhaupt keine Codeänderung**;
die ganzen 21,7 % Unterschied kamen vom Zustand des Hosts zu jenem Zeitpunkt. Das kann ein Leser nicht reproduzieren,
also würde eine Veröffentlichung als Release-Ergebnis die Schlussfolgerung vom Tagesglück meiner Maschine abhängig machen.

Geekbench 7 ist eine andere Sache: bei gleichem Build und gleichen Parametern liegen die Stichproben
desselben Codes zwischen 108.852 und 111.504, eine Rauschbreite von etwa ±1,1 %, reproduzierbar; die Schlussstichproben
jenes Tages 113.939 / 114.914 / 117.956 wurden ebenfalls auf diesem Build gemessen. Deshalb wird hier nur GB7 berichtet,
und die beiden GB6-Zahlen bleiben im Text, mit dem ausdrücklichen Hinweis, dass sie nicht mit GB7 in eine Tabelle dürfen.
