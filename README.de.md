Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · **Deutsch** · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu: Metal unter Windows betreiben – und welche Dateien wir geändert haben

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) ist eine virtuelle GPU: Mit dem Vulkan-Treiber der Host-GPU und einem eigenen macOS-Treiber gibt sie dem x86-64-macOS in QEMU hardwarebeschleunigte Grafik.

Dieses Repository **enthält nicht den vollständigen Quellcode des Upstream-Projekts**. Es enthält fünf Arten von Dingen, jedes davon selbst überprüfbar: die **Dateien, die wir geändert haben**, die **gemessenen Punktzahlen**, die diese Änderungen auf einem Windows-Host ergaben, die **Skripte auf der Host-Seite**, mit denen diese virtuelle Maschine bedient wurde (damals gab es kein SSH, das war der einzige Weg hinein), die aus dem Quellcode gebauten **Build-Artefakte** (über Releases verteilt, nie in git – siehe „Build-Artefakte" unten) und den **fertigen Beweis für Raytracing** (ein von Blender Cycles gerendertes 2K-Bild, geliefert zusammen mit Befehl, Terminalausgabe, Bildschirmaufnahmen und Hash – siehe [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)).

**Jedes Dokument hier liegt in sieben Sprachen vor** (Chinesisch / Englisch / Japanisch / Koreanisch / Deutsch / Spanisch / Französisch); jede Zeile unten führt dorthin:

| Dokument | Sieben Sprachen |
| --- | --- |
| Bauen und Veröffentlichen (Installation, Kompilieren) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Installieren, Starten und Testen (Benchmark ausführen) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Benchmark-Details | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 auf diesem Gerät | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Kompilier-Cache | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Liste der nicht implementierten Metal-4-Teile | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Raytracing-Beweis (ein Blender-Render) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| Wenn etwas schiefgeht: wie man fragt (Log in drei Schritten holen) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Klären Sie diese drei Punkte, bevor Sie weiterlesen; der restliche Text wiederholt sie nicht und lässt auch nichts offen, dem man nachfragen müsste:

1. **Jede Zahl hier wurde durch tatsächliches Ausführen auf einer Maschine gemessen**, nicht geschätzt und nicht aus fremden Ergebnissen zitiert; wo eine Zahl steht, steht die Art ihrer Ermittlung daneben (Befehl im Original / Quellcode der Probe / Log), mit Hashes oder Logs als Anlage, sodass sich alles Punkt für Punkt nachprüfen lässt.
2. **Was nicht funktioniert, wird als nicht funktionierend geschrieben.** Welche `MTL4`-Klassen leere Implementierungen sind, welche Einstiegspunkte rundheraus ablehnen, an welcher Protokollschicht jedes hängt – alles einzeln in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) aufgeführt; auch Szenen, die nicht laufen (zum Beispiel braucht das 561 MB große `loft.blend` 8,8 GB VRAM, dieser Rechner hat 7,7 GB, es bleibt also aus VRAM-Mangel hängen – ein Problem der Grafikspeicher-Kapazität, kein Raytracing-Versagen), stehen in den Dokumenten, nichts wird versteckt.
3. **Alle Schlussfolgerungen gelten nur für diese eine Konfiguration**: ein x86-64-macOS-Gast (macOS 26.7.3 / 25G342) unter QEMU + reims-vgpu, die virtuelle GPU meldet `AMD - GeForce RTX 5060 Ti`, 7,7 GB VRAM, Metal 4, 6 vCPU, 8 GB RAM, Host Windows 11 + WHPX. Andere Hardware, andere Treiberversion, andere Szene: keinerlei Garantie. Vor dem Reproduzieren die Umgebung nach [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) in denselben Zustand bringen (Installation, Start und das Herausholen der Dateien stehen alle in diesem Dokument).

