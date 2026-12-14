Languages: [中文](build.md) · [English](build.en.md) · [日本語](build.ja.md) · [한국어](build.ko.md) · **Deutsch** · [Español](build.es.md) · [Français](build.fr.md)

# Bauen und Veröffentlichen

Dieses Repository enthält nur Quellcode-Patches und Dokumentation. Binärdateien kommen nicht in git: ein einzelnes Artefakt ist 179 MB bis 295 MB groß, das ist nichts für git.

## Toolchain (auf diesem Rechner verifiziert)

- Rust `nightly-2026-11-03`, Windows-Ziel `x86_64-pc-windows-gnullvm` (siehe `rust-toolchain.toml`)
- `C:\msys64\clang64\bin` muss im `PATH` liegen; von dort kommen `clang`, `lld`, `ninja`, `meson`
- Die Standard-msvc-Toolchain funktioniert nicht, sie bricht mit `linker link.exe not found` ab

## 1. Host-Bibliothek bauen

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

Die Artefakte liegen in `target\dist-vulkan\`: `lib\libreims_vgpu.a` (295.011.564 B), `lib\libreims_vgpu.dll` (179.436.544 B), `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

## 2. QEMU bauen (ohne Quellcodeänderung)

Auf der QEMU-Seite ist kein Code zu ändern: `hw/display/reims-graphics-pci.c` benutzt einfach die `reims_vgpu.h`, auf die pkg-config zeigt. Sobald der Bibliotheks-Header die Flächen für Fensterverhältnis und Scanout-Callback trägt, kompiliert es.

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

Zwei Stolperfallen:

- `-Werror` stirbt an `atfork_depth set but not used` in `util/rcu.c`, `--disable-werror` ist also Pflicht
- Ein vollständiges `ninja` bleibt an einem nicht deklarierten Windows-`pread` in `tests/qtest/pflash-cfi01-test.c` hängen, das hat mit dem Hauptprogramm nichts zu tun; nur das exe-Ziel bauen

## 3. ABI-Hinweis (wichtig)

`RvgGraphicsCallbacks` und `RvgWindowConfig` benutzen beide `struct_size` als Versionswächter. Diese Version ergänzt drei Flächen:

