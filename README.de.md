Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · **Deutsch** · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu: Metal unter Windows, und welche Dateien wir geändert haben

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) ist eine virtuelle GPU. Sie nimmt den Vulkan-Treiber der Host-Grafikkarte und einen eigenen macOS-Treiber und gibt macOS x86-64 in QEMU hardwarebeschleunigte Grafik.

Dieses Repository enthält nicht den vollständigen Upstream-Quellcode. Es enthält fünf Dinge, und jedes davon lässt sich selbst nachprüfen: die Dateien, die wir geändert haben; die Punkte, die diese Änderungen auf dieser Windows-Maschine ergeben haben; die Host-Skripte, mit denen diese virtuelle Maschine gefahren wird (damals gab es kein SSH, das war der einzige Zugang); die Binärdateien, über Releases verteilt und nie in git eingecheckt; und ein fertig gerendertes Raytracing-Bild, 2K aus Blender Cycles, mit dem Befehl, der Terminal-Ausgabe, Bildschirmfotos und dem Hash, in [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md).

Jedes Dokument gibt es in sieben Sprachen, Chinesisch, Englisch, Japanisch, Koreanisch, Deutsch, Spanisch und Französisch. Jede Zeile unten führt dorthin.

| Dokument | Sieben Sprachen |
| --- | --- |
| Bauen und veröffentlichen (Installation, Kompilieren) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Installieren, starten und testen (so läuft der Benchmark) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Benchmark-Details | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 auf diesem Gerät | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Compile-Cache | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Liste des nicht umgesetzten Metal 4 | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Raytracing-Beleg (ein Blender-Render) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| Wenn etwas kaputt ist: wie man fragt (Log in drei Schritten holen) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Drei Dinge vorab, sie werden unten nicht wiederholt.

1. Die Zahlen sind echte Läufe auf dieser Maschine. Nichts ist geschätzt, nichts von anderen übernommen. Bei jeder Zahl steht, wie man sie bekommt, mindestens eines von exaktem Befehl, Probe-Quellcode oder Log, und Hashes und Logs liegen bei, sodass sich Punkt für Punkt nachprüfen lässt.
2. Was nicht läuft, steht als nicht laufend da. Welche `MTL4`-Klassen leere Implementierungen sind, welche Einstiegspunkte glatt ablehnen, an welcher Schicht des Protokolls es jeweils hängt, alles einzeln in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md). Szenen, die nicht laufen, stehen auch dort: das 561 MB große `loft.blend` will 8.8 GB VRAM, diese Maschine hat 7.7 GB, deshalb hängt es bei `Sample 0/128`. Die Karte kann die Szene nicht halten, und das sagt nichts darüber, ob das Raytracing funktioniert.
3. Die Schlüsse gelten für genau diese Konfiguration: ein macOS-x86-64-Gast (macOS 26.7.3 / 25G342) unter QEMU + reims-vgpu, virtuelle GPU meldet `AMD - GeForce RTX 5060 Ti` mit 7.7 GB VRAM und Metal 4, 6 vCPU, 8 GB RAM, Host Windows 11 + WHPX. Andere Hardware, andere Treiberversion oder andere Szene und nichts ist garantiert. Zum Nachbauen zuerst die Umgebung nach [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) in denselben Zustand bringen; Installation, Start und wie man Dateien herausbekommt stehen alle in diesem Dokument.

