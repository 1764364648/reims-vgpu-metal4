Languages: [中文](results.md) · **English** · [日本語](results.ja.md) · [한국어](results.ko.md) · [Deutsch](results.de.md) · [Español](results.es.md) · [Français](results.fr.md)

# Benchmark details

Public numbers are quoted from **Geekbench 7** only (the reason is at the end of this file, "Why public numbers use Geekbench 7 only").
The Geekbench 6 sections below are kept as the record of that day and are never mixed with GB7.

## Two measurements on this machine

| Round | Date | Conditions | Metal score |
| --- | --- | --- | --- |
| 1 | 2026-12-10 | host under normal daily load | 109,598 |
| 2 | 2026-12-10 | host freshly rebooted, VM only | 133,342 |

Increase: `(133342 - 109598) / 109598 ≈ 21.7%`

## Runtime system information (2nd run)

| Field | Value |
| --- | --- |
| Score type | Geekbench 6.5.0 for macOS AVX2 · Metal Score |
| Operating System | macOS 26.7.3 (Build 25G342) |
| Model | iMac (27-inch Retina Mid 2020) |
| Model ID | iMac20,1 |
| Motherboard | Acidanthera Mac-CFF7D910A743CAAF iMac20,1 |
| Uploaded | December 10 2026 02:20 PM |

## Apple side for comparison (Geekbench 6 Metal)

| Chip | GPU cores | Score | Source |
| --- | --- | --- | --- |
| M5 | 10 | 78,872 / 78,113; Notebookcheck mean 75,932 (range 74,568–77,007) | Geekbench result pages / Notebookcheck |
| M6 | 12 | 94,273 (MacNerd, GB6.7.1); 96,729 (Geekbench library, GB6.5.0) | macnerd.xyz / browser.geekbench.com |
| M5 Pro | 20 | 135,924 (official mean); 137,187 (Notebookcheck) | Geekbench / Notebookcheck |
| M5 Max | 32 | 193,938–195,085 | Geekbench result pages |
| M5 Max | 40 | 222,275 / 219,787 | Geekbench result pages |

## Numbers that must not be mixed in

- **Geekbench 7**: M6 GPU Metal 80,624 / 89,613; M5 Pro 137,117; M6 OpenCL 57,560. Different version, cannot share a table with GB6.
- **OpenCL vs Metal**: on native Windows the 5060 Ti scores GB6 OpenCL 146,658 / 165,722 / 162,519 (16 GB mean about 148,626, 8 GB mean about 141,028). Same card, different API — order-of-magnitude reference only.
- The Vulkan 140,147 / OpenCL 146,234 from the launch-day media clip are equally not directly comparable.

## Known gaps

- The full hardware/GPU subscores of the 2nd run have not been transcribed item by item.
- No CPU subscore was run (Geekbench CPU and Metal are two independent pipelines).

## Geekbench 7 Metal (2026-12-11)

Same guest (Windows host + WHPX, macOS 26.7.3 25G342 / iMac20,1, 8 GB, 6 vCPU, 2560×1440), same build, `-M q35,sata=off,pic=off`:

| Conditions | Metal score |
| --- | --- |
| baseline (original launch parameters) | 109,846 |
| baseline + `REIMS_MAC_SINGLE_ROUND=1` | 111,130 / 110,372 / 110,107 |
| baseline + same, repeated | 108,852 |
| `pic=off` | 110,309 / 111,043 / 111,029 / 111,201 / 111,420 / 111,486 (mean 111,081) |
| `pic=off` + 8 vCPU | 111,504 / 109,912 |

All samples on the same code land between 108,852 and 111,504, a noise band of about ±1.1%.

Apple side for comparison (Geekbench 7 Metal): M5 Pro 20 cores 141,336; MBP16 (18 cores) 138,052; MBP14 (15 cores) 125,833; M6 80,624; M4 10 cores 54,630; M5 Max 235,302. In GB7, 100,000 is roughly a native RTX 4060.

Runtime data inside the benchmark window (used to locate the bottleneck): the GPU is busy only 10–11%, `presents` 3.7–7.1/s, not a single `waits ≥ 5 ms`, guest vCPU 39–64%, our own code only 4–14%. The score is therefore limited by the macOS Metal stack inside the guest (PSO/shader compilation and command encoding), not by host-side exit, interrupt or present paths.

## The four numbers from the end of that day

Same build, same launch parameters, from morning to night:

| Conditions | Metal score | Note |
| --- | --- | --- |
| baseline (`-M q35,sata=off,pic=off`, 6 vCPU, `REIMS_MAC_SINGLE_ROUND=1`) | 113,939 | the working baseline of that day |
| final configuration (same) | 114,914 | highest value before tuning stopped |
| same build, no core pinning | **117,956** | highest ever on this machine |
| whole process pinned to 0x555 | 101,215 | 14.2% below unpinned; mask restored to 4095 |

The last row is counter-evidence, not an optimisation: pinning all of QEMU to 0x555 drops the score by 14.2%,
which says core pinning is a net loss on this machine. 117,956 was measured **unpinned**;
pinning stays in the table only as a control experiment.

## Why public numbers use Geekbench 7 only

The day before, Geekbench 6.5.0 was run twice: 109,598 with the host under daily load,
133,342 after a reboot with only the VM running. Between the two there was **no code change at all**;
the whole 21.7% gap came from the host's state at the time. A reader cannot reproduce that,
so quoting it as a release result would make the conclusion depend on my machine's luck that day.

Geekbench 7 is a different animal: on the same build and the same parameters, samples of the
same code land between 108,852 and 111,504, a noise band of about ±1.1%, reproducible; the same day's
closing samples 113,939 / 114,914 / 117,956 were also measured on that build. So only GB7 is reported here,
and the two GB6 numbers stay in the text with the explicit note that they cannot share a table with GB7.