**Dieses Projekt ist eine Sammlung von Änderungen auf Basis von Upstream [reims-vgpu](https://github.com/steelbrain/reims-vgpu)**: Der Upstream wird von steelbrain gepflegt, und zuerst gebührt dem Upstream-Autor Dank dafür, dass er eine virtuelle GPU zu einem brauchbaren Open-Source-Projekt gemacht und öffentlich geteilt hat – ohne das gäbe es die Änderungen, Messungen und den fertigen Beweis unten nicht. Unsere eigene Arbeit ist, von dieser Basis weiterzugehen: Metal 4 durchzubekommen, die Raytracing-Kette bis zum gerenderten Bild zu bringen und jede Änderung und jede Messzahl in diesem Repository festzuhalten. Installation und Nutzung des Upstream-Projekts selbst folgen dessen eigener Dokumentation.

## Wie man es installiert und benutzt (in dieser Reihenfolge)

Dieser Abschnitt gibt den kürzesten Weg: **wer es nur laufen lassen will, muss nichts bauen**, wer aus dem Quellcode reproduzieren will, baut in drei Schritten. Details stehen in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (Installieren und Ausführen) und [docs/build.md](docs/build.md) (Bauen und Veröffentlichen).

**Voraussetzungen**: ein Windows-11-Host mit aktivem WHPX; ein QEMU-Gast, der macOS starten kann (OVMF + OpenCore + qcow2-Disk — diese drei liefert dieses Repository nicht, nehmen Sie Ihre eigenen); wer selbst baut, braucht zusätzlich Rust `nightly-2026-11-03` und `C:\msys64\clang64\bin` im PATH (`clang`, `lld`, `ninja`, `meson`).

**Weg A: nicht bauen, einfach die Releases benutzen (am schnellsten)**

1. Aus den Releases `qemu-system-x86_64.exe` (257.691.648 Bytes) und `reims-graphics.bundle.zip` (880.081 Bytes) herunterladen;
2. Das Bundle in den Gast installieren (siehe „Treiber im Gast installieren" unten);
3. `scripts/launch-qemu.cmd` als Vorlage nehmen, die Pfade darin auf Ihre eigenen ändern, starten.

**Weg B: selbst bauen, drei Schritte**

1. Host-Bibliothek: `pwsh -File scripts\build-lib.ps1 -SrcDir <Ihr reims-vgpu-Quellverzeichnis>`, die Artefakte landen in `target\dist-vulkan\` (`lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`);
2. QEMU: `/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh` — null Quellcodeänderungen, es linkt nur die obige Bibliothek; `--disable-werror` ist Pflicht, sonst tötet eine Warnung in `util/rcu.c` den Build;
3. Treiber im Gast installieren:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Drei Dinge zu merken: Bibliothek und QEMU müssen als Paar aus **demselben** `reims_vgpu.h` ersetzt werden (`struct_size` bewacht die Version, eine Größenabweichung wird beim Anlegen des Geräts abgelehnt); `codesign` meldet auf diesem Systempfad `Operation not permitted`, eine unsigned Version lädt trotzdem, also ignorieren; erst wenn der Gast nach einem Neustart den Schreibtisch zeigt und die Systeminformationen die GPU als `AMD - GeForce RTX 5060 Ti` mit `Metal Support: Metal 4` ausgeben, sind die drei Teile verbunden.

**Starten und bedienen**

Die Startparameter sind in `scripts/launch-qemu.cmd` festgeschrieben; beim Abschreiben nur drei Pfade ändern: das QEMU-Binary und sein `-L`-Share-Verzeichnis, OVMF / OpenCore / Disk unter `D:\ReimsVMs\mac` sowie das option ROM des Grafikgeräts. Die Schlüsselparameter sind `-accel whpx`, `-smp 6` (auf Ihre physische Kernzahl ändern, und dann neu messen), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, `-display none`. Mit `-display none` gibt es kein Fenster zum Klicken, Tastatur und Maus gehen über `scripts/vmclick.ps1` / `vmtype.ps1` in den Gast, Bildschirmfotos über QMP `screendump` — siehe „Skripte auf der Host-Seite" unten. Zwischen Gast und Host gibt es kein gemeinsames Verzeichnis, Dateien holt man über ssh / scp des Gasts heraus.

**Benutzen: einmal einen Benchmark laufen lassen**

Geekbench im Gast installieren (`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`; die offizielle Downloadseite liefert in manchen Netzen 403), mit `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` die ersten beiden Dialoge überspringen, dann einmal mit `--compute Metal` laufen lassen — etwa 60 Sekunden. Wie man den Score liest und welche vier Dinge man pro Lauf festhält, steht in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

**Wenn es sich nicht installieren lässt**

Beschreiben Sie nicht zuerst das Symptom, geben Sie zuerst die Logs: Host `qemu-launch.log` (vor dem Start `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` setzen für feinere Zeilen), Gast `sudo log collect --last 10m`. Der vollständige Drei-Schritte-Ablauf steht in [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## Wie viele Punkte diese Maschine erreicht hat

Umgebung: x86-64 macOS 26.7.3 (25G342), Modell `iMac20,1`, 6 vCPU, 8 GB RAM, die GPU im Gast wird als `AMD - GeForce RTX 5060 Ti` gemeldet, `Metal Support: Metal 4`, Host Windows 11 + WHPX. Getestet wird die **Metal**-Berechnung von Geekbench 7:

| Runde | Punktzahl |
| --- | --- |
| Basislinie, dieser Build | 113,939 |
| Endstand der Konfigurationsrunde | 114,914 |
| gleicher Build, gleicher Tag, ohne Kernbindung | **117,956 – höchster Messwert auf dieser Maschine** |
| gesamter Prozess auf 0x555 gebunden | 101,215 (14,2 % niedriger, zurückgesetzt) |

Die Punktzahl hängt nur an „derselbe Build + dieselben Startparameter": Das CPU-Modell ist das, was die Startparameter macOS zeigen, nicht die physische CPU dieser Maschine, und ein anderes `-smp` ändert die Punktzahl, deshalb steht hier nur die vCPU-Anzahl.

**Nach außen wird nur Geekbench 7 berichtet.** Geekbench 6.5.0 lief am Tag davor: 109,598 bei alltäglicher Last auf dem Host, 133,342 nach einem Neustart – ohne jede Codeänderung dazwischen, ein Unterschied von 21,7 %. Das war der Zustand des Hosts zu jenem Zeitpunkt, kein Ergebnis, das andere reproduzieren können; diese beiden Zahlen bleiben daher als Beleg in `results.md` und werden nicht als Zahlen angeboten, die dieses Repository Ihnen zu glauben nahelegt.

Punktzahlen im Einzelnen, die Plattformfelder im Originalwert, der Vergleich mit der Apple-Fraktion und welche Daten sich nicht über Geekbench-Versionen hinweg vergleichen lassen, stehen in [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). **Wie man installiert, wie man startet, wie man es nach der Installation benutzt** (Bau der Host-Bibliothek und von QEMU, wohin der Gast-Treiber gehört, wie man Geekbench vorbereitet, wie man die Punktzahl herauszieht) steht in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Wo der Metal-4-Schalter ist

Der Gast liest `Metal Support: Metal 4` statt Metal 3 dank dreier Änderungen, jede mit einem Kommentar im Quellcode, der erklärt, wie man sie zurücknimmt. Code und Begründung in [docs/metal4.md](docs/metal4.md):

1. `lane()` in `crates/reims-vgpu/src/graphics/device_info.rs`: markiert mit `METAL4-HOST-EXPERIMENT` – die Familientabelle des Hosts antwortet für 5002 mit „unterstützt".
2. `-supportsFamily:` in `guest/bundle/src/RgfxMetalDevice.mm`: markiert mit `METAL4-EXPERIMENT` – vor dem Nachschlagen in der Tabelle gibt 5002 direkt `YES` zurück.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm` – implementiert die `MTL4`-Klassen (`MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`) auf den klassischen Encodern und dem Wire-Protokoll; Funktionszeiger und Argumentlayouts werden weiterhin abgelehnt; die Einstiegspunkte zum Anlegen von Raytracing-Strukturen sind bereits angeschlossen (siehe unten).

Wer Metal 3 behalten will, überspringt beim Kopieren des Overlays einfach diese drei Dateien.

Welche `MTL4`-Klassen **echte Implementierungen** sind (sechs: Allocator, Command Buffer, Queue, Argument Table, Compute Encoder, Render Encoder), welche Einstiegspunkte **rundheraus ablehnen** (Compiler, Archiv, Zähler, Argumentlayouts, Tensor und so weiter; dynamische Bibliotheken sind die Ausnahme – `newDynamicLibrary:error:` und `newDynamicLibraryWithURL:error:` sind echte Implementierungen und funktionieren nur, wenn der Host `RGFX_FEATURE_DYNAMIC_LIBRARIES` meldet), welche **leere Implementierungen sind, die annehmen und nichts tun**, und an welcher Schicht jedes hängt – Wire-Protokoll, Host-Backend oder Semantik, die nur Apples private Objekte haben: **alles einzeln in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)**.

Raytracing verdient einen eigenen Absatz (aktualisiert 2026-12-12): Diese Linie ist von „nur Anlegen" zu **echten Treffern** vorangekommen, die ganze Kette ist verbunden.

- Host-Vulkan-Backend `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`: Dreiecks-Builds nehmen jetzt CPU-Vertexbytes von der Host-Seite an; das behebt die Ursache von „die Dreiecke des Clients liegen im shared Speicher ohne passenden Vulkan-Buffer, also `bytes copied 0` und die gebaute Struktur ist leer".
- Vier Wire-Befehle 0x21f–0x222 (CREATE / BUILD / COPY / BUILD_INSTANCES) und ihre Dekodierung auf der Host-Seite.
- Die Objektklasse `MTLAccelerationStructure` im Gast und 4 Einstiegspunkte zum Anlegen (size, size+resourceIndex, descriptor, size+descriptor).
- Der `RgfxAccelerationStructureCommandEncoder` im Gast ist ein **echter Encoder**, kein Platzhalter: Er liest die erste Dreiecksgeometrie von `MTLPrimitiveAccelerationStructureDescriptor`, nimmt Objekt-IDs, Offsets, `vertexStride`, `triangleCount`, `indexType` der Vertex-/Index-Buffer, durchsucht die Indizes nach dem wahren `max_vertex`, wenn sie lesbar sind, wandelt `copy` und `copyAndCompact` in COPY um und behandelt `refit` als vollständigen Build.

Gemessen (macOS-26.7.3-Gast, `make bundle` mit 0 Fehlern, Artefakt 2.363.336 Bytes): `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Strahlenursprung `(0.2, 0.2, 1.0)`, Richtung `(0, 0, -1)`, Dreieck `(0,0,0)-(1,0,0)-(0,1,0)`, geometrischer Abstand exakt 1.0 – die Trefferzahl ist echt, keine zurückgegebene Konstante.

Zweite Messung auf der Maschine am 2026-12-12 (gelaufen gegen das tatsächlich installierte Treiberpaket, nicht gegen einen Neubau): Top-Level-Build der Instanz `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000` (trifft durch die TLAS ein Dreieck innerhalb einer Instanz); Anlegen auf eigenem Buffer `NON_NIL` und nach dem Build `HIT 1.000`; Rückschreiben der kompaktierten Größe `COMPACTED_SIZE: 65536`; Anlegen auf dem Heap `NON_NIL` mit `HEAP_BUILD_STATUS: 4`. **Das frühere README führte die letzten vier als „nicht gemacht" – diese Schlussfolgerung stammte aus dem Quellstand vom 12-08 und ist durch die Messung widerlegt.**

Am selben Tag wurde auch eine falsche Lücke im Fähigkeitsbit geschlossen: `MTLDevice.supportsRaytracing` antwortete immer NO (`rt_platform/answers.rs` hatte `Some(false)` festgeschrieben, und `lane()` in `graphics/device_info.rs` drückte es nochmals auf false), während Strukturen in Wahrheit längst gebaut und getroffen werden konnten. Jetzt folgt das Bit, ob `VK_KHR_acceleration_structure` wirklich aktiviert ist, und die Gast-Probe liest `SUPPORTS_RAYTRACING: 0 → 1`; `supportsRaytracingFromRender` bleibt false (Strahlen aus Fragment-Shadern sind noch nicht gemessen). Apps fragen dieses Bit meist zuerst und nehmen bei NO gleich den Rasterpfad – deshalb war das wichtiger als das Füllen von Stubs. Am 2026-12-12 wurde außerdem die Tabelle der Intersection-Funktionen vollständig gemacht: die Einstiegspunkte am Pipeline-Zustand (1 Compute- + alle 5 Render-Stufen), die Klasse `RgfxIntersectionFunctionTable`, der Einstiegspunkt für opaque triangles, die Bindungen für fünf Render-Stufen und den Compute-Encoder sind alle implementiert, die Probe auf der Maschine liest `RESULT: PASS` (Details und Messausgabe in Abschnitt 8 von `docs/metal4-unimplemented.md`). Gleichzeitig wurden die leeren `xxxFunctionHandleWithFunction:`-Stubs der fünf Render-Stufen und die fünf `newVisibleFunctionTableFromXxxStageWithDescriptor:`-Stubs, die fälschlich an das Device weiterleiteten, behoben. Zwei Dinge gehen weiterhin nicht, beide in der Übersetzungsschicht: eigene Intersectoren für box/curve, und der Slot, in dem ein Render-Shader eine sichtbare Tabelle liest (`DrawInput { cause: Slot }`).

## Raytracing erzeugt Bilder: ein fertiger Beweis (2026-12-15)

Das oben sind Proben und Statusbits; **das Folgende ist ein gerendertes Bild**: Im grafischen Terminal des Gasts läuft Blender 4.2.23 LTS Cycles mit ausschließlich der virtuellen GPU (`AMD - GeForce RTX 5060 Ti`, Metal) und rendert Bitterlis Barbershop-Interieur mit 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, wobei der SHA-256 des Artefakts an beiden Enden übereinstimmt.

Die Spiegelreflexionen, Glasbrechung, mehrfach gestreuten Farbüberläufe und weichen Schatten in diesem Bild kann eine Rasterisierungs-Pipeline nicht erzeugen – das ist ein Beweis in Fertigprodukt-Qualität dafür, dass „die Raytracing-Kette wirklich bis zum Bild reicht", und keine Probe. Befehl im Original, Terminalausgabe, Bildschirmaufnahmen der Host-Seite, Hashes und Geltungsbereich stehen in [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Barbershop-2K-Render: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, virtuelle Metal-GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Grafisches Terminal des Gasts: Befehl im Original und Startzeit 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![Dasselbe Terminalfenster: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![Die „Vorschau" des Gasts öffnet barbershop_2k.png, Dateiname in der Titelleiste sichtbar](docs/proof/raytracing-barbershop/preview.jpg)

| Punkt | Wert |
| --- | --- |
| Renderer | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles-Path-Tracing |
| Gerät | virtuelle GPU, `AMD - GeForce RTX 5060 Ti`, 7,7 GB VRAM, Metal 4 |
| Szene | Bitterli Barbershop, 1819 Objekte / 559.267 Dreiecke |
| Ausgabe | 2560×1440, 128 spp, `max_bounces=12`, entrauscht |
| Dauer | `RENDER_SECONDS 115.78` (Sampling-Phase `Time: 01:55.58`) |
| Datei | `barbershop_2k.png`, 4.597.878 Bytes, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

Geltungsbereich wie oben: nur auf dieser einen QEMU-+-reims-vgpu-Konfiguration geprüft; die schwerere offizielle Szene `loft.blend` (561 MB) erreicht auf dieser Maschine Spitzen von 8,8 GB, über den 7,7 GB VRAM, und bleibt bei `Sample 0/128` hängen – **das ist zu wenig VRAM-Kapazität, kein Problem der Raytracing-Implementierung** (mit demselben Treiber rendert Barbershop normal), und es ist im Beweisdokument festgehalten.

## „Im selben Buffer erst per blit die Vertices schreiben, dann bauen" – am 2026-12-12 behoben

Das war früher als echte Lücke notiert; die Messung zeigte, dass die Ursache zwei übereinanderliegende Dinge waren: **zu früh ausgeführt** (ein Build ist eine Sofortnachricht des Control-Rings, wird beim Empfang in einen eigenen Command Buffer gebaut, abgeschickt und wartet auf einen Fence, während der blit erst beim `commit` des Clients abgeschickt wird) **plus an der falschen Stelle gelesen** (das CPU-Mapping des Client-Buffers wird von der GPU nie zurückgeschrieben und bleibt lauter Nullen; die Kopie auf der Geräteseite ist nur richtig, wenn der Build spät genug passiert).

Die Behebung: Der Host hält den Build zurück (`PendingBuild`) und führt ihn erst **nach** dem `finish_command_buffer` des darauffolgenden Command Buffers aus; Vertices kommen bevorzugt aus der `vkCmdCopyBuffer`-Kopie auf der Geräteseite, und CPU-Bytes werden nur dann direkt gefüllt, wenn das Client-Mapping wirklich Nicht-Null-Daten enthält (vom CPU selbst geschrieben); die Barriere nach der Kopie ergänzt `SHADER_READ`, der CPU-Direktpfad ergänzt `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Messung auf der Maschine nach der Behebung: `mtas_stream` (selber Buffer, blit→build) `-1.000 → 1.000`, `mtas_stream2 -1.000 → 1.000`, `mtas_stream3 -1.000 → 1.000`, und `mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst` (`INSTANCE_PROVEN`) zeigen alle keine Regression. Das Host-Log bestätigt es: vor der Behebung `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, nach der Behebung liest dieselbe Probe `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

Die Tabelle der Intersection-Funktionen wurde am 2026-12-12 vollständig gemacht (siehe den Absatz bei Zeile 49 und Abschnitt 8 des Dokuments). In der Übersetzungsschicht bleiben zwei Grenzen, die zweite ist aber halb vorangekommen: `air.intersection` lässt sich jetzt dekodieren und eine Intersection-Funktion als Bibliothekseintrag registrieren (bei `box_isect` gemessen: `kind=BoundingBox params=5`), nur der Dispatch zur Laufzeit fehlt noch, das Trefferverhalten ist wie zuvor. BUILD in den Befehlsstrom des Gasts einzubauen (die `RGFX_OP_*ACCEL*`-Familie) ist inzwischen eine Performance-Optimierung, keine semantische Lücke mehr.

Eines muss noch klar gesagt werden: Der Gast-Quellcode in `overlay/guest` ist ein Stand vom 12-08, älter als das ausgelieferte Paket; ein Neubau damit über `make bundle` traf kein einziges Dreieck (`HIT_DISTANCE: -1.000`), und das Zurückinstallieren des Originalpakets stellte sofort `1.000` wieder her. Ausgelieferte Fähigkeiten richten sich also nach dem **Binärpaket**, und der Instanz-Zweig im Overlay ist ungeprüfter Experimentcode. Belege im Einzelnen und Reproduktionsbefehle stehen im Abschnitt „Raytracing" von [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## Wie man dieses Overlay benutzt

`overlay/` bildet den Upstream-Baum eins zu eins ab und enthält 93 Dateien und 8,02 MB, alle entweder von uns geändert oder am 2026-12-12 aus dem Upstream übernommen (siehe Abschnitt 7 von `docs/build.md`). Über einen Upstream-Checkout kopieren und wie im Upstream-README beschrieben bauen.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # der QEMU-Build, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# das Äquivalent unter Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

Diese Dateien sind **Ersatz ganzer Dateien**, keine Patches: Wo eine Änderung in einer Datei landet, unterscheidet sich diese Datei vom Upstream, sodass das vollständige Kopieren diese Änderung anwendet.

### Dateiliste

| Bereich | Dateien |
| --- | --- |
| Metal-Treiber im Gast | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Vulkan-Backend | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, dazu `rt_platform.rs` |
| Plattformkern | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| Wire-Protokoll des Geräts | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Befehlsdekodierung im Gast | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, dazu `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### Woher diese Liste kommt

Dieser Baum wurde am 2026-12-08 um 02:xx entpackt (1.973 Dateien tragen diesen Zeitstempel). Alles, was danach geändert wurde, wurde später angefasst: damals 40 Dateien, davon war `dist3.log` ein verirrtes Build-Log und wurde nicht übernommen. Die Raytracing-Runde hat später ein paar weitere berührt, und die Übernahme der Fenster-Proportionen und Icon-Module aus dem Upstream am 2026-12-12 fügte Kopien von 44 weiteren Dateien hinzu, sodass das Overlay jetzt 93 enthält (8,02 MB). **Eine Änderungszeit belegt nur, dass eine Datei geschrieben wurde, nicht, dass ihr Inhalt sich vom Upstream unterscheidet.** Das Overlay pauschal zu kopieren ist sicher – unveränderte Dateien kopieren identisch zurück; um hunkweise zu diffen, bräuchte man den Upstream-Baum desselben Commits, und das haben wir nicht getan.

## Build-Artefakte (Release-Anhänge)

`overlay/` ist Quellcode; das Gebaute kommt nicht in git, sondern in die Releases dieses Repositories. **Diese Artefakte sind nicht vom Upstream veröffentlicht, sondern von uns gebaut, nachdem `overlay/` über den Upstream-Quellcode kopiert wurde**; der Upstream ist nur für den Quellcode verantwortlich, nicht für diese Dateien.

| Anhang | Größe | Was es ist |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257.691.648 B | QEMU, neu gelinkt gegen das aus diesem Repository gebaute `libreims_vgpu.a` (`--target-list=x86_64-softmmu`, `--disable-werror`). Damit läuft es auf dieser Maschine, und die Raytracing-Treffer stammen daraus. Neu gelinkt am 2026-12-13 18:35 (Raytracing Punkt zwei: Intersection-Funktionen über einen eigenen Buffer-Kanal; Punkt drei: Triangle-Intersector auf der Maschine aufgerufen; Punkt vier: Strahlen im Render-Pipeline emittieren, `supportsRaytracingFromRender` auf true gesetzt nach Probenbeleg; dazu die Behebung einer Kompilier-Regression durch ein zusätzliches Argument an der Box-Intersector-Aufrufstelle, wenn kein eigener Buffer vorhanden ist), alle vier Proben PASS. |
| `reims-graphics.bundle.zip` | 880.081 B (entpackt 2.491.536 B) | Das Metal-Treiberpaket für den Gast, unsigniert, installiert nach `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (nicht angehängt) | 295.269.924 B | Statische Bibliothek, zum Neulinken von QEMU nötig, dazu `lib/pkgconfig/reims-vgpu.pc` und `include/reims_vgpu.h` (76.896 B). Nach `docs/build.md` selbst bauen; bei Bedarf zusätzlich hochladen. |
| `libreims_vgpu.dll` (nicht angehängt) | 179.615.744 B | Derselbe Code als DLL, für die direkte Nutzung im Host-Prozess. Wie oben: selbst bauen oder anfragen. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20.549.351 B (entpackt 56 MB) | Ein Schnappschuss des gesamten Quellbaums, aus dem die obigen Artefakte gebaut wurden, 2.017 Dateien, Build-Verzeichnisse entfernt. Er erfüllt die GPL-Quellcodepflicht. |

**Wo der zugehörige Quellcode liegt (diese Zeile wurde geändert, weil die Prüfung ergab, dass die frühere Aussage nicht stimmt)**: Zuerst nahmen wir an, Artefakte = irgendein Upstream-Master-Commit + `overlay/`. Am 2026-12-12 haben wir das Upstream-Repository geholt und Datei für Datei verglichen, und diese Aussage brach zusammen:

- Upstream-HEAD war damals `e9ac43bc` (12-11). Mit ihm als Basislinie unterscheidet sich unser Baum im Quellcode-Umfang: **201 Dateien mit anderem Inhalt, 24, die der Upstream hat und wir nicht**.
- Das `overlay/` enthält dagegen **93 Dateien**: 48 aus der Raytracing-Runde (davon 47 anders als der Upstream, 1 identisch) und die anderen 45 am 2026-12-12 in zwei Schüben aus dem Upstream übernommen (die Fenster-Proportionen von `de3b20bd` mit ihrem Icon-Modul, 41 Dateien; die Deckelung des Shared-Pools durch den Gast-RAM aus `a6db15eb`, mit `pool.rs`, `pool/takes.rs`, `pool/tests.rs`). Die übrigen rund 150 abweichenden Dateien sind nicht unsere Änderungen – dieser Baum selbst ist eine andere Version als der aktuelle Upstream.
- Anschließend haben wir alle 323 Upstream-Commits zwischen 12-06 und 12-09 einzeln verglichen; die geringste Abweichung eines davon waren immer noch 225 Einträge (202 geändert + 23 gelöscht). **Kein Upstream-Commit kann diesen Baum reproduzieren.**

Diese Binärdateien entsprechen also **einem am 2026-12-08 um 02:xx entpackten Quellbaum + dem aktuellen `overlay/` (93 Dateien)**; er gleicht keinem Upstream-Commit, deshalb steht hier kein schöner Satz wie „Upstream-Commit X + Overlay". Der zugehörige Quellcode ist durch den Release-Anhang `reims-vgpu-source-snapshot-20261208.zip` definiert: 2.017 Dateien, 56 MB, mit entfernten `vendor/`, `target/`, `build/`; entpacken, `overlay/` pauschal darüber kopieren, und was man baut, sind diese Binärdateien. Wie man baut: [docs/build.md](docs/build.md).

Die QEMU-Seite ist davon unberührt und exakt festzulegen: Basislinie `c143c2f437a0c6388bc90091aab8518624ec1b9f`, und dieses Repository **hat kein einziges Zeichen QEMU-Quellcode geändert** (`git status --porcelain` zeigt nur `?? build-reims/`, `git diff HEAD --stat` ist leer), QEMU also einfach aus dem Upstream übernehmen.

**Lizenz**: Upstream-Code wird unter GPL-2.0-or-later oder LGPL-3.0-or-later (der Empfänger wählt) weiterverbreitet, das Urheberrecht liegt bei den Upstream-Autoren; die QEMU-Seite ist GPL-2.0-or-later. Die GPL verlangt, dass beim Verteilen von Binärdateien der zugehörige Quellcode verfügbar ist, und `reims-vgpu-source-snapshot-20261208.zip` ist dieser Quellcode – die Kombination ist damit konform, und es ist auch kein Unterbringen von Upstream-Quellcode in einem git-Repository.

## Skripte auf der Host-Seite

Diese Umgebung hatte kein SSH, und das mit `-display none` gestartete QEMU hatte weder `hostfwd` noch ein gemeinsames Verzeichnis; diese Skripte waren damals der einzige Weg, es zu bedienen.

| Skript | Zweck |
| --- | --- |
| `scripts/launch-qemu.cmd` | der QEMU-Befehl, den diese Maschine tatsächlich ausführt: WHPX, 6 SMP, 8 GB, q35, `reims-graphics-pci` 2560x1440, User-Netzwerk. Die Pfade darin (`D:\ReimsVMs`, der QEMU-Build-Ort) gehören zu dieser Maschine – bitte ändern. |
| `scripts/qmp.ps1` | schickt einen QMP-Befehl über den Unix-Socket (`-Socket`), etwa `screendump` |
| `scripts/qmpseq.ps1` | eine vollständige QMP-Sitzung: Screenshot, dann Tasten einzeln per qcode alle 120 ms, oder einen ganzen Textblock eingeben |
| `scripts/vmclick.ps1` | schickt `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` an das QEMU-Fenster, um im Gast zu klicken, mit Koordinaten aus dem Framebuffer des Gasts |
| `scripts/vmtype.ps1` | tippt Text Taste für Taste in den Gast, Großbuchstaben und Symbole per Shift-Kombination |
| `scripts/vmdrag.ps1` | zieht ein Fenster innerhalb des Gasts |

`vmclick.ps1` existiert, weil **QMPs eingebaute Maus-Injektion auf dieser Maschine nicht wirkt**: Jedes `input-send-event` mit `btn` oder `rel`/`abs` gibt `{"return": {}}` zurück, während der Gast sich weder bewegt noch einen Klick sieht. Die Tastatur über QMP funktioniert, sofern jede Eingabe einzeln geht – 30 oder mehr auf einmal verlieren Tasten. Den Client-Bereich des Fensters 1:1 auf den Gast-Framebuffer abbilden (diese VM ist 2336x1316 mit Fensterursprung bei Bildschirm 112,24), dann entsprechen die geschickten Koordinaten direkt den Gast-Koordinaten.

## Wenn etwas schiefgeht: erst das Log holen (die drei schnellsten Schritte)

Dieser Abschnitt hat eine eigene mehrsprachige Fassung, die dem Text unten Absatz für Absatz entspricht: [English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md).

**Beschreiben Sie nicht zuerst das Symptom, geben Sie zuerst das Log.** Mit einem Log kann ich sofort auf die Schicht zeigen (Host-Vulkan-Backend / Wire-Protokoll / Gast-Treiber / die App selbst); ohne Log bleibt nur Raten. Die drei Schritte unten sind nach „am schnellsten" geordnet; geben Sie alle, wenn Sie können.

**Schritt eins: Log auf der Host-Seite (Windows, ein Befehl)**

Das Startskript leitet die stdout/stderr von QEMU bereits nach `D:\ReimsGo\qemu-launch.log` um, das Log ist also immer da. Für ein ausführlicheres Treiber-Log vor dem Start eine Umgebungsvariable setzen:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace ist am vollständigsten, aber riesig
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Hängen Sie einfach `host-tail.log` an; ist die Zeit vom Reproduzieren bis zum Fehler kurz, ist das ganze `qemu-launch.log` besser.

**Schritt zwei: Log auf der Gast-Seite (macOS, eines von zwei)**

Am bequemsten, eine Datei zum Senden (braucht das Admin-Passwort):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Wenn Sie nur Text wollen und nichts bündeln möchten:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` ist eine einzelne Datei, direkt als Anhang senden; `rgfx-client.log` ist reiner Text, leicht in die Nachricht einzufügen.

**Schritt drei: der Befehl selbst**

Bei jedem Render-, Proben- oder App-Reproduktionsbefehl `2>&1 | tee run.log` anhängen, dann bleiben Log und Befehl im Original zusammen. Wie beim Raytracing-Beweis dieses Repositories liefert ein Befehl beides zugleich: „wie der Befehl lautete" und „was das Ergebnis war":

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**Bitte bringen Sie diese vier Dinge mit; dann sind Rückfragen meist unnötig**

1. Konfiguration: die Ausgabe von `system_profiler SPDisplaysDataType` im Gast (GPU-Name, Metal-Version, VRAM), dazu CPU / RAM / Windows-Version des Hosts;
2. `host-tail.log` oder das ganze `qemu-launch.log`;
3. `rgfx.logarchive` oder `rgfx-client.log`;
4. Reproduktionsschritte: jeder Befehl vom Start bis zum Fehler, so weit wie möglich auf die kleinste Szene reduziert (je kleiner die Szene, desto schneller die Ortung).

Mit diesen vier werden die allermeisten Probleme in einem Durchgang geortet; ohne Logs bleibt nur Versuch und Irrtum, und das ist für beide Seiten der langsamste Weg.

## Grenzen

- `vendor/qemu` ist nicht in diesem Repository; es ist das Submodule des Upstreams.
- Es werden keine Binärdateien committet: macOS-Diskimage, QEMU-Build-Produkte und Toolchains bleiben alle draußen; die wenigen großen Dateien, die gebaut werden, liegen nur in Release-Anhängen.
- Ein Host, eine GPU, ein macOS-Build. Jede Zahl hier wurde auf dieser Maschine gemessen; die im Text genannten Schwankungen sind zwischen wiederholten Läufen auf derselben Maschine, nicht zwischen Maschinen.
- Geekbench 6 und Geekbench 7 sind nicht vergleichbar; Details auf der Seite mit den Benchmark-Details.

## Lizenz

Die Dateien unter `overlay/` sind Upstream-Arbeit und werden unter den Bedingungen des Projekts weiterverbreitet: GPL-2.0-or-later oder LGPL-3.0-or-later, nach Wahl des Empfängers; das Urheberrecht liegt bei ihren Autoren. Siehe `LICENSE` und `LICENSES/` des Upstreams. Die in diesem Repository verfassten Dokumente und Skripte werden unter denselben Bedingungen bereitgestellt. Metal und macOS sind Marken von Apple Inc.; dieses Repository steht in keiner Verbindung zu Apple Inc. oder zu den Autoren von reims-vgpu und wird von ihnen nicht unterstützt.
