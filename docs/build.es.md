Languages: [中文](build.md) · [English](build.en.md) · [日本語](build.ja.md) · [한국어](build.ko.md) · [Deutsch](build.de.md) · **Español** · [Français](build.fr.md)

# Cómo compilar y publicar

Este repositorio solo contiene parches de código fuente y documentación. Los binarios no entran en git: un solo artefacto pesa entre 179 MB y 295 MB, y git no es el sitio para eso.

## Cadena de herramientas (verificada en esta máquina)

- Rust `nightly-2026-11-03`, objetivo de entrega Windows `x86_64-pc-windows-gnullvm` (ver `rust-toolchain.toml`)
- `C:\msys64\clang64\bin` debe estar en el `PATH`; de ahí salen `clang`, `lld`, `ninja`, `meson`
- La cadena msvc por defecto no sirve: falla con `linker link.exe not found`

## 1. Compilar la biblioteca del host

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

Los artefactos quedan en `target\dist-vulkan\`: `lib\libreims_vgpu.a` (295.011.564 B), `lib\libreims_vgpu.dll` (179.436.544 B), `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

## 2. Compilar QEMU (sin tocar el código fuente)

En QEMU no hay que cambiar código: `hw/display/reims-graphics-pci.c` usa tal cual la `reims_vgpu.h` a la que apunta pkg-config. Basta que la cabecera de la biblioteca lleve las superficies de proporción de ventana y de devolución de scanout para que compile.

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

Dos trampas:

- `-Werror` muere en `atfork_depth set but not used` de `util/rcu.c`, así que `--disable-werror` es obligatorio
- Un `ninja` completo se detiene en un `pread` de Windows no declarado en `tests/qtest/pflash-cfi01-test.c`, ajeno al binario principal; compile solo el objetivo exe

## 3. Nota sobre ABI (importante)

`RvgGraphicsCallbacks` y `RvgWindowConfig` usan ambos `struct_size` como guarda de versión. Esta versión añade tres superficies:

