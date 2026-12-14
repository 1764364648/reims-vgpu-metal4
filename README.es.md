Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · **Español** · [Français](README.fr.md)

# reims-vgpu: ejecutar Metal en Windows, y qué archivos cambiamos

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) es una GPU virtual: con el driver Vulkan de la GPU anfitriona y un driver propio de macOS, le da a macOS x86-64 dentro de QEMU gráficos con aceleración por hardware.

Este repositorio **no contiene el código fuente completo del proyecto upstream**. Contiene cinco clases de cosas, cada una comprobable por usted: los **archivos que cambiamos**, las **puntuaciones medidas** que produjeron esos cambios en un anfitrión Windows, los **scripts del lado del anfitrión** con los que se manejaba esta máquina virtual (entonces no había SSH, era el único camino de entrada), los **artefactos de compilación** construidos a partir del código (se entregan en Releases, nunca en git — véase «Artefactos de compilación» más abajo) y la **prueba terminada de ray tracing** (una imagen 2K renderizada por Blender Cycles, entregada junto con el comando, la salida de terminal, capturas de pantalla y el hash — véase [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)).

**Todos los documentos aquí existen en siete idiomas** (chino / inglés / japonés / coreano / alemán / español / francés); cualquier fila de abajo lleva allí:

| Documento | Siete idiomas |
| --- | --- |
| Compilar y publicar (instalación, compilación) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Instalar, arrancar y probar (cómo ejecutar el benchmark) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Detalle del benchmark | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 en este dispositivo | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Caché de compilación | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Lista de lo no implementado de Metal 4 | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Prueba de ray tracing (un render de Blender) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| Cuando algo falla: cómo preguntar (obtener el log en tres pasos) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Fije estas tres reglas antes de seguir leyendo; el resto del texto no las repite y no deja nada que haya que ir a preguntar:

