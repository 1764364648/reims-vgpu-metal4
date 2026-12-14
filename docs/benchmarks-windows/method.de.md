Languages: [中文](method.md) · [English](method.en.md) · [日本語](method.ja.md) · [한국어](method.ko.md) · **Deutsch** · [Español](method.es.md) · [Français](method.fr.md)

# Installation, Start und Test

Dieses Dokument ist für Leute geschrieben, die dieses Repository haben und sich selbst eine Maschine installieren und einmal laufen lassen wollen. Der Installationsteil gibt nur den kürzesten Weg, Details stehen in `docs/build.md`. Der Testteil nimmt Geekbench als Beispiel und gibt reproduzierbare Befehle.

## 0. Das Ganze besteht aus drei Teilen

1. **Host-Bibliothek** `libreims_vgpu.dll` / `libreims_vgpu.a` plus Header `reims_vgpu.h`: Hier sitzen das Grafikgerät und das Vulkan-Backend.
2. **QEMU**: ohne Quellcodeänderung, linkt nur die obige Bibliothek und kennt das Gerät `reims-graphics-pci`.
3. **Gast-Treiber-Bundle** `reims-graphics.bundle`: wird in einen Systempfad des macOS-Gasts installiert und ersetzt Apples Grafiktreiber.

Die drei Teile müssen zusammenpassen: Bibliothek und QEMU werden gegen dieselbe `reims_vgpu.h` gebaut, das Bundle spricht dasselbe Wire-Protokoll, und wenn einer davon die Version wechselt, müssen die anderen beiden mitziehen (genau das ist der `struct_size`-Versionswächter aus Abschnitt 3 von `docs/build.md`).

## 1. Installation: drei Schritte

### 1.1 Host-Bibliothek und QEMU bauen (auf dem Host)

```powershell
# Host-Bibliothek: Artefakte landen in target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <Ihr reims-vgpu-Quellverzeichnis>
```

```bash
# QEMU: die eben gebaute Bibliothek linken, nur das exe bauen
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Beide Skripte setzen ihren eigenen `PATH`, prüfen die ABI-Flächen und verifizieren die Artefaktgrößen. Die handgeschriebenen Befehle und die Stolperfallen (`--disable-werror` ist Pflicht) stehen in Abschnitt 1 und 2 von `docs/build.md`.

### 1.2 Gast-Treiber installieren (im Gast)

```bash
cd <Repo>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s` muss `SAME` ausgeben. Auf diesem Pfad meldet `codesign` `Operation not permitted`; auch unsigniert lädt es, ignorieren Sie das.

### 1.3 Prüfen, ob es installiert ist

Nach einem Neustart des Gasts erscheint im Host-Fenster ein Desktop und in den `Systeminformationen` ist die GPU kein Apple-Modell mehr — dann sind alle drei Teile verbunden. Wenn nichts erscheint, schauen Sie zuerst in das Host-Log (`qemu-launch.log`, Pfad aus der Umleitung im Startskript) und ziehen dann einen Lauf mit `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`.

## 2. Die virtuelle Maschine starten

Die Startparameter sind in `scripts/launch-qemu.cmd` eingefroren, die wichtigsten:

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**Zur CPU (wichtig):**

- Der Modellname in `-cpu` muss ein Intel-Name sein (hier `Skylake-Client-noTSX-IBRS` plus eine Reihe von Feature-Bits), sonst akzeptiert macOS diese Maschine nicht. **Das ist aber nur der Name, den das System zu sehen bekommt, nicht Ihre physische CPU** — tragen Sie dort nicht Ihr eigenes Modell ein.
- **Fügen Sie kein `model-id=…` hinzu.** Damit zeigt der Gast in „Über diesen Mac" und die Benchmark-Ergebnisseite diese Zeichenkette wörtlich an, was wie „die CPU dieser virtuellen Maschine ist XX" klingt und Leser in die Irre führt; das ursprüngliche Startskript hatte es, inzwischen ist es entfernt. Wenn Sie etwas schreiben, dann den echten Namen Ihrer Maschine, nicht den eines anderen.
- `-smp 6` ist „wie viele vCPUs der Gast bekommt", ändern Sie es nach Ihrer physischen Kernzahl. Der Wert beeinflusst die Punktzahl, also nach einer Änderung neu messen und niemals Bedingungen in einer Tabelle mischen.

Die übrigen Parameter (OVMF, OpenCore, Platten, SMBIOS) sind das Minimum, damit macOS hochkommt; ersetzen Sie die Pfade durch Ihre eigenen. Die aktuellen Parameter haben **kein gemeinsam genutztes Verzeichnis** (kein virtiofs / 9p), Gast und Host können Dateien also nur über das Netzwerk austauschen.

## 3. Geekbench im Gast installieren

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# erwartete Content-Length = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

Die offizielle Seite `geekbench.com/download/mac/` liefert in manchen Netzen 403, deshalb ist der CDN-Direktlink oben stabiler. Geekbench 7 geht genauso, nur die Versionsnummer im Link ändern.

## 4. An den zwei Dialogen beim Erststart vorbei

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # AgreedToEULA = 1 sollte sichtbar sein
```

Erscheint trotzdem ein Willkommens-/Lizenzfenster, klicken Sie **Later** und nutzen die kostenlose Version; das beeinflusst die Punktzahl nicht.

## 5. Benutzung: einen Lauf starten

Über die Oberfläche:

1. Auf die GPU-Seite gehen, `GPU API` von `OpenCL` auf `Metal` umstellen.
2. `Run GPU Benchmark` klicken.

Das Kommandozeilen-Äquivalent:

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

Ein Lauf dauert etwa 60 Sekunden, das Abschlusslog sieht so aus:

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. Wie man das Ergebnis liest und herausholt

- **Nur Zahlen von derselben Maschine, demselben Build und denselben Startparametern zählen.** Andere vCPU-Zahl, andere macOS-Version, andere Treiberversion heisst andere Bedingungen und darf nicht in einer Tabelle verglichen werden.
- **Eine hochgeladene Ergebnisseite ist kein Hardwarbeweis**: Modell und CPU-Name auf dieser Seite sind das, was der Gast beim Hochladen selbst gemeldet hat, und haben nichts mit der echten Hardware des Hosts zu tun; für öffentliche Zitate genügen Punktzahl und Bedingungen.
- Der Gast hat kein gemeinsam genutztes Verzeichnis, Bilder oder Logs also über das Netz herausziehen (im Gast ssh oder scp starten) oder einfach das Host-Fenster abfotografieren.
- Nach einem Lauf mindestens vier Dinge festhalten: Punktzahl, `-smp`-Wert, Treiber-/QEMU-Version und macOS-Version.