Dieses Projekt besteht aus Änderungen auf dem Upstream [reims-vgpu](https://github.com/steelbrain/reims-vgpu). Upstream wird von steelbrain gepflegt, und zuerst einmal Dank an ihn, dafür dass er eine virtuelle GPU zu einem brauchbaren Open-Source-Projekt gemacht und geteilt hat. Ohne das gäbe es die Änderungen, die Messungen und das Bild unten nicht. Was wir getan haben, ist von dort aus weiterzugehen: Metal 4 durchbekommen, Raytracing bis zu einem gerenderten Bild bringen, und jede Änderung und jede gemessene Zahl in diesem Repository lassen. Für Installation und Benutzung von Upstream selbst dessen eigene Dokumentation lesen.

## Wie man es installiert und benutzt (in dieser Reihenfolge)

Zuerst, was man braucht. Ein Windows-11-Host mit aktiviertem WHPX. Ein QEMU-Gast, der macOS starten kann; OVMF, OpenCore und eine qcow2-Disk sind nicht in diesem Repository, eigene mitbringen. Wer selbst baut, braucht außerdem Rust `nightly-2026-11-03` und `C:\msys64\clang64\bin` im PATH, das liefert `clang`, `lld`, `ninja` und `meson`.

Wer es nur laufen lassen will, baut nicht. Aus den Releases `qemu-system-x86_64.exe` (257,691,648 Bytes) und `reims-graphics.bundle.zip` (880,081 Bytes) laden, das Bundle in den Gast installieren, die Pfade in `scripts/launch-qemu.cmd` auf eigene ändern und starten.

Wer es aus dem Quellcode nachbauen will, drei Schritte.

1. Die Host-Bibliothek bauen:

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <dein reims-vgpu-Quellverzeichnis>
```

Die Ergebnisse landen in `target\dist-vulkan\`: `lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

2. QEMU bauen:

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Der QEMU-Quellcode ist unberührt, das Skript linkt nur die eben gebaute Bibliothek. `--disable-werror` muss mit, sonst bringt eine unbenutzte Variable in `util/rcu.c` den Build um.

3. Den Gast-Treiber installieren:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Drei Stolpersteine. Bibliothek und QEMU müssen aus derselben `reims_vgpu.h` gebaut und als Paar getauscht werden; `struct_size` bewacht die Version, und bei ungleicher Größe wird das Gerät beim Anlegen abgelehnt. Auf diesem Systempfad meldet `codesign` `Operation not permitted`; ignorieren, ein unsignierter Build lädt trotzdem. Nach einem Neustart muss der Gast den Schreibtisch erreichen und die Systeminformationen die GPU als `AMD - GeForce RTX 5060 Ti` mit `Metal Support: Metal 4` zeigen; dann sind die drei Teile verbunden.

Die Startparameter stehen in `scripts/launch-qemu.cmd`. Wer sie kopiert, ändert drei Pfade: die QEMU-Binärdatei und das Share-Verzeichnis, auf das ihr `-L` zeigt, die Dateien OVMF, OpenCore und Disk unter `D:\ReimsVMs\mac`, und das Option-ROM des Grafikgeräts. Wichtig sind `-accel whpx`, `-smp 6` (auf die eigene physische Kernzahl setzen und danach neu messen), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440` und `-display none`. Mit `-display none` gibt es kein Fenster zum Klicken, also Tastatur und Maus mit `scripts/vmclick.ps1` und `vmtype.ps1` in den Gast schicken und Bildschirmfotos mit QMP `screendump` machen; die Benutzung steht unten unter „Host-Skripte“. Gast und Host haben kein gemeinsames Verzeichnis, Dateien gehen über ssh oder scp des Gasts heraus.

Einmal einen Benchmark laufen lassen. Geekbench im Gast von `https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip` installieren; die offizielle Downloadseite liefert in manchen Netzen 403, dieser CDN-Link ist stabiler. Mit `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` die ersten zwei Dialoge überspringen, dann einmal mit `--compute Metal` laufen lassen, etwa eine Minute. Wie man den Punktwert liest und welche vier Dinge pro Lauf zu notieren sind, steht in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

Wenn es sich nicht installieren lässt, nicht erst das Symptom beschreiben, sondern die Logs holen. Der Host hat `qemu-launch.log`; vor dem Start `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` setzen bringt mehr Zeilen. Im Gast `sudo log collect --last 10m`. Der vollständige Dreischritt steht in [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## Wie viele Punkte diese Maschine erreicht hat

Die Umgebung ist x86-64 macOS 26.7.3 (25G342), Modell `iMac20,1`, 6 vCPU, 8 GB RAM, die Gast-GPU meldet `AMD - GeForce RTX 5060 Ti` und `Metal Support: Metal 4`, Host Windows 11 + WHPX. Getestet wird Geekbench 7 Metal Compute:

| Lauf | Punkte |
| --- | --- |
| Basislinie, dieser Build | 113,939 |
| Endstand der Konfiguration | 114,914 |
| gleicher Build, gleicher Tag, ohne Kernfixierung | **117,956, der höchste hier gemessene Wert** |
| ganzer Prozess auf 0x555 fixiert | 101,215 (14.2% niedriger, zurückgenommen) |

Punkte hängen nur von gleichem Build mit gleichen Startparametern ab. Der Modellname in `-cpu` ist das, was macOS gezeigt wird, nicht die physische CPU dieser Maschine, und `-smp` ändert den Punktwert, deshalb steht hier nur die vCPU-Zahl.

Öffentlich genannt wird nur Geekbench 7. Geekbench 6.5.0 lief am Vortag: 109,598 bei alltäglicher Last auf dem Host, 133,342 nach einem Neustart, dazwischen keine Zeile Code geändert, ein Abstand von 21.7%. Das war der Zustand des Hosts zu dem Zeitpunkt und niemand sonst kann ihn nachstellen, deshalb bleiben diese zwei Zahlen als Aufzeichnung in `results.md` und werden nicht als etwas angeboten, woran man glauben soll.

Punkte je Untertest, die Plattformfelder im Originalwert, der Vergleich mit der Apple-Seite und welche Daten man nicht über Geekbench-Versionen hinweg vergleichen darf, stehen in [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). Wie man installiert, startet und danach benutzt, also Host-Bibliothek und QEMU bauen, wohin der Gast-Treiber gehört, Geekbench vorbereiten und den Punktwert herausholen, steht in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Wo der Metal-4-Schalter sitzt

Der Gast liest `Metal Support: Metal 4` statt Metal 3 wegen dreier Änderungen. Jede hat im Quellcode einen Kommentar, wie man sie zurücknimmt. Code und Begründung in [docs/metal4.md](docs/metal4.md).

1. `lane()` in `crates/reims-vgpu/src/graphics/device_info.rs`, markiert `METAL4-HOST-EXPERIMENT`: die Familientabelle des Hosts antwortet „unterstützt“ für 5002.
2. `-supportsFamily:` in `guest/bundle/src/RgfxMetalDevice.mm`, markiert `METAL4-EXPERIMENT`: bevor die Tabelle befragt wird, gibt 5002 direkt `YES` zurück.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, das `MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder` und `MTL4RenderCommandEncoder` auf den klassischen Encodern und dem Wire-Protokoll umsetzt. Funktionszeiger und Argumentlayouts werden weiterhin abgelehnt. Die Einstiegspunkte zum Erzeugen von Raytracing-Strukturen sind angeschlossen, siehe unten.

Wer auf Metal 3 bleiben will, lässt diese drei Dateien beim Kopieren des Overlays aus.

Welche `MTL4`-Klassen echte Implementierungen sind: sechs, Allocator, Command Buffer, Queue, Argument Table, Compute Encoder, Render Encoder. Welche Einstiegspunkte glatt ablehnen: Compiler, Archiv, Zähler, Argumentlayouts, Tensor und so weiter. Dynamische Bibliotheken sind die Ausnahme; `newDynamicLibrary:error:` und `newDynamicLibraryWithURL:error:` sind echte Implementierungen und funktionieren nur, wenn der Host `RGFX_FEATURE_DYNAMIC_LIBRARIES` meldet. Welche annehmen und nichts tun, und an welcher Schicht jede hängt, am Wire-Protokoll, am Host-Backend oder an Apples privaten Objekten, steht Punkt für Punkt in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

Raytracing bekommt einen eigenen Absatz. Stand 2026-12-12: diese Linie ist von „nur erzeugen“ zu echten Treffern gegangen, die Kette trägt bis zum Ende.

- Das Vulkan-Backend des Hosts `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`. Dreiecksbauten nehmen jetzt die Vertex-Bytes der Host-CPU. Vorher lagen die Dreiecke des Clients im Shared-Speicher ohne passenden Vulkan-Puffer, das ergab `bytes copied 0` und eine leere Struktur; diese Ursache ist weg.
- Vier Wire-Befehle 0x21f bis 0x222, CREATE, BUILD, COPY und BUILD_INSTANCES, auch auf der Host-Seite dekodiert.
- Die Objektklasse `MTLAccelerationStructure` im Gast plus 4 Einstiegspunkte zum Erzeugen: size, size+resourceIndex, descriptor, size+descriptor.
- Der `RgfxAccelerationStructureCommandEncoder` im Gast ist ein echter Encoder, kein Platzhalter. Er liest die erste Dreiecksgeometrie in `MTLPrimitiveAccelerationStructureDescriptor`, nimmt Objekt-IDs der Vertex- und Indexpuffer, Offsets, `vertexStride`, `triangleCount` und `indexType`, durchsucht die Indizes nach dem echten `max_vertex`, wenn sie lesbar sind, macht aus `copy` und `copyAndCompact` ein COPY und behandelt `refit` als vollen Bau.

Gemessen auf einem macOS-26.7.3-Gast, `make bundle` mit 0 Fehlern, Artefakt 2,363,336 Bytes: `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Strahlursprung `(0.2, 0.2, 1.0)`, Richtung `(0, 0, -1)`, Dreieck `(0,0,0)-(1,0,0)-(0,1,0)`, geometrischer Abstand genau 1.0. Diese Trefferzahl ist berechnet, keine zurückgegebene Konstante.

Ein weiterer Lauf auf der Maschine am 2026-12-12, gegen das tatsächlich installierte Treiberpaket, keinen Neubau. Instanz-Top-Bau `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, trifft ein Dreieck in einer Instanz durch die TLAS. Erzeugen auf eigenem Puffer ergibt `NON_NIL`, nach dem Bau `HIT 1.000`. Zurückgeschriebene komprimierte Größe `COMPACTED_SIZE: 65536`. Erzeugen auf dem Heap `NON_NIL`, `HEAP_BUILD_STATUS: 4`. Das vorige README führte diese vier als nicht gemacht; das kam aus dem Quellstand vom 12-08 und die Messung entkräftet es.

Am selben Tag wurde eine falsche Lücke in einem Fähigkeitsbit behoben. `MTLDevice.supportsRaytracing` antwortete immer NO, `rt_platform/answers.rs` hatte `Some(false)` fest eingetragen und `lane()` in `graphics/device_info.rs` drückte es noch einmal auf false, obwohl Strukturen längst gebaut und getroffen werden konnten. Das Bit folgt jetzt, ob `VK_KHR_acceleration_structure` wirklich aktiv ist, und die Gast-Probe liest `SUPPORTS_RAYTRACING: 0 → 1`. `supportsRaytracingFromRender` bleibt false; Strahlen aus Fragmenten sind nicht gemessen. Apps fragen dieses Bit meist zuerst und gehen bei NO gleich auf den Rasterpfad, deshalb war das wichtiger als Stubs zu füllen. Am 2026-12-12 wurde auch die Intersection-Function-Tabelle vollständig: die Einstiegspunkte zum Erzeugen auf Pipeline State, 1 Compute plus alle 5 Render-Stages; die Klasse `RgfxIntersectionFunctionTable`; der Opaque-Triangle-Einstieg; Bindungen für die fünf Render-Stages und den Compute-Encoder. Alles umgesetzt, die Probe auf der Maschine liest `RESULT: PASS`; Einzelheiten und Ausgabe in Abschnitt 8 von `docs/metal4-unimplemented.md`. Gleichzeitig die leeren `xxxFunctionHandleWithFunction:`-Stubs in den fünf Render-Stages behoben und die fünf `newVisibleFunctionTableFromXxxStageWithDescriptor:`-Stubs, die versehentlich an das Device weiterreichten. Zwei Dinge gehen noch nicht, beide in der Übersetzungsschicht: eigene Intersectoren für Box und Curve, und der Slot, an dem ein Render-Shader eine sichtbare Tabelle liest, `DrawInput { cause: Slot }`.

## Raytracing rendert ein Bild: ein fertiger Beleg (2026-12-15)

Das oben sind Probes und Statusbits. Das Folgende ist ein Bild. Im grafischen Terminal des Gasts läuft Blender 4.2.23 LTS Cycles mit nur der virtuellen GPU (`AMD - GeForce RTX 5060 Ti`, Metal) und rendert Bitterlis Barbershop-Innenraum bei 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, und der SHA-256 des Artefakts stimmt an beiden Enden.

Die Spiegelungen, die Glasbrechung, das Farbstreuen aus mehrfachen Sprüngen und die weichen Schatten in diesem Bild kann ein Rasterizer nicht erzeugen. Ein Bild genügt, um zu zeigen, dass die Raytracing-Kette bis zum Rendern trägt, ohne sich auf eine Probe zu stützen. Der genaue Befehl, die Terminal-Ausgabe, die Bildschirmfotos auf der Host-Seite, Hashes und Geltungsbereich stehen in [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Barbershop-2K-Render: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, virtuelle Metal-GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Grafisches Terminal im Gast: der exakte Befehl und die Startzeit 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![Dasselbe Terminalfenster: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![Die Vorschau des Gasts öffnet barbershop_2k.png, Dateiname in der Titelleiste sichtbar](docs/proof/raytracing-barbershop/preview.jpg)

| Punkt | Wert |
| --- | --- |
| Renderer | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles Pfadverfolgung |
| Gerät | virtuelle GPU, `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4 |
| Szene | Bitterli Barbershop, 1819 Objekte / 559,267 Dreiecke |
| Ausgabe | 2560×1440, 128 spp, `max_bounces=12`, entrauscht |
| Dauer | `RENDER_SECONDS 115.78` (Sampling-Phase `Time: 01:55.58`) |
| Datei | `barbershop_2k.png`, 4,597,878 Bytes, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

Der Geltungsbereich ist weiter diese eine QEMU-+-reims-vgpu-Konfiguration. Die schwerere offizielle Szene `loft.blend`, 561 MB, erreicht auf dieser Maschine eine Spitze von 8.8 GB, über die 7.7 GB VRAM hinaus, und hängt bei `Sample 0/128`. Die Karte hält die Szene nicht, und das hat nichts damit zu tun, wie das Raytracing umgesetzt ist: derselbe Treiber rendert Barbershop normal. Es ist im Belegdokument festgehalten.

## Gleicher Puffer, erst die Vertices per blit schreiben, dann bauen: behoben am 2026-12-12

Das war als echte Lücke notiert. Die Messung zeigte zwei Ursachen übereinander. Erstens lief es zu früh: ein Bau ist eine Sofortnachricht des Kontrollrings, also baute er beim Empfang einen eigenen Command Buffer, reichte ihn ein und wartete auf einen Fence, während der blit erst beim `commit` des Clients eingereicht wird. Zweitens wurden die Vertices an der falschen Stelle gelesen: die CPU-Zuordnung des Client-Puffers wird von der GPU nie zurückgeschrieben und bleibt lauter Nullen, und die Kopie auf der Geräteseite stimmt nur, wenn der Bau spät genug kommt.

Der Fix hält den Bau an (`PendingBuild`) und spült ihn nach dem `finish_command_buffer` des folgenden Command Buffers aus. Vertices kommen bevorzugt aus der Kopie per `vkCmdCopyBuffer` auf der Geräteseite; CPU-Bytes werden nur direkt verwendet, wenn die Client-Zuordnung wirklich Nicht-Null-Daten enthält, also von der CPU selbst geschrieben wurde. Die Barriere nach der Kopie bekommt `SHADER_READ`, der CPU-Direktpfad `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Gemessen nach dem Fix: `mtas_stream` (gleicher Puffer blit→build) von `-1.000` auf `1.000`, `mtas_stream2` und `mtas_stream3` genauso. `mtas_stream4`, `mtas_stream5`, `mtas_query` und `mtas_inst` (`INSTANCE_PROVEN`) zeigen keinen Rückschritt. Das Host-Log passt: vor dem Fix `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, danach liest dieselbe Probe `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

Die Intersection-Function-Tabelle wurde am 2026-12-12 vollständig, siehe den Absatz oben und Abschnitt 8 des Dokuments. Zwei Grenzen bleiben in der Übersetzungsschicht, die zweite ist halb erledigt: `air.intersection` lässt sich jetzt dekodieren und eine Intersection-Funktion als Bibliotheksfunktionseintrag registrieren (`box_isect` misst `kind=BoundingBox params=5`), aber die Laufzeitverteilung ist nicht geschrieben, das Trefferverhalten bleibt wie vorher. BUILD in den Kommandostrom des Gasts einzubauen, die Familie `RGFX_OP_*ACCEL*`, ist jetzt eine Leistungsaufgabe und keine semantische Lücke mehr.

Eines muss klar gesagt werden. Der Gast-Quellcode in `overlay/guest` ist ein Stand vom 12-08, älter als das ausgelieferte Paket. Ein Neubau damit über `make bundle` traf kein einziges Dreieck (`HIT_DISTANCE: -1.000`), das Zurücklegen des Originalpakets brachte sofort `1.000` zurück. Die ausgelieferte Fähigkeit ist also durch das Binärpaket definiert, und der Instanzzweig im Overlay ist ungeprüfter Experimentcode. Belege Punkt für Punkt und Reproduktionsbefehle stehen im Abschnitt „Raytracing“ von [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## Wie man dieses Overlay benutzt

`overlay/` bildet den Upstream-Baum eins zu eins ab: 93 Dateien, 8.02 MB, entweder von uns geändert oder am 2026-12-12 von Upstream übernommen, siehe Abschnitt 7 von `docs/build.md`. Über einen Upstream-Checkout kopieren und bauen wie im Upstream-README.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # der QEMU-Build, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# dasselbe unter Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

Das sind VOLLSTÄNDIGE Dateiaustausche, keine Patches. Wo eine Änderung in einer Datei gelandet ist, unterscheidet sich diese Datei von Upstream, also bringt das Kopieren der ganzen Datei die Änderung ein.

### Dateiliste

| Bereich | Dateien |
| --- | --- |
| Metal-Treiber im Gast | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Vulkan-Backend | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, dazu `rt_platform.rs` |
| Plattformkern | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| Wire-Protokoll des Geräts | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Kommando-Dekodierung im Gast | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, dazu `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### Woher diese Liste kommt

Der Baum wurde am 2026-12-08 um 02:xx entpackt, 1,973 Dateien tragen diesen Zeitstempel. Dateien mit späterer Änderungszeit wurden danach angefasst: damals 40, davon `dist3.log` weggelassen, ein verstreutes Build-Log. Die Raytracing-Runde berührte einige mehr, und die Übernahme von Upstreams Fensterverhältnis- und Icon-Modulen am 2026-12-12 fügte Kopien von 44 Dateien hinzu, das Overlay hat jetzt 93 Dateien, 8.02 MB. Eine Änderungszeit sagt nur, dass eine Datei geschrieben wurde, nicht dass der Inhalt von Upstream abweicht. Das Overlay komplett zu kopieren ist sicher, unveränderte Dateien kommen identisch zurück. Für einen Diff nach Hunks bräuchte man den Upstream-Baum beim selben Commit, und das haben wir nicht gemacht.

## Build-Artefakte (Release-Anhänge)

`overlay/` ist Quellcode. Build-Produkte gehen nicht in git, sie liegen in den Releases dieses Repositorys. Diese Dateien sind nicht Upstreams Veröffentlichung; wir haben sie gebaut, indem wir `overlay/` über Upstream-Quellcode kopiert haben. Upstream haftet für den Quellcode und nicht für diese Dateien.

| Anhang | Größe | Was es ist |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | QEMU, neu gelinkt gegen die aus diesem Repository gebaute `libreims_vgpu.a` (`--target-list=x86_64-softmmu`, `--disable-werror`). Diese Maschine läuft damit, und die Raytracing-Treffer kamen von ihr. Neu gelinkt am 2026-12-13 18:35: Raytracing Punkt zwei, der eigene Pufferkreis der Intersection-Funktionen; Punkt drei, der Triangle-Intersector auf der Maschine aufgerufen; Punkt vier, Strahlen im Render-Pipeline senden, `supportsRaytracingFromRender` auf Grund der Probe-Belege auf true gesetzt; dazu eine Compile-Regression behoben, verursacht durch ein zusätzliches Argument an der Aufrufstelle des Box-Intersectors, wenn kein eigener Puffer da ist. Alle vier Probes PASS. |
| `reims-graphics.bundle.zip` | 880,081 B (2,491,536 B entpackt) | Das Metal-Treiberbundle für den Gast, unsigniert, kommt nach `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (nicht angehängt) | 295,269,924 B | Statische Bibliothek, nötig zum Neulinken von QEMU, dazu `lib/pkgconfig/reims-vgpu.pc` und `include/reims_vgpu.h` (76,896 B). Nach `docs/build.md` selbst bauen; auf Anfrage wird sie hochgeladen. |
| `libreims_vgpu.dll` (nicht angehängt) | 179,615,744 B | Derselbe Code als DLL, für den direkten Gebrauch im Host-Prozess. Ebenfalls selbst bauen oder anfragen. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B (56 MB entpackt) | Ein Snapshot des ganzen Quellbaums, der die Dateien oben erzeugt hat, 2,017 Dateien, Build-Verzeichnisse entfernt. Er erfüllt die GPL-Quellcodepflicht. |

Wo der zugehörige Quellcode liegt, hat sich geändert. Zuerst nahmen wir an, die Artefakte seien ein Upstream-Master-Commit plus `overlay/`. Am 2026-12-12 haben wir Upstream geholt und Datei für Datei verglichen, die Annahme hielt nicht.

- Upstream-HEAD war damals `e9ac43bc` (12-11). Gegen diese Basis unterscheidet sich unser Baum im Quellbereich in 201 Dateien mit anderem Inhalt, dazu 24 Dateien, die Upstream hat und wir nicht.
- `overlay/` enthält 93 Dateien. 48 stammen aus der Raytracing-Runde, 47 davon anders als Upstream, 1 identisch. Die anderen 45 wurden am 2026-12-12 in zwei Chargen von Upstream übernommen: `de3b20bd`s Fensterverhältnis-Umsetzung und ihr Icon-Modul, 41 Dateien, und `a6db15eb`s Deckelung des Shared-Pools nach Gast-RAM, mit `pool.rs`, `pool/takes.rs` und `pool/tests.rs`. Die restlichen rund 150 abweichenden Dateien sind nicht unsere Änderungen; dieser Baum selbst ist eine andere Version als Upstream heute.
- Wir haben außerdem die 323 Upstream-Commits zwischen 12-06 und 12-09 einzeln verglichen. Der kleinste Unterschied war immer noch 225 Einträge, 202 geändert und 23 gelöscht. Kein Upstream-Commit stellt diesen Baum wieder her.

Diese Binärdateien gehören also zu einem am 2026-12-08 um 02:xx entpackten Quellbaum plus dem jetzigen `overlay/` (93 Dateien). Er gleicht keinem Upstream-Commit, deshalb schreiben wir kein schmuckes „Upstream-Commit X plus Overlay“. Der zugehörige Quellcode ist der Release-Anhang `reims-vgpu-source-snapshot-20261208.zip`: 2,017 Dateien, 56 MB, mit entferntem `vendor/`, `target/` und `build/` und allem anderen wie es war. Entpacken, `overlay/` komplett darüber kopieren, und was man baut, sind diese Binärdateien. Wie man baut, steht in [docs/build.md](docs/build.md).

Die QEMU-Seite ist davon unberührt und lässt sich festnageln. Basis `c143c2f437a0c6388bc90091aab8518624ec1b9f`, und dieses Repository hat kein Zeichen QEMU-Quellcode geändert: `git status --porcelain` zeigt nur `?? build-reims/`, und `git diff HEAD --stat` ist leer. Also Upstream-QEMU-Quellcode unverändert nehmen.

Lizenz. Upstream-Code wird unter GPL-2.0-or-later oder LGPL-3.0-or-later weitergegeben, der Empfänger wählt, das Urheberrecht liegt bei den Upstream-Autoren. Die QEMU-Seite ist GPL-2.0-or-later. Die GPL verlangt, dass der zugehörige Quellcode bei der Verteilung von Binärdateien verfügbar ist, und `reims-vgpu-source-snapshot-20261208.zip` ist dieser Quellcode, also ist die Kombination konform und Upstream-Quellcode muss nicht ins git-Repository.

## Host-Skripte

In diesem Aufbau gab es kein SSH, und das QEMU mit `-display none` hatte kein `hostfwd` und kein gemeinsames Verzeichnis. Diese Skripte waren der einzige Weg, es zu bedienen.

| Skript | Zweck |
| --- | --- |
| `scripts/launch-qemu.cmd` | der QEMU-Befehl, den diese Maschine tatsächlich fährt: WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` 2560x1440, User-Netzwerk. Die Pfade darin, `D:\ReimsVMs` und der QEMU-Ort, sind die dieser Maschine; ändern. |
| `scripts/qmp.ps1` | schickt einen QMP-Befehl über den Unix-Socket (`-Socket`), etwa `screendump` |
| `scripts/qmpseq.ps1` | eine ganze QMP-Sitzung: Bildschirmfoto, dann Tasten einzeln nach qcode alle 120ms, oder einen Textblock tippen |
| `scripts/vmclick.ps1` | schickt `WM_MOUSEMOVE`, `WM_LBUTTONDOWN` und `WM_LBUTTONUP` an das QEMU-Fenster, um im Gast zu klicken, Koordinaten aus dem Gast-Framebuffer |
| `scripts/vmtype.ps1` | tippt Text Taste für Taste in den Gast, Großbuchstaben und Zeichen über Shift-Kombinationen |
| `scripts/vmdrag.ps1` | zieht ein Fenster im Gast |

`vmclick.ps1` existiert, weil die eingebaute Mausinjektion von QMP hier nicht funktioniert. Jedes `input-send-event` mit `btn` oder `rel`/`abs` gibt `{"return": {}}` zurück, und der Gast bewegt sich nicht und sieht keinen Klick. Die Tastatur über QMP geht, solange die Ereignisse einzeln kommen; 30 oder mehr auf einmal und Tasten fallen aus. Richtet man den Clientbereich des Fensters eins zu eins am Gast-Framebuffer aus (diese VM ist 2336x1316, Fensterursprung auf dem Bildschirm bei 112,24), entsprechen die geschickten Koordinaten den Gast-Koordinaten.

## Wenn etwas kaputt ist: erst das Log holen

Nicht erst das Symptom beschreiben, sondern das Log geben. Mit einem Log lässt sich die Schicht zeigen, ob Host-Vulkan-Backend, Wire-Protokoll, Gast-Treiber oder die App selbst; ohne eines bleibt nur Raten. Die drei Schritte unten laufen von schnell nach gründlich, gib alle, wenn du kannst.

Schritt eins, das Host-Log. Eine Befehlszeile unter Windows reicht. Das Startskript leitet QEMUs stdout und stderr schon nach `D:\ReimsGo\qemu-launch.log`, das Log ist also immer da. Für feinere Treiberzeilen vor dem Start eine Umgebungsvariable setzen:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace ist am vollständigsten, aber riesig
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log` anhängen. Ist die Zeit vom Nachstellen bis zum Fehler kurz, ist das ganze `qemu-launch.log` besser.

Schritt zwei, das Gast-Log, eines von zwei wählen. Am wenigsten Aufwand, eine Datei zum Schicken, braucht das Admin-Passwort:

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Nur Text, kein Paket:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` ist eine einzelne Datei, als Anhang schicken. `rgfx-client.log` ist reiner Text, leicht in die Nachricht zu kopieren.

Schritt drei, der Befehl selbst. Bei jedem Render-, Probe- oder App-Nachstellbefehl `2>&1 | tee run.log` anhängen, dann bleiben Log und exakter Befehl zusammen. Wie beim Raytracing-Beleg dieses Repositorys liefert ein Befehl beides, was der Befehl war und was das Ergebnis war:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

Diese vier mitbringen, und Rückfragen hören meist auf:

1. Konfiguration, die Ausgabe von `system_profiler SPDisplaysDataType` im Gast (GPU-Name, Metal-Version, VRAM), dazu CPU, RAM und Windows-Version des Hosts;
2. `host-tail.log` oder das ganze `qemu-launch.log`;
3. `rgfx.logarchive` oder `rgfx-client.log`;
4. Nachstellschritte, jeder Befehl vom Boot bis zum Fehler, auf die kleinste mögliche Szene reduziert, denn eine kleinere Szene findet sich schneller.

Mit allen vier sind die meisten Probleme in einem Durchgang gefunden. Ohne Logs bleibt nur Versuch und Irrtum, der langsamste Weg für beide Seiten.

## Grenzen

- `vendor/qemu` ist nicht hier; es ist das Upstream-Submodul.
- Keine Binärdateien eingecheckt: das macOS-Disk-Image, QEMU-Build-Produkte und Toolchains bleiben draußen, und die wenigen großen Dateien, die gebaut werden, liegen nur in Release-Anhängen.
- Ein Host, eine GPU, ein macOS-Build. Die Zahlen sind auf dieser Maschine gemessen, und die im Text genannte Schwankung ist zwischen wiederholten Läufen darauf, nicht über Maschinen hinweg.
- Geekbench 6 und Geekbench 7 sind nicht vergleichbar; Details auf der Benchmark-Detailseite.

## Lizenz

Die Dateien unter `overlay/` sind Upstream-Arbeit, weitergegeben zu den Bedingungen des Projekts: GPL-2.0-or-later oder LGPL-3.0-or-later, der Empfänger wählt, Urheberrecht bei den Autoren. Siehe Upstreams `LICENSE` und `LICENSES/`. Die hier geschriebenen Dokumente und Skripte stehen unter denselben Bedingungen. Metal und macOS sind Marken von Apple Inc.; dieses Repository steht in keiner Verbindung zu Apple Inc. oder den Autoren von reims-vgpu und wird von ihnen nicht unterstützt.
