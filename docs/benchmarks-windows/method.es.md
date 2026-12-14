Languages: [中文](method.md) · [English](method.en.md) · [日本語](method.ja.md) · [한국어](method.ko.md) · [Deutsch](method.de.md) · **Español** · [Français](method.fr.md)

# Cómo instalar, arrancar y probar

Este documento está escrito para quien tiene este repositorio y quiere montarse una máquina propia y ejecutarla una vez. La parte de instalación da solo el camino más corto; los detalles están en `docs/build.md`. La parte de pruebas usa Geekbench como ejemplo y ofrece comandos reproducibles.

## 0. Esto se compone de tres piezas

1. **Biblioteca del host** `libreims_vgpu.dll` / `libreims_vgpu.a` y la cabecera `reims_vgpu.h`: aquí viven el dispositivo gráfico y el backend Vulkan.
2. **QEMU**: sin tocar el código fuente, solo enlaza esa biblioteca y reconoce el dispositivo `reims-graphics-pci`.
3. **Bundle del driver invitado** `reims-graphics.bundle`: se instala en una ruta de sistema del invitado macOS y reemplaza el driver gráfico de Apple.

Las tres deben ir en pareja: biblioteca y QEMU se compilan contra la misma `reims_vgpu.h`, el bundle habla el mismo protocolo wire, y si una de ellas cambia de versión, las otras dos deben seguirlo (eso es la guarda de versión `struct_size` de la sección 3 de `docs/build.md`).

## 1. Instalación: tres pasos

### 1.1 Compilar la biblioteca del host y QEMU (en el host)

```powershell
# Biblioteca del host: los artefactos quedan en target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <tu directorio de fuentes de reims-vgpu>
```

```bash
# QEMU: enlaza la biblioteca recién compilada, compila solo el exe
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Ambos scripts fijan su propio `PATH`, comprueban las superficies de ABI y verifican el tamaño de los artefactos. Los comandos escritos a mano y las trampas encontradas (`--disable-werror` es obligatorio) están en las secciones 1 y 2 de `docs/build.md`.

### 1.2 Instalar el driver invitado (dentro del invitado)

```bash
cd <repo>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s` debe devolver `SAME`. En esa ruta `codesign` informa `Operation not permitted`; sin firma también carga, ignóralo.

### 1.3 Confirmar que quedó instalado

Tras reiniciar el invitado, si en la ventana del host aparece el escritorio y en `Información del sistema` la GPU ya no es un modelo de Apple, las tres piezas están conectadas. Si no aparece nada, mira primero el log del host (`qemu-launch.log`, ruta indicada por la redirección del script de arranque) y luego toma un arranque con `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`.

## 2. Arrancar la máquina virtual

Los parámetros de arranque están fijados en `scripts/launch-qemu.cmd`; los clave:

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**Sobre la CPU (importante):**

- El nombre de modelo en `-cpu` debe ser de Intel (aquí `Skylake-Client-noTSX-IBRS` más una ristra de bits de características) para que macOS acepte esta máquina. **Pero eso es solo el modelo que ve el sistema, no tu CPU física**; no pongas ahí el modelo de tu propia máquina.
- **No añadas `model-id=…`.** Con él, «Acerca de este Mac» del invitado y la página de resultados del benchmark muestran esa cadena tal cual, y se lee como «la CPU de esta máquina virtual es XX», lo que confunde; el script de arranque original lo tenía y ya se ha eliminado. Si escribes algo, escribe el nombre real de tu máquina, no copies el de otro.
- `-smp 6` es «cuántos vCPU recibe el invitado»; cámbialo según tus núcleos físicos. Afecta a la puntuación, así que vuelve a medir tras cambiarlo y nunca mezcles condiciones en una tabla.

El resto de parámetros (OVMF, OpenCore, discos, SMBIOS) es el mínimo para que macOS arranque; sustituye las rutas por las tuyas. Los parámetros actuales **no tienen directorio compartido** (ni virtiofs ni 9p), así que invitado y host solo pueden intercambiar archivos por red.

## 3. Instalar Geekbench en el invitado

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# Content-Length esperado = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

El sitio oficial `geekbench.com/download/mac/` devuelve 403 en algunas redes, así que el enlace directo al CDN de arriba es más fiable. Geekbench 7 se instala igual, solo cambia el número de versión del enlace.

## 4. Saltarse los dos diálogos del primer arranque

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # deberías ver AgreedToEULA = 1
```

Si aún aparece una ventana de bienvenida/licencia, pulsa **Later** y usa la versión gratuita; no afecta a la puntuación.

## 5. Cómo se usa: lanzar una medición

Por interfaz:

1. Entra en la página GPU y cambia `GPU API` de `OpenCL` a `Metal`.
2. Pulsa `Run GPU Benchmark`.

Equivalente por línea de comandos:

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

Una pasada dura unos 60 segundos y termina con un log así:

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. Cómo leer el resultado y sacarlo

- **Solo valen números de la misma máquina, el mismo build y los mismos parámetros de arranque.** Cambiar el número de vCPU, la versión de macOS o la del driver significa condiciones distintas y no pueden compararse en una misma tabla.
- **Una página de resultados subida no es evidencia de hardware**: el modelo y el nombre de CPU de esa página son lo que el invitado declaró al subirla y no guardan relación con el hardware real del host; para citar en público basta la puntuación con las condiciones.
- El invitado no tiene directorio compartido, así que saca imágenes o logs por la red (abre ssh o scp dentro del invitado) o simplemente captura la ventana del host.
- Tras una pasada anota al menos cuatro cosas: la puntuación, el valor de `-smp`, la versión de driver/QEMU y la versión de macOS.