- `RVG_WINDOW_RATIO_STEP_MAX` (256)
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written` (`RvgGraphicsScanoutWrittenFn`)

Por eso la biblioteca y QEMU deben reemplazarse en pareja y compilados contra la misma `reims_vgpu.h`; si no, los tamaños no coinciden y la creación se rechaza.

## 4. Publicación de binarios

Se distribuyen como adjuntos de GitHub Release, nunca en git: `libreims_vgpu.a` (para enlazar QEMU estáticamente), `libreims_vgpu.dll`, `qemu-system-x86_64.exe` (255.746.048 B).

## 5. Instalación del driver del invitado

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Después compruebe con `cmp -s`. También carga sin firma (`codesign` devuelve `Operation not permitted` en esa ruta del sistema).

## 6. Scripts de una sola pasada

Los dos apartados anteriores están fijados como scripts, ambos ejecutados de verdad en esta máquina:

- `scripts/build-lib.ps1` — fija el `PATH`, ejecuta `xtask dist`, verifica los cuatro artefactos y comprueba las tres superficies de API nuevas en la cabecera
- `scripts/build-qemu.sh` — comprueba el ABI, ejecuta configure (con `--disable-werror`) y compila solo el objetivo exe

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Salida esperada: cuatro líneas para la biblioteca, entre ellas `OK lib\libreims_vgpu.a 295011564 B`; para QEMU `ABI 检查通过` (comprobación de ABI superada), `ninja: no work to do` y un exe de `255746048 B`.

## 7. La implementación de proporción de ventana traída del upstream el 2026-12-12

En el upstream había dos cosas de las que solo habíamos copiado la declaración, no la implementación. Esta vez se trajo la implementación real:

- Mantener la ventana en proporciones de paso entero: upstream `de3b20bd` (32 archivos, +2.879 líneas). Lo traído es el árbol en ese commit, 38 archivos en total; se cambiaron la geometría de `crates/reims-vgpu-window`, todos los backends nativos y `shape_checks`.
- Repintar el scanout de arranque según escrituras sucias: la implementación de upstream `ddf1b04f` **no existe** en el árbol de `de3b20bd` (son dos ramas y la segunda nunca se fusionó en la primera). Por eso esta vez solo se conservó la declaración `scanout_written` (`reims_vgpu.h` línea 397, `graphics.rs` línea 333), para que QEMU compile y registre el callback; la lógica de repintado en el host sigue vacía.

Dos cosas que costaron durante la importación:

1. `reims-vgpu-window/src/lib.rs` tenía `mod icon;` sin archivo detrás: el módulo de iconos lo añadió el upstream la noche del 12-08, así que se trajeron también `src/icon.rs` e `icon/*.png`.
2. Si se trae `crates/reims-vgpu/src/graphics.rs` directamente en la versión `de3b20bd`, referencia `refused::Cause`, `limit_host_memory` y `Pool::new(guest_ram)`, que nuestro árbol aún no tenía (son los cambios de memoria posteriores al 12-08 22:31), y no compila. La versión finalmente traída es `8b6ad7bb` (12-07 17:13): `copy_counts` ya existe y los cambios de memoria aún no han llegado, así que compila. `graphics/tests.rs` es de la misma versión.

Verificación (tras cambiar el exe del directorio de ejecución, recompilado y ejecutado en el mismo invitado macOS):

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

Artefactos de la biblioteca: `libreims_vgpu.a` 295.267.008 B, `libreims_vgpu.dll` 179.622.400 B, `reims_vgpu.h` 76.896 B; QEMU reenlazado en 255.936.512 B.

## 8. El 2026-12-12, traer además «limitar el pool Shared por la RAM del invitado»

Upstream `a6db15eb` (12-08 22:31, `:bug: Bound the guest''s Shared pool by the guest''s RAM`, 16 archivos / +312 −97) resuelve un problema muy concreto: el rango del pool era antes «todos los heaps de memoria de la GPU sumados», que en esta máquina son **23.843 MiB**; el driver no rechazaba, así que un invitado de 8 GiB podía comerse la memoria del host (el upstream midió en una RTX 2080 que un invitado de 8 GiB obtenía 23,7 GiB de host-visible y al final el OOM killer mataba la VM). Tras el cambio el rango es `min(suma de heaps, RAM del invitado)`, las peticiones por encima se rechazan como «no hay sitio en el rango» y el bundle del invitado cae a nil.

Cómo se trajo: seis archivos — `pool.rs`, `pool/takes.rs`, `pool/tests.rs`, `graphics/tests.rs`, `decode/managed.rs`, `decode/fuzz.rs` — se toman enteros del upstream; `graphics.rs` no se puede sobrescribir entero (nuestra versión es `8b6ad7bb`, 12-07 17:13), así que se fusionaron cuatro puntos a mano:

1. `pool_range` gana un parámetro `guest_ram: Option<u64>`, `room.sized(heaps, guest_ram)`, y el texto de aviso pasa a «the pool may take»;
2. el cálculo de `guest_ram` se mueve de antes de `device_info` a después de `memory_heaps` (porque el pool lo necesita);
3. el log de arranque del pool imprime además `at most the guest's N MiB of RAM`;
4. `Pool::new(range, guest_ram, host, now, source)` gana un parámetro.

La cabecera no se tocó (esta vez el upstream cambió solo comentarios, ni un byte de ABI), así que en QEMU no hay nada que cambiar.

La verificación se hizo con un arranque puntual con `REIMS_VGPU_LOG=error,reims_vgpu::graphics=info` (el script diario corre en nivel error y no muestra las líneas info); la línea del pool dice:

```
pool: 8192 MiB of guest addresses at 0xac0000000, of 742400 MiB the host can give,
      for the GPU's 23843 MiB of memory heaps, at most the guest's 8192 MiB of RAM;
      its blocks are the GPU's own memory
```

El pool bajó de 23.843 MiB a 8.192 MiB. Recompilado `mtas_query` y ejecutado otra vez en el mismo invitado: `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`, `BUILD_PROVEN: hit the triangle at distance ~1` — el ray tracing no retrocedió. Biblioteca `libreims_vgpu.a` 295.269.924 B, `.dll` 179.615.744 B; QEMU reenlazado en 255.929.856 B.

Los commits del upstream del mismo lote que **no** se trajeron quedan aquí con su razón, para no repetir la discusión más adelante:

- `128cd597` (limitar el desbordamiento de Private por la RAM del invitado): exige tocar `rt_platform/device.rs` y `DeviceOptions::host_memory_limit`, justo sobre el camino del parche de ray tracing; primero ver el nivel real tras limitar Shared y luego decidir.
- `0e85c35c` (pasar al invitado el motivo del rechazo del host): exige cambiar el texto de cabecera wire de `PAGES_BUFFER_ADDRESS`, y tanto QEMU como el registro del option ROM tendrían que seguirlo; para uso personal en una sola máquina solo falta el código de error.
- `be188d7e` (fuga de autorelease), `48634183` (no responder el pixel equivocado con el pool lleno): ambos son «¿es correcto el comportamiento cuando el pool está lleno?», lo que presupone el límite del pool; tratar cuando de verdad se llene.
- `d2794e05` (crosstalk de pin entre contextos): solo se dispara si dos procesos invitados hacen pin en los bloques Private del otro; la verificación y el uso diario son de un proceso y un contexto.
