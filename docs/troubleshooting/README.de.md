# Wie man fragt, wenn etwas kaputtgeht: erst die Logs holen (drei schnellste Schritte)

**Nicht erst das Symptom beschreiben – erst die Logs.** Mit Logs kann ich sofort sagen, auf welcher Ebene es hängt (Host-Vulkan-Backend / Wire-Protokoll / Gast-Treiber / die App selbst); ohne Logs ist es Raten. Die drei Schritte sind nach Geschwindigkeit sortiert; geben Sie so viele wie möglich.

## Schritt 1: Host-Log (Windows, ein Befehl)

Das Startskript leitet QEMUs stdout/stderr bereits nach `D:\ReimsGo\qemu-launch.log` um, das Log liegt also immer vor. Für ausführlichere Treiberausgaben vor dem Start eine Umgebungsvariable setzen:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 'trace' ist am ausführlichsten und am größten
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Hängen Sie `host-tail.log` an; ist der Abstand zwischen Reproduktion und Fehler kurz, schicken Sie besser das komplette `qemu-launch.log`.

## Schritt 2: Gast-Log (macOS, eine von zwei Varianten)

Am einfachsten, eine einzige Datei zum Verschicken (Administratorpasswort nötig):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Nur Text, ohne Bündel:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` ist eine Datei – direkt anhängen; `rgfx-client.log` ist reiner Text und lässt sich leicht in die Nachricht einfügen.

## Schritt 3: der tatsächlich ausgeführte Befehl

Hängen Sie an jeden Render-, Sonden- oder App-Reproduktionsbefehl `2>&1 | tee run.log` an, dann bleiben Befehl und Ausgabe in einer Datei. Wie beim Raytracing-Beweis in diesem Repo zeigt ein Befehl beides: „was lief" und „was kam heraus":

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## Mit diesen vier Angaben bleibt meist nichts mehr zu fragen

1. Konfiguration: Ausgabe von `system_profiler SPDisplaysDataType` im Gast (GPU-Name, Metal-Version, VRAM) sowie Host-CPU / RAM / Windows-Version;
2. `host-tail.log` oder das komplette `qemu-launch.log`;
3. `rgfx.logarchive` oder `rgfx-client.log`;
4. Reproduktionsschritte: jeder Befehl vom Start bis zum Fehler, möglichst auf die kleinste Szene reduziert (kleinere Szene, schnellere Diagnose).

Mit diesen vier Angaben werden die meisten Probleme in einem Durchgang lokalisiert; ohne Logs bleibt nur Ausprobieren – der langsamste Weg für alle.
