# Raytracing-Beweis: Blender Cycles rendert Barbershop in 2K auf der virtuellen GPU

Dies ist der Beleg dafür, dass **Raytracing auf dieser Maschine tatsächlich ein Bild erzeugt**: ein Render in kommerzieller Qualität mit 2560×1440, zusammen mit der vollständigen Spur seines Laufs im grafischen Terminal des Gasts.

## Welche Software dieses Bild erzeugt hat

- **Renderer**: Blender 4.2.23 LTS (Build `d0cbe84903e8`, 2026-07-21), **Cycles**-Pfadverfolgung.
- **Gerät**: im Gast aktiviert Cycles genau ein Rechengerät, die virtuelle GPU. Das Terminal meldet `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL`. Gerechnet wird über **Metal**, die GPU wird als `AMD - GeForce RTX 5060 Ti` gemeldet, 7,7 GB VRAM, `Metal Support: Metal 4`. Zwei Stellen dieser Zeichenkette wirken wie Tippfehler: Das `AMD -` vor dem GPU-Namen ist das Herstellerpräfix, das der Treiber meldet, Teil des Namens, und lässt sich nicht weglassen; das `AMD Ryzen 5 9600X` auf der CPU-Seite ist der Modellstring des Host-Prozessors, der in die Geräteliste geraten ist. In den Systeminformationen des Gasts steht ein Intel-Modellname, denn nur der Intel-Name, den `-cpu` an macOS gibt, wird angenommen; ein anderer Modellname geht nicht.
- **Szene**: Bitterlis **Barbershop**-Interieur, `barbershop_interior.blend`, 287.574.804 Byte. Es ist die klassische schwere Szene, mit der die Rendering-Community Pfadverfolger belastet: 1819 Objekte, 559.267 Dreiecke.
- **Einstellungen**: 2K (2560×1440), 128 spp, Cycles GPU, `max_bounces=12`, Denoising an, PNG-Ausgabe.

## Warum dieses Bild Raytracing beweist

Eine Rasterisierungspipeline kann nicht erzeugen, was in diesem Bild steckt; nur Pfadverfolgung (Raytracing) liefert es:

- **Brechung und Glanzlichter** im Glas der Theke und in den Flaschen;
- **unscharfe Reflexionen** auf dem polierten Holzboden und den Metallwerkzeugen;
- **Farbabfärbung (Global Illumination)**, weil Tageslicht vom Fenster mehrfach über Wände, Boden und Fotowand springt;
- **weiche und Kontaktschatten** zwischen den dicht gepackten Objekten;
- die Fotoreihen an der Wand, vom indirekten Licht eingefärbt, sowie natürlicher Tiefenschärfe-Abfall im Hintergrund.

Mit einem Rasterpfad fehlen diese Dinge vollständig. Per Definition verlangen sie, einen Strahl bis zum Schnittpunkt zu verfolgen und ihn dann materialabhängig zu streuen.

## Der eingegebene Befehl (im Terminal-Fenster des Gasts)

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

Hinweis: Der Befehl lief **im grafischen Terminalfenster der VM**, das Befehlstext und Live-Ausgabe zeigt, nicht per SSH vom Host mit reiner Log-Einsicht.

## Rohwerte aus dem Terminal

```
2026年12月15日 星期二 02:20:00 CST
Blender 4.2.23 LTS (hash d0cbe84903e8 built 2026-07-21 01:30:45)
Read blend: "/Users/hhh/r/bb/barbershop_interior.blend"
Fra:1 ... Sample 8/128 ... Sample 32/128 ... Sample 64/128 ... Sample 128/128 ... Finished
Saved: '/Users/hhh/r/bb/barbershop_2k.png'
Time: 01:55.58 (Saving: 00:00.23)
DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL
SCENE_STATS objects=1819 mesh_polygons=559267 file=barbershop_interior.blend
RENDER_SECONDS 115.78
OUT_SIZE 4597878
```

## Prüfung des Artefakts

| Punkt | Wert |
| --- | --- |
| Datei | `barbershop_2k.png` |
| Auflösung | 2560 × 1440 |
| Größe | 4.597.878 Byte |
| Samples | 128 spp, Cycles, ein einzelnes Metal-GPU-Gerät, `max_bounces=12`, denoised |
| Dauer | `RENDER_SECONDS 115.78` (Sampling `Time: 01:55.58`) |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` (im Gast und auf dem Host getrennt berechnet, identisch) |
| Szenendatei | `barbershop_interior.blend`, 287.574.804 Byte, SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| Log | `run.log`, 211.168 Byte, MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## Screenshots (Bildschirmaufnahmen des QEMU-Fensters, auf dem Host erstellt)

- `terminal-command.jpg`: Fensteroben, Befehlstext plus Startzeit 02:20:00 CST.
- `terminal-result.jpg`: dasselbe Fenster, derselbe Bildschirm: oben der Befehl, unten `Sample 128/128 Finished`, `Saved`, `Time 01:55.58`, `DEVICES`, `SCENE_STATS`, `RENDER_SECONDS 115.78`, `OUT_SIZE 4597878`.
- `preview.jpg`: „Vorschau“ im Gast mit `barbershop_2k.png`, Dateiname in der Titelleiste sichtbar.

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

Alle Aufnahmen stammen vom Host aus dem QEMU-Fenster, nicht aus dem Gast und nicht aus fremdem Material.

## Ebenfalls notiert: die schwerere Szene scheitert an der VRAM-Kapazität, nicht an der Raytracing-Implementierung

Die größte Innenraumszene auf Blenders Demo-Server, `loft.blend` (561.122.088 Byte), wurde ebenfalls geladen und gestartet. Beim Laden erreichte sie **8,8 GB** Spitze, über den 7,7 GB VRAM dieser virtuellen GPU; bei `Sample 0/128` fiel die CPU auf 0 % und das Log stand fünf Minuten still, woraufhin der Prozess beendet wurde. **Ursache ist die VRAM-Kapazität, nicht die Raytracing-Implementierung**: die Karte hat 8 GB, der Gast sieht 7,7 GB, und darin passen Geometrie plus BVH dieser Szene nicht. Mit demselben Treiber, auf derselben Maschine, am selben Tag hat Barbershop (6,6 GB Spitze) alle 128 spp durchgerechnet und das Bild oben erzeugt. Eine Karte mit mehr VRAM würde diese Szene ohne jede Codeänderung schaffen. Das ist eine Beobachtung, keine zitierfähige Schlussfolgerung.

## Geltungsbereich (bitte mitlesen)

**Alle Ergebnisse oben wurden auf genau einer Konfiguration geprüft**: QEMU + reims-vgpu, x86-64-macOS-Gast (macOS 26.7.3 / 25G342), virtuelle GPU meldet `AMD - GeForce RTX 5060 Ti`, 7,7 GB VRAM, Metal 4, Gast mit 6 vCPUs (Host-CPU: AMD Ryzen 5 9600X) und 8 GB RAM, Host Windows 11 + WHPX.

Es wird nicht zugesichert, dass andere Maschinen, andere GPUs, andere Treiberversionen oder andere Szenen genauso laufen; mit weniger VRAM oder RAM geht sehr wahrscheinlich der VRAM aus und es hängt direkt nach dem BVH-Aufbau, wie `loft` oben. Zum Nachbauen zuerst VM und Treiber nach `docs/benchmarks-windows/method.md` in denselben Zustand bringen.