- `RVG_WINDOW_RATIO_STEP_MAX` (256)
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written` (`RvgGraphicsScanoutWrittenFn`)

Bibliothek und QEMU müssen daher als Paar gegen dieselbe `reims_vgpu.h` gebaut und gemeinsam ersetzt werden, sonst stimmen die Größen nicht überein und die Erzeugung wird abgelehnt.

## 4. Binärveröffentlichung

Als GitHub-Release-Anhänge, nie in git: `libreims_vgpu.a` (zum statischen Linken von QEMU), `libreims_vgpu.dll`, `qemu-system-x86_64.exe` (255.746.048 B).

## 5. Installation des Gast-Treibers

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Danach mit `cmp -s` prüfen. Auch unsigniert lädt es (auf diesem Systempfad meldet `codesign` `Operation not permitted`).

## 6. Einmal-Skripte

Die beiden Abschnitte oben sind als Skripte eingefroren, beide auf diesem Rechner tatsächlich ausgeführt und verifiziert:

- `scripts/build-lib.ps1` — setzt `PATH`, ruft `xtask dist` auf, prüft die vier Artefakte, kontrolliert die drei neuen API-Flächen im Header
- `scripts/build-qemu.sh` — prüft die ABI, führt configure aus (mit `--disable-werror`), baut nur das exe-Ziel

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Erwartete Ausgabe: für die Bibliothek vier Zeilen, darunter `OK lib\libreims_vgpu.a 295011564 B`; für QEMU `ABI 检查通过` (ABI-Prüfung bestanden), `ninja: no work to do` und ein `255746048 B` großes exe.

## 7. Die am 2026-12-12 aus dem Upstream übernommene Fensterverhältnis-Implementierung

Im Upstream gab es zwei Dinge, von denen wir nur die Deklaration kopiert hatten, nicht die Implementierung. Diesmal wurde die echte Implementierung übernommen:

- Fenster in ganzzahligen Schrittverhältnissen halten: Upstream `de3b20bd` (32 Dateien, +2.879 Zeilen). Übernommen wurde der Baum zu diesem Commit, insgesamt 38 Dateien; Geometrie, alle nativen Backends und `shape_checks` von `crates/reims-vgpu-window` wurden ersetzt.
- Scanout beim Start bei Dirty-Writes neu zeichnen: Die Implementierung aus Upstream `ddf1b04f` existiert im Baum von `de3b20bd` **nicht** (zwei Branches, der letztere wurde nie in den ersteren gemergt). Deshalb blieb nur die Deklaration `scanout_written` erhalten (`reims_vgpu.h` Zeile 397, `graphics.rs` Zeile 333), damit QEMU kompilieren und den Callback registrieren kann; die Neuzeichen-Logik auf der Host-Seite ist weiterhin leer.

Zwei Stellen, an denen die Übernahme weh tat:

1. In `reims-vgpu-window/src/lib.rs` stand `mod icon;` ohne Datei dahinter — das Icon-Modul kam im Upstream erst am Abend des 12-08 dazu, also wurden `src/icon.rs` und `icon/*.png` mit übernommen.
2. Nimmt man `crates/reims-vgpu/src/graphics.rs` direkt in der Fassung `de3b20bd`, referenziert es `refused::Cause`, `limit_host_memory` und `Pool::new(guest_ram)`, die unser Baum noch nicht hatte (das sind die Speicheränderungen nach 12-08 22:31), und kompiliert nicht. Übernommen wurde schließlich die Fassung `8b6ad7bb` (12-07 17:13): `copy_counts` existiert dort schon, die Speicheränderungen sind noch nicht da, es kompiliert. `graphics/tests.rs` stammt aus derselben Fassung.

Verifikation (nach Austausch des exe im Laufverzeichnis, neu gebaut und auf demselben macOS-Gast ausgeführt):

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

Bibliotheksartefakte: `libreims_vgpu.a` 295.267.008 B, `libreims_vgpu.dll` 179.622.400 B, `reims_vgpu.h` 76.896 B; QEMU neu gelinkt mit 255.936.512 B.

## 8. Am 2026-12-12 zusätzlich übernommen: „Shared-Pool durch Gast-RAM begrenzen"

Upstream `a6db15eb` (12-08 22:31, `:bug: Bound the guest''s Shared pool by the guest''s RAM`, 16 Dateien / +312 −97) löst ein sehr konkretes Problem: Die Reichweite des Pools war vorher „alle Speicher-Heaps der GPU zusammengezählt", auf dieser Maschine **23.843 MiB**; der Treiber lehnte nicht ab, also konnte ein Gast mit 8 GiB den Host-Speicher durchfressen (Upstream hat auf einer RTX 2080 gemessen, dass ein Gast mit 8 GiB 23,7 GiB host-visible bekam und der OOM-Killer schließlich die VM tötete). Nach der Änderung ist die Reichweite `min(Summe der Heaps, Gast-RAM)`, Anfragen darüber werden als „kein Platz in der Reichweite" abgelehnt, und das Gast-Bundle fällt auf nil zurück.

Art der Übernahme: sechs Dateien — `pool.rs`, `pool/takes.rs`, `pool/tests.rs`, `graphics/tests.rs`, `decode/managed.rs`, `decode/fuzz.rs` — komplett aus dem Upstream; `graphics.rs` lässt sich nicht komplett überschreiben (unsere Fassung ist `8b6ad7bb`, 12-07 17:13), dort wurden vier Stellen von Hand gemergt:

1. `pool_range` bekommt einen Parameter `guest_ram: Option<u64>`, `room.sized(heaps, guest_ram)`, der Warntext wird zu „the pool may take";
2. die Berechnung von `guest_ram` wandert von vor `device_info` nach `memory_heaps` (weil der Pool sie braucht);
3. das Startlog des Pools gibt zusätzlich `at most the guest's N MiB of RAM` aus;
4. `Pool::new(range, guest_ram, host, now, source)` bekommt einen Parameter mehr.

Der Header blieb unangetastet (der Upstream änderte diesmal nur Kommentare, kein einziges ABI-Byte), also ist auf der QEMU-Seite nichts zu ändern.

Die Verifikation lief über einen einmaligen Start mit `REIMS_VGPU_LOG=error,reims_vgpu::graphics=info` (das tägliche Skript läuft auf error-Level und zeigt keine info-Zeilen); die Pool-Zeile lautet:

```
pool: 8192 MiB of guest addresses at 0xac0000000, of 742400 MiB the host can give,
      for the GPU's 23843 MiB of memory heaps, at most the guest's 8192 MiB of RAM;
      its blocks are the GPU's own memory
```

Der Pool schrumpfte von 23.843 MiB auf 8.192 MiB. `mtas_query` auf demselben Gast neu gebaut und erneut ausgeführt: `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`, `BUILD_PROVEN: hit the triangle at distance ~1` — Raytracing hat nicht regressiert. Bibliothek `libreims_vgpu.a` 295.269.924 B, `.dll` 179.615.744 B; QEMU neu gelinkt mit 255.929.856 B.

Upstream-Commits aus demselben Paket, die **nicht** übernommen wurden, stehen hier mit Begründung, damit die Diskussion nicht später wiederholt wird:

- `128cd597` (Private-Überlauf durch Gast-RAM begrenzen): erfordert Änderungen an `rt_platform/device.rs` und `DeviceOptions::host_memory_limit`, was genau auf dem Raytracing-Patchpfad liegt; erst den tatsächlichen Pegel nach der Shared-Begrenzung ansehen, dann entscheiden.
- `0e85c35c` (Ablehnungsgrund des Hosts an den Gast durchreichen): erfordert eine Änderung des `PAGES_BUFFER_ADDRESS`-Wire-Headertextes, und QEMU sowie der option ROM müssten folgen; für den Einzelplatzbetrieb fehlt nur der Fehlercode.
- `be188d7e` (autorelease-Leck), `48634183` (bei vollem Pool nicht den falschen Pixel antworten): beides sind Fragen nach „ist das Verhalten richtig, wenn der Pool voll ist", die die Pool-Obergrenze voraussetzen; erst behandeln, wenn es tatsächlich anschlägt.
- `d2794e05` (Pin-Crosstalk über Kontexte hinweg): löst nur aus, wenn zwei Gastprozesse in die Private-Blöcke des jeweils anderen pinnen; Verifikation und Alltag sind Einzelprozess, Einzelkontext.
