Languages: [中文](compile-cache.md) · [English](compile-cache.en.md) · [日本語](compile-cache.ja.md) · [한국어](compile-cache.ko.md) · **Deutsch** · [Español](compile-cache.es.md) · [Français](compile-cache.fr.md)

# Compile-Cache: kein Kaltkompilieren mehr nach jedem Neustart

## Das Problem

Sponza 2K / 256 spp braucht in der virtuellen Maschine etwa 80 Sekunden, aber der erste Lauf nach jedem Neustart über 240 Sekunden. Die zusätzliche Zeit geht komplett in die Shader-Kompilierung. Das Rendern selbst ist nicht der Engpass.

## Drei Ursachen

**1. Das Startskript hat den Cache selbst weggeschoben.** `restart.ps1` benannte vor jedem Start `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` komplett in `rt-old-75` um, womit `stages/` (Compiler-Artefakte) und `pipelines-<UUID>` (Treiber-Pipeline-Cache) mit weggeworfen wurden — also jedes Mal Kompilieren von Null.

**2. Die Quota-Formel des Upstream-Windows-Branches war fehlerhaft.** In `os/compile_helper/windows.rs`:

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged` ist die committete Last (inklusive Pagefile, gemessen 43,2 − 6,5 = 36,7 GB) und damit größer als der physische Speicher von 31,2 GB, sodass `ullTotalPhys.saturating_sub(charged)` auf 0 sättigt. Die Folge: room = 0 MiB, cap = 0 MiB für den Helper, der beim Start sofort mit `OverRoom { bytes: 1208320, cap: 0 }` abgeschossen wurde; alles fiel auf Direktkompilieren im Hauptprozess zurück, Kaltlauf 325 Sekunden.

Als Subtrahend wird nun das Commit-Limit (gesamtes Pagefile) verwendet:

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room wird 4832 MiB, cap 3072 MiB, alle zehn Helper beenden sich normal (Spitze 1560 MiB).

**3. Das Sitzplatzkontingent reichte nur für einen Helper.** `seat_cap` wurde von `(0, Some(room)) => ceiling.min(room)` auf `Some(room) => ceiling.min(room / 2)` geändert, damit zwei Helper nebeneinander sitzen können. In der Messung blieb der Zähler `takes a seat beside` bei 0 (der Gast wartet synchron auf die Rückkehr von `newComputePipelineState`, der Host hält immer nur ein SPIR-V), die Parallelisierung griff also nicht — die Änderung selbst ist aber harmlos und bleibt.

## Daten

| Situation | Dauer |
| --- | --- |
| Direktkompilieren, Quota-Fehler unkorrigiert (cap 0) | 325 s |
| Helper-Kette, erster Kaltfülllauf nach Quota-Korrektur | 324,81 s |
| gleiches exe, zweiter Lauf (Cache warm) | 83,66 s |
| erster Lauf nach Neustart mit geändertem Stamp | 84,58 s |
| nochmals verifiziert | 98,80 s |
| jüngster Kaltfülllauf | 101,84 s (Sample0 6,57 s) |

Aufschlüsselung je Stage (stages gelöscht, Treiber-Cache behalten): zehn Füllläufe zusammen 4,84 s, davon device (NVIDIA-ISA-Kompilierung) 0,56 s, compile (metal2vulkan baut SPIR-V) 1,58 s, Rest (Helper-Start/Pipes/Schreiben) etwa 2,7 s; ein Sample mit weight 514780 insgesamt 613 ms, mit weight 190132 insgesamt 362 ms.

Fazit: der erste Fülllauf kostet etwa 100 Sekunden (inklusive Helper-Start), danach liegt der erste Lauf nach einem Neustart derselben Version stabil bei 85–100 Sekunden, das reine Rendern bei etwa 80 Sekunden. Die verbleibende Lücke ist vor allem die erste ISA-Kompilierung auf Treiberseite, daran ist nichts zu ändern.

## Skriptänderungen

`scripts/restart-cache.ps1`:

- Die Änderungszeit von `opencore.qcow2` dient als Stamp; bleibt die Version gleich, bleibt das `rt`-Verzeichnis erhalten (kein `rt-old-75` mehr).
- Beim Behalten werden `stages/` und `pipelines-*` nach `rt-cache-backup` aufgefrischt.
- Wird das `rt`-Verzeichnis gelöscht oder fehlt es, wird aus dem Backup wiederhergestellt und dann gestartet.
- Nur ein neues exe löscht den Stage-Cache nicht; erst ein geändertes opencore gilt als neue Version.

## Cache-Paket

`stages/` 10 Dateien 32 MB + `pipelines-<UUID>` 4 MB, komprimiert 35 MB:

https://aka.doubaocdn.com/s/h7DMGa7x3i

Einfach nach `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\` entpacken und die erste Kaltkompilierung entfällt. `pipelines-*` ist an GPU-UUID und Treiberversion gebunden und wird nach Kartenwechsel oder Treiberupdate automatisch ungültig (kein Absturz, nur einmal neu kompilieren); `stages/` ist inhaltsadressiert und rechnerübergreifend nutzbar.

## Patch

`patches/compile-cache.patch` an zwei Stellen, für `crates/reims-vgpu-vulkan`:

```
git apply -p1 patches/compile-cache.patch
```

Danach mit `cargo xtask dist` neu bauen und exe sowie `reims-vgpu-compile.exe` ersetzen.