1. **Cada número aquí se midió ejecutando de verdad en una máquina**, no es estimación ni cita del resultado de otro; dondequiera que aparezca un número aparece con él la forma de obtenerlo (el comando exacto / el código de la sonda / el log), con hash o log adjunto, de modo que se puede re-verificar punto por punto.
2. **Lo que no funciona se escribe como que no funciona.** Qué clases `MTL4` son implementaciones vacías, qué puntos de entrada rechazan de plano, en qué capa del protocolo se atasca cada uno: todo listado uno por uno en [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md); las escenas que no corren (por ejemplo, el `loft.blend` de 561 MB necesita 8,8 GB de VRAM y esta máquina tiene 7,7 GB, así que se cuelga por falta de VRAM — un problema de capacidad de la tarjeta gráfica, no un fallo de ray tracing) también están en los documentos, no se esconde nada.
3. **Todas las conclusiones valen solo para esta configuración**: un huésped macOS x86-64 (macOS 26.7.3 / 25G342) bajo QEMU + reims-vgpu, con la GPU virtual reportándose como `AMD - GeForce RTX 5060 Ti`, 7,7 GB de VRAM, Metal 4, 6 vCPU, 8 GB de RAM, anfitrión Windows 11 + WHPX. Otra máquina, otra versión de driver u otra escena no está garantizada en absoluto; antes de reproducir, deje el entorno en el mismo estado siguiendo [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (instalación, arranque y extracción de archivos están todos en ese documento).

**Este proyecto es un conjunto de cambios construido sobre el upstream [reims-vgpu](https://github.com/steelbrain/reims-vgpu)**: el proyecto upstream lo mantiene steelbrain, y en primer lugar agradecemos al autor upstream por convertir una GPU virtual en un proyecto de código abierto usable y compartirlo públicamente — sin eso, ni los cambios, ni las mediciones, ni la prueba terminada de abajo existirían. Nuestro propio trabajo es avanzar desde esa base: hacer pasar Metal 4, llevar la cadena de ray tracing hasta producir imágenes y dejar cada cambio y cada número medido en este repositorio. La instalación y el uso del proyecto upstream en sí siguen su propia documentación.

## Cómo instalarlo y usarlo (siga este orden)

Esta sección da el camino más corto: **quien solo quiere que funcione no necesita compilar nada**, y quien quiera reproducir desde el código compila en tres pasos. Los detalles están en [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (instalar y ejecutar) y [docs/build.md](docs/build.md) (compilar y publicar).

**Requisitos previos**: un anfitrión Windows 11 con WHPX habilitado; un huésped QEMU capaz de arrancar macOS (OVMF + OpenCore + un disco qcow2 — este repositorio no los entrega, use los suyos); para compilar usted mismo también Rust `nightly-2026-11-03` y `C:\msys64\clang64\bin` en el PATH (aporta `clang`, `lld`, `ninja`, `meson`).

**Ruta A: sin compilar, usar directamente lo de Releases (la más rápida)**

1. Descargue de Releases `qemu-system-x86_64.exe` (257.691.648 bytes) y `reims-graphics.bundle.zip` (880.081 bytes);
2. Instale el bundle en el huésped (véase «instalar el driver del huésped» más abajo);
3. Tome `scripts/launch-qemu.cmd` como plantilla, cambie las rutas por las suyas y arranque.

**Ruta B: compilar usted mismo, tres pasos**

1. Biblioteca del anfitrión: `pwsh -File scripts\build-lib.ps1 -SrcDir <su directorio de código reims-vgpu>`, los productos quedan en `target\dist-vulkan\` (`lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`);
2. QEMU: `/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh` — cero cambios en el código, solo enlaza la biblioteca anterior; `--disable-werror` es obligatorio, si no, un aviso en `util/rcu.c` mata la compilación;
3. Instalar el driver del huésped:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Tres cosas que recordar: la biblioteca y QEMU deben reemplazarse como pareja compilada con el **mismo** `reims_vgpu.h` (`struct_size` hace de guarda de versión, y una diferencia de tamaño se rechaza al crear el dispositivo); en esa ruta del sistema `codesign` informa `Operation not permitted` y una build unsigned carga igual, ignore eso; tras reiniciar el huésped, solo cuando aparece el escritorio y la Información del sistema muestra la GPU como `AMD - GeForce RTX 5060 Ti` con `Metal Support: Metal 4` están las tres piezas conectadas.

**Arranque y control**

Los parámetros de arranque están fijados en `scripts/launch-qemu.cmd`; al copiarlo cambie solo tres rutas: el binario de QEMU y su directorio share de `-L`, OVMF / OpenCore / disco bajo `D:\ReimsVMs\mac`, y la option ROM del dispositivo gráfico. Los parámetros clave son `-accel whpx`, `-smp 6` (cámbielo a su número de núcleos físicos, y vuelva a medir si lo hace), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, `-display none`. Con `-display none` no hay ventana donde hacer clic, así que teclado y ratón entran al huésped por `scripts/vmclick.ps1` / `vmtype.ps1` y las capturas por QMP `screendump` — véase «Scripts del lado del anfitrión» más abajo. No hay directorio compartido entre huésped y anfitrión, así que los archivos se sacan por ssh / scp del huésped.

**Usarlo: ejecutar un benchmark**

Instale Geekbench en el huésped (`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`; la página oficial de descarga da 403 en algunas redes), ejecute `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` para saltar los dos primeros diálogos y luego ejecute una vez con `--compute Metal` — unos 60 segundos. Cómo leer la puntuación y las cuatro cosas que hay que anotar están en [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

**Si no se deja instalar**

No describa primero el síntoma; dé primero los logs: anfitrión `qemu-launch.log` (añada `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` antes de arrancar para líneas más finas), huésped `sudo log collect --last 10m`. El procedimiento completo de tres pasos está en [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## Cuántos puntos marcó esta máquina

Entorno: macOS x86-64 26.7.3 (25G342), modelo `iMac20,1`, 6 vCPU, 8 GB de RAM, la GPU del huésped se reporta como `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`, anfitrión Windows 11 + WHPX. La prueba es el cómputo **Metal** de Geekbench 7:

| Ronda | Puntuación |
| --- | --- |
| línea base, esta compilación | 113,939 |
| estado final de la configuración | 114,914 |
| misma compilación, mismo día, sin fijar núcleos | **117,956 — la más alta medida en esta máquina** |
| todo el proceso fijado a 0x555 | 101,215 (14,2 % menos, revertido) |

La puntuación depende solo de «la misma compilación + los mismos parámetros de arranque»: el modelo de CPU es lo que los parámetros de arranque le muestran a macOS, no la CPU física de esta máquina, y cambiar `-smp` cambia la puntuación, así que aquí solo se escribe el número de vCPU.

**De cara al exterior solo se reporta Geekbench 7.** Geekbench 6.5.0 se ejecutó el día anterior: 109,598 con el anfitrión bajo carga diaria, 133,342 tras reiniciar — sin ningún cambio de código entre medias, una diferencia del 21,7 %. Ese era el estado del anfitrión en ese momento, no una puntuación que otros puedan reproducir, así que esos dos números se quedan en `results.md` como constancia y no se ofrecen como números que este repositorio le pida creer.

Las puntuaciones punto por punto, los campos de plataforma tal como se registraron, la comparación con el bando Apple y qué datos no se pueden comparar entre versiones de Geekbench están en [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). **Cómo instalar, cómo arrancar, cómo usarlo una vez instalado** (compilar la biblioteca del anfitrión y QEMU, dónde va el driver del huésped, cómo preparar Geekbench, cómo sacar la puntuación) está en [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Dónde está el interruptor de Metal 4

El huésped lee `Metal Support: Metal 4` en vez de Metal 3 gracias a tres cambios, cada uno con un comentario en el código que explica cómo revertirlo. Código y razonamiento en [docs/metal4.md](docs/metal4.md):

1. `lane()` en `crates/reims-vgpu/src/graphics/device_info.rs`: marcado `METAL4-HOST-EXPERIMENT` — la tabla de familias del anfitrión responde «compatible» para 5002.
2. `-supportsFamily:` en `guest/bundle/src/RgfxMetalDevice.mm`: marcado `METAL4-EXPERIMENT` — antes de consultar la tabla, 5002 devuelve `YES` directamente.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm` — implementa las clases `MTL4` (`MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`) sobre los encoders clásicos y el protocolo wire; los punteros a función y las disposiciones de argumentos se siguen rechazando; los puntos de entrada de creación de ray tracing ya están conectados (véase abajo).

Para quedarse en Metal 3, basta omitir esos tres archivos al copiar el overlay.

Qué clases `MTL4` son **implementaciones reales** (seis: allocator, command buffer, queue, argument table, compute encoder, render encoder), qué puntos de entrada **rechazan de plano** (compilador, archivo, contadores, disposiciones de argumentos, tensor y demás; las bibliotecas dinámicas son la excepción — `newDynamicLibrary:error:` y `newDynamicLibraryWithURL:error:` son implementaciones reales, y solo funcionan si el anfitrión reporta `RGFX_FEATURE_DYNAMIC_LIBRARIES`), qué son **implementaciones vacías que aceptan y no hacen nada**, y en qué capa se atasca cada una — el protocolo wire, el backend del anfitrión o la semántica que solo tienen los objetos privados de Apple: **todo escrito uno por uno en [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)**.

El ray tracing merece su propio párrafo (actualizado 2026-12-12): esta línea pasó de «solo creación» a **impactos reales**, toda la cadena está conectada.

- Backend Vulkan del anfitrión `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`: la construcción de triángulos ahora acepta los bytes de vértices de la CPU del lado del anfitrión, lo que corrige la causa raíz de «los triángulos del cliente viven en memoria shared sin búfer Vulkan correspondiente, así que `bytes copied 0` y la estructura construida queda vacía».
- Cuatro comandos wire 0x21f–0x222 (CREATE / BUILD / COPY / BUILD_INSTANCES) y su decodificación en el anfitrión.
- La clase de objeto `MTLAccelerationStructure` del huésped y 4 puntos de entrada de creación (size, size+resourceIndex, descriptor, size+descriptor).
- El `RgfxAccelerationStructureCommandEncoder` del huésped es un **encoder real**, no un marcador de posición: analiza la primera geometría triangular de `MTLPrimitiveAccelerationStructureDescriptor`, toma los ids de objeto, desplazamientos, `vertexStride`, `triangleCount`, `indexType` de los búferes de vértices/índices, recorre los índices para el verdadero `max_vertex` cuando son legibles, convierte `copy` y `copyAndCompact` en COPY y trata `refit` como una construcción completa.

Medido (huésped macOS 26.7.3, `make bundle` con 0 errores, artefacto 2.363.336 bytes): `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Origen del rayo `(0.2, 0.2, 1.0)`, dirección `(0, 0, -1)`, triángulo `(0,0,0)-(1,0,0)-(0,1,0)`, distancia geométrica exactamente 1.0 — el número de impactos es real, no una constante devuelta.

Segunda medición en la máquina el 2026-12-12 (ejecutada contra el paquete de driver realmente instalado, no contra una recompilación): construcción de nivel superior de instancia `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000` (impacta un triángulo dentro de una instancia a través de la TLAS); creación sobre búfer propio `NON_NIL` y `HIT 1.000` tras la construcción; escritura del tamaño compactado `COMPACTED_SIZE: 65536`; creación en el heap `NON_NIL` con `HEAP_BUILD_STATUS: 4`. **El README anterior listaba los últimos cuatro como «no hecho»; esa conclusión salió del snapshot de código del 12-08 y queda anulada por la medición.**

El mismo día también se corrigió una falsa laguna en un bit de capacidad: `MTLDevice.supportsRaytracing` respondía NO siempre (`rt_platform/answers.rs` tenía `Some(false)` fijo, y `lane()` en `graphics/device_info.rs` lo forzaba otra vez a false), cuando en realidad las estructuras hacía tiempo que se podían construir y golpear. Ahora el bit sigue a si `VK_KHR_acceleration_structure` está realmente habilitado, y la sonda del huésped lee `SUPPORTS_RAYTRACING: 0 → 1`; `supportsRaytracingFromRender` sigue en false (los rayos emitidos desde fragmentos aún no se han medido). Las apps casi siempre preguntan este bit primero y con un NO toman directamente la ruta raster — por eso esto importaba más que rellenar stubs. El 2026-12-12 también se completó la tabla de funciones de intersección: los puntos de entrada de creación en el estado de pipeline (1 de cómputo + las 5 etapas de render completas), la clase `RgfxIntersectionFunctionTable`, el punto de entrada de triángulo opaco, y los bindings de cinco etapas de render y del encoder de cómputo están todos implementados, y la sonda en la máquina lee `RESULT: PASS` (detalles y salida medida en la sección 8 de `docs/metal4-unimplemented.md`). A la vez se corrigieron los stubs vacíos `xxxFunctionHandleWithFunction:` de las cinco etapas de render y los cinco `newVisibleFunctionTableFromXxxStageWithDescriptor:` que reenviaban por error al device. Siguen sin poder hacerse dos cosas, ambas en la capa de traducción: los intersectors personalizados de box/curve, y la ranura donde un shader de render lee una tabla visible (`DrawInput { cause: Slot }`).

## El ray tracing produce imágenes: una prueba terminada (2026-12-15)

Lo anterior son sondas y bits de estado; **lo que sigue es un fotograma renderizado**: en el terminal gráfico del huésped corre Blender 4.2.23 LTS Cycles con solo la GPU virtual habilitada (`AMD - GeForce RTX 5060 Ti`, Metal), renderizando el interior Barbershop de Bitterli a 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, con el SHA-256 del artefacto coincidiendo en ambos extremos.

Los reflejos especulares, la refracción del vidrio, el sangrado de color de múltiples rebotes y las sombras suaves de ese fotograma no los puede producir una pipeline de rasterización — esta es una prueba de nivel producto terminado de que «la cadena de ray tracing realmente llega a producir imagen», no una sonda. El comando exacto, la salida de terminal, las capturas de pantalla del anfitrión, los hashes y el alcance están en [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Render Barbershop 2K: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, GPU virtual Metal](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Terminal gráfico del huésped: el comando exacto y la hora de inicio 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![La misma ventana de terminal: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![La «Vista previa» del huésped abriendo barbershop_2k.png, nombre de archivo visible en la barra de título](docs/proof/raytracing-barbershop/preview.jpg)

| Elemento | Valor |
| --- | --- |
| Renderizador | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles path tracing |
| Dispositivo | GPU virtual, `AMD - GeForce RTX 5060 Ti`, 7,7 GB de VRAM, Metal 4 |
| Escena | Bitterli Barbershop, 1819 objetos / 559.267 triángulos |
| Salida | 2560×1440, 128 spp, `max_bounces=12`, con reducción de ruido |
| Duración | `RENDER_SECONDS 115.78` (fase de muestreo `Time: 01:55.58`) |
| Archivo | `barbershop_2k.png`, 4.597.878 bytes, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

Alcance igual que arriba: verificado solo en esta única configuración QEMU + reims-vgpu; la escena oficial más pesada `loft.blend` (561 MB) alcanza picos de 8,8 GB en esta máquina, por encima de los 7,7 GB de VRAM, y se cuelga en `Sample 0/128` — **eso es falta de capacidad de VRAM, no un problema de la implementación de ray tracing** (con el mismo driver Barbershop renderiza con normalidad), y queda registrado en el documento de prueba.

## «En el mismo búfer, primero blit de vértices y luego construir» — corregido el 2026-12-12

Esto estaba registrado como una laguna real; la medición mostró que la causa eran dos cosas superpuestas: **ejecutar demasiado pronto** (una construcción es un mensaje inmediato del anillo de control, así que al recibirlo crea su propio command buffer, lo envía y espera un fence, mientras el blit solo se envía cuando el cliente hace `commit`) **y leer los vértices en el sitio equivocado** (el mapeo CPU del búfer del cliente nunca lo reescribe la GPU y queda todo ceros; la copia del lado del dispositivo solo es correcta cuando la construcción ocurre suficientemente tarde).

La corrección: el anfitrión retiene la construcción (`PendingBuild`) y solo la ejecuta **después** del `finish_command_buffer` del command buffer que le sigue; los vértices se toman preferentemente de la copia `vkCmdCopyBuffer` del lado del dispositivo, y los bytes de CPU se usan directamente solo cuando el mapeo del cliente realmente contiene datos distintos de cero (escritos por la propia CPU); la barrera posterior a la copia añade `SHADER_READ`, y la ruta de escritura directa de CPU añade `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Medición en la máquina tras la corrección: `mtas_stream` (mismo búfer blit→build) `-1.000 → 1.000`, `mtas_stream2 -1.000 → 1.000`, `mtas_stream3 -1.000 → 1.000`, y `mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst` (`INSTANCE_PROVEN`) todos sin regresión. El log del anfitrión lo confirma: antes `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, después la misma sonda lee `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

La tabla de funciones de intersección se completó el 2026-12-12 (véase el párrafo de la línea 49 y la sección 8 del documento). Quedan dos fronteras en la capa de traducción, pero la segunda ya va por la mitad: `air.intersection` ahora se puede decodificar y una función de intersección se puede registrar como entrada de biblioteca (`box_isect` mide `kind=BoundingBox params=5`), solo falta el despacho en tiempo de ejecución, así que el comportamiento de impacto es el mismo que antes. Meter BUILD en el flujo de comandos del huésped (la familia `RGFX_OP_*ACCEL*`) es ahora una optimización de rendimiento, ya no una laguna semántica.

Una cosa más hay que decir con claridad: el código del huésped en `overlay/guest` es un snapshot del 12-08, más viejo que el paquete que se distribuye; recompilar con él mediante `make bundle` hizo que los triángulos no impactaran nunca (`HIT_DISTANCE: -1.000`), y reinstalar el paquete original restauró `1.000` de inmediato. Así que la capacidad que se garantiza la define **el paquete binario**, y la rama de instancia del overlay es código experimental sin verificar. La evidencia punto por punto y los comandos de reproducción están en la sección «Ray tracing» de [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## Cómo usar este overlay

`overlay/` replica uno a uno el árbol upstream y contiene 93 archivos y 8,02 MB, todos o bien cambiados por nosotros o bien tomados del upstream el 2026-12-12 (véase la sección 7 de `docs/build.md`). Cópielo sobre un checkout upstream y compile como dice el README upstream.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # la compilación de QEMU, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# el equivalente en Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

Estos archivos son **reemplazo de archivos completos**, no parches: dondequiera que caiga un cambio en un archivo, ese archivo difiere del upstream, así que copiarlo entero aplica ese cambio.

### Lista de archivos

| Área | Archivos |
| --- | --- |
| Driver Metal del huésped | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Backend Vulkan | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, y `rt_platform.rs` |
| Núcleo de plataforma | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| Protocolo wire del dispositivo | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Decodificación de comandos del huésped | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, y `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### De dónde viene esta lista

Este árbol se desempaquetó el 2026-12-08 a las 02:xx (1.973 archivos llevan esa marca de tiempo). Lo modificado después de ese momento se tocó luego: 40 archivos entonces, de los cuales `dist3.log` era un log de compilación suelto y no se incluyó. La ronda de ray tracing tocó después unos cuantos más, y la toma del upstream del 2026-12-12 (proporciones de ventana y módulos de iconos) añadió copias de otros 44 archivos, así que el overlay ahora contiene 93 (8,02 MB). **Una marca de modificación solo prueba que un archivo fue escrito, no que su contenido difiera del upstream.** Copiar el overlay entero es seguro — los archivos sin cambios vuelven idénticos; pero para diferenciar por hunks haría falta el árbol upstream del mismo commit, y eso no lo hicimos.

## Artefactos de compilación (adjuntos de Release)

`overlay/` es código fuente; lo compilado no se commitea en git sino que va en los Releases de este repositorio. **Estos artefactos no los publica el upstream: los compilamos nosotros tras copiar `overlay/` sobre el código upstream**; el upstream responde solo por el código, no por estos archivos.

| Adjunto | Tamaño | Qué es |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257.691.648 B | QEMU reenlazado contra el `libreims_vgpu.a` compilado de este repositorio (`--target-list=x86_64-softmmu`, `--disable-werror`). Con esto se ejecuta en esta máquina, y los resultados de impactos de ray tracing salen de él. Reenlazado el 2026-12-13 18:35 (elemento dos de ray tracing: funciones de intersección sobre un canal de búfer propio; elemento tres: intersector de triángulos llamado en la máquina; elemento cuatro: emitir rayos dentro de la pipeline de render, `supportsRaytracingFromRender` puesto a true con la evidencia de sonda; y corrección de una regresión de compilación por un argumento de más en el punto de llamada del intersector de caja cuando no hay búfer propio), las cuatro sondas PASS. |
| `reims-graphics.bundle.zip` | 880.081 B (2.491.536 B descomprimido) | El paquete de driver Metal del huésped, sin firmar, se instala en `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (no adjunto) | 295.269.924 B | Biblioteca estática, necesaria para reenlazar QEMU, junto con `lib/pkgconfig/reims-vgpu.pc` e `include/reims_vgpu.h` (76.896 B). Compílela usted según `docs/build.md`; si hace falta, se sube aparte. |
| `libreims_vgpu.dll` (no adjunto) | 179.615.744 B | El mismo código en forma de DLL, para uso directo en el proceso del anfitrión. Igual que arriba: compílelo usted o pídalo. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20.549.351 B (56 MB descomprimido) | Un snapshot de todo el árbol de código que produjo los artefactos de arriba, 2.017 archivos, sin los directorios de compilación. Es lo que cumple la obligación de código fuente de la GPL. |

**Dónde está el código correspondiente (esta línea cambió, porque al comprobarlo la afirmación anterior no se sostenía)**: al principio supusimos que artefacto = algún commit master upstream + `overlay/`. El 2026-12-12 trajimos el repositorio upstream y comparamos archivo por archivo, y esa afirmación se vino abajo:

- El HEAD upstream era entonces `e9ac43bc` (12-11). Contra esa línea base, nuestro árbol difiere en el ámbito de código: **201 archivos con contenido distinto, 24 que el upstream tiene y nosotros no**.
- Mientras que `overlay/` contiene **93 archivos**: 48 de la ronda de ray tracing (47 de ellos distintos del upstream, 1 idéntico), y los otros 45 tomados del upstream el 2026-12-12 en dos tandas (las proporciones de ventana de `de3b20bd` y su módulo de iconos, 41 archivos; el tope del pool Shared por la RAM del huésped de `a6db15eb`, incluidos `pool.rs`, `pool/takes.rs`, `pool/tests.rs`). Los ~150 archivos restantes que difieren no son cambios nuestros — ese árbol en sí es una versión distinta del upstream actual.
- Luego comparamos los 323 commits upstream entre 12-06 y 12-09 uno a uno; el de menos diferencias seguía dando 225 entradas (202 modificadas + 23 borradas). **Ningún commit upstream puede reproducir este árbol.**

Así que estos binarios corresponden a **un árbol de código desempaquetado el 2026-12-08 a las 02:xx + el `overlay/` actual (93 archivos)**; no equivale a ningún commit upstream, así que aquí no se escribe una frase bonita del tipo «commit upstream X + overlay». El código correspondiente queda definido por el adjunto `reims-vgpu-source-snapshot-20261208.zip`: 2.017 archivos, 56 MB, con `vendor/`, `target/` y `build/` quitados y el resto empaquetado tal cual; descomprímalo, copie `overlay/` entero encima, y lo que compile serán estos binarios. Cómo compilar: [docs/build.md](docs/build.md).

El lado de QEMU no se ve afectado y se puede fijar exactamente: línea base `c143c2f437a0c6388bc90091aab8518624ec1b9f`, y este repositorio **no cambió una sola letra del código de QEMU** (`git status --porcelain` muestra solo `?? build-reims/`, `git diff HEAD --stat` está vacío), así que basta tomar el código upstream.

**Licencia**: el código upstream se redistribuye bajo GPL-2.0-or-later o LGPL-3.0-or-later (lo elige el receptor), con copyright de los autores upstream; el lado de QEMU es GPL-2.0-or-later. La GPL exige que al distribuir binarios el código correspondiente esté disponible, y `reims-vgpu-source-snapshot-20261208.zip` es ese código — así que esta combinación es conforme, y tampoco es meter código upstream en un repositorio git.

## Scripts del lado del anfitrión

Este entorno no tenía SSH, y el QEMU arrancado con `-display none` no tenía `hostfwd` ni directorio compartido; estos scripts eran entonces el único medio de operarlo.

| Script | Función |
| --- | --- |
| `scripts/launch-qemu.cmd` | el comando QEMU que esta máquina ejecuta de verdad: WHPX, 6 SMP, 8 GB, q35, `reims-graphics-pci` 2560x1440, red user. Las rutas dentro (`D:\ReimsVMs`, la ubicación de compilación de QEMU) son de esta máquina — recuerde cambiarlas. |
| `scripts/qmp.ps1` | envía un comando QMP por el socket unix (`-Socket`), por ejemplo `screendump` |
| `scripts/qmpseq.ps1` | una sesión QMP completa: captura de pantalla, luego teclas de una en una por qcode cada 120 ms, o escribir un bloque de texto entero |
| `scripts/vmclick.ps1` | envía `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` a la ventana de QEMU para hacer clic en el huésped, con coordenadas tomadas del framebuffer del huésped |
| `scripts/vmtype.ps1` | escribe texto en el huésped tecla a tecla, mayúsculas y símbolos con combinaciones de shift |
| `scripts/vmdrag.ps1` | arrastra una ventana dentro del huésped |

`vmclick.ps1` existe porque **la inyección de ratón incorporada de QMP no funciona en esta máquina**: todo `input-send-event` con `btn` o `rel`/`abs` devuelve `{"return": {}}` mientras el huésped ni se mueve ni ve el clic. El teclado por QMP sí funciona, siempre que cada evento vaya por separado — meter 30 o más de golpe pierde teclas. Mapeando el área cliente de la ventana 1:1 sobre el framebuffer del huésped (esta VM es 2336x1316 con el origen de la ventana en pantalla 112,24), las coordenadas enviadas equivalen directamente a las del huésped.

## Cuando algo falla: primero coja el log (los tres pasos más rápidos)

Esta sección tiene su propia versión multilingüe, que corresponde párrafo por párrafo al texto de abajo: [English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md).

**No describa primero el síntoma; dé primero el log.** Con un log señalo la capa de inmediato (backend Vulkan del anfitrión / protocolo wire / driver del huésped / la propia app); sin log solo queda adivinar. Los tres pasos de abajo van ordenados por «más rápido»; dé todos si puede.

**Paso uno: log del anfitrión (Windows, un comando)**

El script de arranque ya redirige stdout/stderr de QEMU a `D:\ReimsGo\qemu-launch.log`, así que el log siempre está. Para un log de driver más detallado, añada una variable de entorno antes de arrancar:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace es lo más completo, pero enorme
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Basta adjuntar `host-tail.log`; si el tiempo entre reproducir y fallar es corto, mejor el `qemu-launch.log` entero.

**Paso dos: log del huésped (macOS, elija uno de dos)**

Lo más cómodo, un solo archivo para enviar (necesita la contraseña de administrador):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Si solo quiere texto y no quiere empaquetar:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` es un archivo único, envíelo como adjunto; `rgfx-client.log` es texto plano, fácil de pegar en el cuerpo del mensaje.

**Paso tres: el comando que ejecutó**

A cualquier comando de render, sonda o reproducción de app, añada `2>&1 | tee run.log` al final, así quedan juntos el log y el comando exacto. Como la prueba de ray tracing de este repositorio, un solo comando entrega a la vez «cuál era el comando» y «cuál fue el resultado»:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**Traiga estas cuatro cosas antes de publicar; entonces casi no harán falta preguntas de seguimiento**

1. Configuración: la salida de `system_profiler SPDisplaysDataType` en el huésped (nombre de GPU, versión de Metal, VRAM), y la CPU / RAM / versión de Windows del anfitrión;
2. `host-tail.log` o el `qemu-launch.log` entero;
3. `rgfx.logarchive` o `rgfx-client.log`;
4. Pasos de reproducción: cada comando desde el arranque hasta el fallo, reducido a la escena más pequeña posible (cuanto más pequeña la escena, más rápido localizo).

Con estas cuatro, la gran mayoría de los problemas se localizan de una vez; sin logs solo queda prueba y error, que es el camino más lento para ambas partes.

## Límites

- `vendor/qemu` no está en este repositorio; es el submódulo del upstream.
- No se commitean binarios: la imagen de disco de macOS, los productos de compilación de QEMU y las toolchains quedan todos fuera; los pocos archivos grandes que se compilan viven solo en los adjuntos de Release.
- Un anfitrión, una GPU, una compilación de macOS. Cada número aquí se midió en esta máquina; la variación citada en el texto es entre ejecuciones repetidas en la misma máquina, no entre máquinas.
- Las puntuaciones de Geekbench 6 y Geekbench 7 no son comparables; detalles en la página de detalle del benchmark.

## Licencia

Los archivos bajo `overlay/` son trabajo upstream, redistribuido bajo los términos del propio proyecto: GPL-2.0-or-later o LGPL-3.0-or-later, a elección del receptor; copyright de sus autores. Véase `LICENSE` y `LICENSES/` del upstream. Los documentos y scripts escritos en este repositorio se ofrecen bajo los mismos términos. Metal y macOS son marcas de Apple Inc.; este repositorio no está afiliado a Apple Inc. ni a los autores de reims-vgpu, ni cuenta con su respaldo.
