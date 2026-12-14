Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · **Español** · [Français](README.fr.md)

# reims-vgpu: Metal en Windows, y qué archivos tocamos

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) es una GPU virtual. Toma el driver Vulkan de la tarjeta del host y un driver de macOS propio, y da a macOS x86-64 dentro de QEMU gráficos acelerados por hardware.

Este repositorio no guarda el código fuente completo del upstream. Guarda cinco cosas, y cada una se puede comprobar por cuenta propia: los archivos que cambiamos; los puntos que esos cambios dieron en esta máquina Windows; los scripts de host con los que se maneja esta máquina virtual (entonces no había SSH, era la única vía); los binarios, entregados por Releases y nunca metidos en git; y un fotograma de trazado de rayos ya renderizado, 2K de Blender Cycles, con el comando, la salida de terminal, capturas de pantalla y el hash, en [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md).

Cada documento existe en siete idiomas, chino, inglés, japonés, coreano, alemán, español y francés. Cualquier fila de abajo lleva allí.

| Documento | Siete idiomas |
| --- | --- |
| Compilar y publicar (instalación, compilación) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Instalar, arrancar y probar (cómo se lanza el benchmark) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Detalle de los puntos | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 en este equipo | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Caché de compilación | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Lista de Metal 4 sin implementar | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Prueba de trazado de rayos (un render de Blender) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| Cuando algo se rompe: cómo preguntar (sacar el log en tres pasos) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Tres cosas antes de seguir, no se repiten más abajo.

1. Los números son ejecuciones reales en esta máquina. Nada está estimado ni copiado de otro. Junto a cada número hay una forma de obtenerlo, al menos una de comando exacto, código de la sonda o log, y los hashes y los logs van adjuntos, así que se puede contrastar punto por punto.
2. Lo que no funciona está escrito como que no funciona. Qué clases `MTL4` son implementaciones vacías, qué puntos de entrada rechazan de plano, en qué capa del protocolo se atasca cada uno, todo uno por uno en [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md). Las escenas que no corren también están: el `loft.blend` de 561 MB pide 8.8 GB de VRAM y esta máquina tiene 7.7 GB, por eso se queda en `Sample 0/128`. La tarjeta no puede sostener la escena, y eso no dice nada sobre si el trazado de rayos funciona.
3. Las conclusiones valen para esta configuración concreta: un invitado macOS x86-64 (macOS 26.7.3 / 25G342) bajo QEMU + reims-vgpu, GPU virtual que reporta `AMD - GeForce RTX 5060 Ti` con 7.7 GB de VRAM y Metal 4, 6 vCPU, 8 GB de RAM, host Windows 11 + WHPX. Otra tarjeta, otra versión de driver u otra escena y no se garantiza nada. Para reproducir, primero poner el entorno en el mismo estado siguiendo [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md); instalación, arranque y cómo sacar archivos están todos en ese documento.

Este proyecto son cambios sobre el upstream [reims-vgpu](https://github.com/steelbrain/reims-vgpu). El upstream lo mantiene steelbrain, y gracias a él antes que nada por convertir una GPU virtual en un proyecto de código abierto usable y compartirlo. Sin eso no existirían los cambios, las mediciones ni el render de abajo. Lo que hicimos fue empujar desde ahí: sacar Metal 4 adelante, llevar el trazado de rayos hasta renderizar un fotograma, y dejar en este repositorio cada cambio y cada número medido. Para instalar y usar el upstream en sí, leer su propia documentación.

## Cómo se instala y se usa (en este orden)

Primero, qué hace falta. Un host Windows 11 con WHPX activado. Un invitado QEMU que pueda arrancar macOS; OVMF, OpenCore y un disco qcow2 no están en este repositorio, usa los tuyos. Si vas a compilar, también Rust `nightly-2026-11-03` y `C:\msys64\clang64\bin` en el PATH, que aporta `clang`, `lld`, `ninja` y `meson`.

Si solo quieres verlo funcionando, no compiles. Baja de Releases `qemu-system-x86_64.exe` (257,691,648 bytes) y `reims-graphics.bundle.zip` (880,081 bytes), instala el bundle en el invitado, cambia las rutas de `scripts/launch-qemu.cmd` por las tuyas y arranca.

Si quieres reproducirlo desde el código, tres pasos.

1. Compilar la biblioteca del host:

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <tu directorio de fuentes de reims-vgpu>
```

Los productos caen en `target\dist-vulkan\`: `lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

2. Compilar QEMU:

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

El código de QEMU está intacto, el script solo enlaza la biblioteca que acabas de compilar. `--disable-werror` es obligatorio, si no, una variable sin usar en `util/rcu.c` mata la compilación.

3. Instalar el driver del invitado:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Tres trampas aquí. La biblioteca y QEMU tienen que compilarse con el mismo `reims_vgpu.h` y cambiarse en pareja; `struct_size` vigila la versión y una discrepancia de tamaño se rechaza al crear el dispositivo. En esa ruta del sistema `codesign` reporta `Operation not permitted`; ignóralo, un build sin firmar carga igual. Tras reiniciar, el invitado tiene que llegar al escritorio y la información del sistema tiene que mostrar la GPU como `AMD - GeForce RTX 5060 Ti` con `Metal Support: Metal 4`; entonces las tres piezas están conectadas.

Los parámetros de arranque están en `scripts/launch-qemu.cmd`. Si lo copias, cambia tres rutas: el binario de QEMU y el directorio share al que apunta su `-L`, los archivos OVMF, OpenCore y disco bajo `D:\ReimsVMs\mac`, y la option ROM del dispositivo gráfico. Los que importan son `-accel whpx`, `-smp 6` (ponlo al número de núcleos físicos que tengas, y vuelve a medir si lo cambias), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440` y `-display none`. Con `-display none` no hay ventana donde hacer clic, así que manda teclado y ratón con `scripts/vmclick.ps1` y `vmtype.ps1` y haz capturas con QMP `screendump`; el uso está abajo en «Scripts del host». Invitado y host no comparten directorio, saca archivos por el ssh o scp del invitado.

Lanza un benchmark para verlo funcionar. Instala Geekbench en el invitado desde `https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`; la página oficial de descarga devuelve 403 en algunas redes, este enlace del CDN es más estable. Ejecuta `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` para saltar los dos primeros diálogos, luego una pasada con `--compute Metal`, alrededor de un minuto. Cómo se lee la puntuación y qué cuatro cosas anotar en cada pasada está en [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

Si no se instala, no empieces describiendo el síntoma, saca los logs primero. El host tiene `qemu-launch.log`; pon `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` antes de arrancar y salen más líneas. En el invitado, `sudo log collect --last 10m`. La rutina completa de tres pasos está en [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## Cuántos puntos dio esta máquina

El entorno es x86-64 macOS 26.7.3 (25G342), modelo `iMac20,1`, 6 vCPU, 8 GB de RAM, la GPU del invitado reporta `AMD - GeForce RTX 5060 Ti` y `Metal Support: Metal 4`, host Windows 11 + WHPX. La prueba es Geekbench 7 Metal compute:

| Pasada | Puntos |
| --- | --- |
| base, este build | 113,939 |
| configuración final | 114,914 |
| mismo build, mismo día, sin fijar núcleos | **117,956, el más alto medido aquí** |
| todo el proceso fijado en 0x555 | 101,215 (14.2% menos, revertido) |

Los puntos dependen solo del mismo build con los mismos parámetros de arranque. El nombre de modelo en `-cpu` es lo que se le muestra a macOS, no la CPU física de esta máquina, y cambiar `-smp` cambia la puntuación, por eso aquí solo va el número de vCPU.

En público se reporta solo Geekbench 7. Geekbench 6.5.0 corrió el día anterior: 109,598 con el host bajo carga diaria, 133,342 tras reiniciar, sin cambiar una línea de código, una diferencia de 21.7%. Ese era el estado del host en ese momento y nadie más lo puede reproducir, así que esos dos números se quedan en `results.md` como registro y no se ofrecen como algo en lo que creer.

Puntos por subprueba, los campos de plataforma tal como se registraron, la comparación con el lado Apple y qué datos no se deben comparar entre versiones de Geekbench están en [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). Cómo instalar, cómo arrancar y cómo usarlo después, incluido compilar la biblioteca del host y QEMU, dónde va el driver del invitado, preparar Geekbench y sacar la puntuación, está en [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Dónde está el interruptor de Metal 4

El invitado lee `Metal Support: Metal 4` en vez de Metal 3 gracias a tres cambios. Cada uno tiene un comentario en el código que dice cómo revertirlo. Código y razones en [docs/metal4.md](docs/metal4.md).

1. `lane()` en `crates/reims-vgpu/src/graphics/device_info.rs`, marcado `METAL4-HOST-EXPERIMENT`: la tabla de familias del host responde «soportado» para 5002.
2. `-supportsFamily:` en `guest/bundle/src/RgfxMetalDevice.mm`, marcado `METAL4-EXPERIMENT`: antes de consultar la tabla, 5002 devuelve `YES` directo.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, que implementa `MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder` y `MTL4RenderCommandEncoder` sobre los encoders clásicos y el protocolo de cable. Los punteros a función y las disposiciones de argumentos siguen rechazándose. Los puntos de entrada de creación de trazado de rayos están conectados, ver abajo.

Para quedarse en Metal 3, salta esos tres archivos al copiar el overlay.

Qué clases `MTL4` son implementaciones reales: seis, allocator, command buffer, queue, argument table, compute encoder, render encoder. Qué puntos de entrada rechazan de plano: compiler, archive, counters, argument layouts, tensor y demás. Las bibliotecas dinámicas son la excepción; `newDynamicLibrary:error:` y `newDynamicLibraryWithURL:error:` son implementaciones reales y solo funcionan cuando el host reporta `RGFX_FEATURE_DYNAMIC_LIBRARIES`. Cuáles aceptan y no hacen nada, y en qué capa se atasca cada una, protocolo de cable, backend del host u objetos privados de Apple, está escrito uno por uno en [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

El trazado de rayos tiene su propio párrafo. Actualizado el 2026-12-12: esta línea pasó de solo crear a acertar de verdad, y la cadena llega hasta el final.

- El backend Vulkan del host `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`. Las construcciones de triángulos ahora toman los bytes de vértices de la CPU del lado host. Antes los triángulos del cliente estaban en memoria shared sin búfer Vulkan correspondiente, lo que daba `bytes copied 0` y una estructura vacía; esa causa raíz ya no está.
- Cuatro comandos de cable 0x21f a 0x222, CREATE, BUILD, COPY y BUILD_INSTANCES, decodificados también en el lado host.
- La clase de objeto `MTLAccelerationStructure` del invitado, más 4 puntos de entrada de creación: size, size+resourceIndex, descriptor, size+descriptor.
- El `RgfxAccelerationStructureCommandEncoder` del invitado es un encoder real, no un marcador. Lee la primera geometría de triángulo en `MTLPrimitiveAccelerationStructureDescriptor`, toma los ids de objeto de los búferes de vértices e índices, los offsets, `vertexStride`, `triangleCount` e `indexType`, recorre los índices para el `max_vertex` real cuando se pueden leer, convierte `copy` y `copyAndCompact` en COPY y trata `refit` como construcción completa.

Medido en un invitado macOS 26.7.3, `make bundle` con 0 errores, artefacto de 2,363,336 bytes: `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Origen del rayo `(0.2, 0.2, 1.0)`, dirección `(0, 0, -1)`, triángulo `(0,0,0)-(1,0,0)-(0,1,0)`, distancia geométrica exactamente 1.0. Ese número de acierto está calculado, no es una constante devuelta.

Otra pasada en la máquina el 2026-12-12, contra el paquete de driver realmente instalado, no una recompilación. Construcción del nivel superior de instancia `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, acertando un triángulo dentro de una instancia a través del TLAS. Creación sobre búfer propio da `NON_NIL`, y `HIT 1.000` tras la construcción. Tamaño compactado devuelto `COMPACTED_SIZE: 65536`. Creación en heap `NON_NIL`, `HEAP_BUILD_STATUS: 4`. El README anterior listaba esos cuatro como no hechos; eso venía de la instantánea de fuentes del 12-08 y la medición lo anula.

El mismo día se corrigió un hueco falso en un bit de capacidad. `MTLDevice.supportsRaytracing` siempre respondía NO, `rt_platform/answers.rs` tenía `Some(false)` escrito a mano y `lane()` en `graphics/device_info.rs` lo forzaba a false otra vez, aunque las estructuras hacía tiempo que se podían construir y acertar. Ahora el bit sigue si `VK_KHR_acceleration_structure` está realmente activo, y la sonda del invitado lee `SUPPORTS_RAYTRACING: 0 → 1`. `supportsRaytracingFromRender` sigue false; los rayos desde fragmentos no están medidos. Las apps suelen preguntar este bit primero y con un NO se van directo al camino de rasterización, así que esto importaba más que rellenar stubs. El 2026-12-12 también se completó la tabla de funciones de intersección: los puntos de entrada de creación en pipeline state, 1 compute más las 5 etapas de render; la clase `RgfxIntersectionFunctionTable`; la entrada de triángulo opaco; los bindings de las cinco etapas de render y del encoder de compute. Todo implementado, y la sonda en la máquina lee `RESULT: PASS`; detalles y salida en la sección 8 de `docs/metal4-unimplemented.md`. Se corrigieron también los stubs vacíos `xxxFunctionHandleWithFunction:` de las cinco etapas de render y los cinco stubs `newVisibleFunctionTableFromXxxStageWithDescriptor:` que reenviaban al device por error. Todavía no funcionan dos cosas, ambas en la capa de traducción: intersectors propios para box y curve, y el slot donde un shader de render lee una tabla visible, `DrawInput { cause: Slot }`.

## El trazado de rayos renderiza un fotograma: una prueba completa (2026-12-15)

Lo de arriba son sondas y bits de estado. Lo de abajo es una imagen. En la terminal gráfica del invitado corre Blender 4.2.23 LTS Cycles con solo la GPU virtual activada (`AMD - GeForce RTX 5060 Ti`, Metal), renderizando el interior Barbershop de Bitterli a 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, y el SHA-256 del artefacto coincide en ambos extremos.

Los reflejos especulares, la refracción del vidrio, el sangrado de color de los rebotes repetidos y las sombras suaves de esa imagen son cosas que un rasterizador no puede producir. Una imagen basta para mostrar que la cadena de trazado de rayos llega hasta renderizar, sin apoyarse en una sonda. El comando exacto, la salida de terminal, las capturas del lado host, los hashes y el alcance están en [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Render Barbershop 2K: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, GPU virtual Metal](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Terminal gráfica del invitado: el comando exacto y la hora de inicio 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![La misma ventana de terminal: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![La Vista Previa del invitado abriendo barbershop_2k.png, nombre del archivo visible en la barra de título](docs/proof/raytracing-barbershop/preview.jpg)

| Elemento | Valor |
| --- | --- |
| Renderizador | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles path tracing |
| Dispositivo | GPU virtual, `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4 |
| Escena | Bitterli Barbershop, 1819 objetos / 559,267 triángulos |
| Salida | 2560×1440, 128 spp, `max_bounces=12`, con reducción de ruido |
| Tiempo | `RENDER_SECONDS 115.78` (fase de muestreo `Time: 01:55.58`) |
| Archivo | `barbershop_2k.png`, 4,597,878 bytes, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

El alcance sigue siendo esta única configuración QEMU + reims-vgpu. La escena oficial más pesada `loft.blend`, 561 MB, en esta máquina llega a un pico de 8.8 GB, por encima de los 7.7 GB de VRAM, y se queda en `Sample 0/128`. La tarjeta no sostiene la escena, y eso no tiene nada que ver con cómo está implementado el trazado de rayos: el mismo driver renderiza Barbershop con normalidad. Queda registrado en el documento de prueba.

## Mismo búfer, primero blit de los vértices y luego construir: corregido el 2026-12-12

Esto estaba anotado como hueco real. La medición mostró dos causas apiladas. Una, corría demasiado pronto: una construcción es un mensaje inmediato del anillo de control, así que al recibirlo armaba su propio command buffer, lo enviaba y esperaba un fence, mientras el blit solo se envía cuando el cliente hace `commit`. Dos, los vértices se leían del sitio equivocado: la proyección CPU del búfer del cliente nunca la escribe la GPU y se queda toda en ceros, y la copia del lado del dispositivo solo es correcta si la construcción llega lo bastante tarde.

El arreglo suspende la construcción (`PendingBuild`) y la descarga después del `finish_command_buffer` del command buffer que sigue. Los vértices se toman preferentemente de la copia del dispositivo por `vkCmdCopyBuffer`; los bytes de CPU se usan directo solo cuando la proyección del cliente tiene datos realmente no nulos, escritos por la CPU misma. La barrera tras la copia añade `SHADER_READ`, y el camino directo de CPU añade `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Medido tras el arreglo: `mtas_stream` (mismo búfer blit→build) pasó de `-1.000` a `1.000`, y `mtas_stream2` y `mtas_stream3` igual. `mtas_stream4`, `mtas_stream5`, `mtas_query` y `mtas_inst` (`INSTANCE_PROVEN`) no muestran regresión. El log del host concuerda: antes `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, después la misma sonda lee `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

La tabla de funciones de intersección se completó el 2026-12-12, ver el párrafo de arriba y la sección 8 del documento. Quedan dos límites en la capa de traducción, el segundo va a medias: `air.intersection` ya se puede decodificar y una función de intersección se puede registrar como entrada de función de biblioteca (`box_isect` mide `kind=BoundingBox params=5`), pero el despacho en tiempo de ejecución no está escrito, así que el comportamiento de acierto sigue igual. Meter BUILD en el flujo de comandos del invitado, la familia `RGFX_OP_*ACCEL*`, ahora es trabajo de rendimiento y no un hueco semántico.

Una cosa más hay que decir clara. El código del invitado en `overlay/guest` es una instantánea del 12-08, más vieja que el paquete distribuido. Recompilar con ella vía `make bundle` no acertó ni un triángulo (`HIT_DISTANCE: -1.000`), y devolver el paquete original restauró `1.000` de inmediato. Así que la capacidad distribuida la define el paquete binario, y la rama de instancia del overlay es código experimental sin verificar. La evidencia punto por punto y los comandos de reproducción están en la sección «Trazado de rayos» de [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## Cómo se usa este overlay

`overlay/` refleja el árbol del upstream uno a uno: 93 archivos, 8.02 MB, o cambiados por nosotros o tomados del upstream el 2026-12-12, ver la sección 7 de `docs/build.md`. Cópialo encima de un checkout del upstream y compila como dice el README del upstream.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # la compilación de QEMU, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# lo mismo en Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

Son reemplazos de archivo completo, no parches. Donde cayó un cambio en un archivo, ese archivo difiere del upstream, así que copiar el archivo entero aplica el cambio.

### Lista de archivos

| Zona | Archivos |
| --- | --- |
| Driver Metal del invitado | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Backend Vulkan | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, más `rt_platform.rs` |
| Núcleo de plataforma | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| Protocolo de cable del dispositivo | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Decodificación de comandos del invitado | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, más `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### De dónde viene esta lista

El árbol se descomprimió el 2026-12-08 a las 02:xx, 1,973 archivos llevan esa marca de tiempo. Los modificados después se tocaron luego: 40 por aquel entonces, y `dist3.log`, un log de compilación suelto, quedó fuera. La ronda de trazado de rayos tocó unos cuantos más, y la incorporación del 2026-12-12 de los módulos de proporción de ventana e iconos del upstream añadió copias de 44 archivos, así que el overlay son 93 archivos ahora, 8.02 MB. Una marca de modificación solo dice que un archivo se escribió, no que el contenido difiera del upstream. Copiar el overlay completo es seguro, los archivos sin cambios vuelven idénticos. Para hacer diff por hunks haría falta el árbol del upstream en el mismo commit, y eso no lo hicimos.

## Artefactos de compilación (adjuntos de Release)

`overlay/` es código. Los productos de compilación no van a git, están en los Releases de este repositorio. Estos archivos no son la entrega del upstream; los compilamos copiando `overlay/` sobre el código del upstream. El upstream responde por el código y no por estos archivos.

| Adjunto | Tamaño | Qué es |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | QEMU enlazado de nuevo contra la `libreims_vgpu.a` compilada de este repositorio (`--target-list=x86_64-softmmu`, `--disable-werror`). Esta máquina corre con él, y los aciertos de trazado de rayos salieron de él. Reenlazado el 2026-12-13 18:35: punto dos del trazado de rayos, el canal de búfer propio de las funciones de intersección; punto tres, el intersector de triángulos llamado en la máquina; punto cuatro, emitir rayos dentro del pipeline de render, con `supportsRaytracingFromRender` puesto a true según la evidencia de sonda; más una regresión de compilación corregida, causada por un argumento de más en el sitio de llamada del intersector de box cuando no hay búfer propio. Las cuatro sondas PASS. |
| `reims-graphics.bundle.zip` | 880,081 B (2,491,536 B descomprimido) | El bundle del driver Metal del lado del invitado, sin firmar, va en `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (no adjunto) | 295,269,924 B | Biblioteca estática, necesaria para reenlazar QEMU, junto con `lib/pkgconfig/reims-vgpu.pc` e `include/reims_vgpu.h` (76,896 B). Compílala según `docs/build.md`; si la pides, se sube. |
| `libreims_vgpu.dll` (no adjunto) | 179,615,744 B | El mismo código como DLL, para uso directo dentro del proceso del host. Igual: compílala o pídela. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B (56 MB descomprimido) | Instantánea del árbol de fuentes completo que produjo los archivos de arriba, 2,017 archivos, directorios de compilación quitados. Con él se cumple la obligación de fuentes de la GPL. |

Dónde está el código correspondiente ha cambiado. Al principio supusimos que los artefactos eran algún commit master del upstream más `overlay/`. El 2026-12-12 bajamos el upstream y comparamos archivo por archivo, y la suposición no se sostuvo.

- El HEAD del upstream era `e9ac43bc` (12-11) entonces. Contra esa base nuestro árbol difiere en el ámbito de código en 201 archivos con contenido distinto, más 24 archivos que el upstream tiene y nosotros no.
- `overlay/` tiene 93 archivos. 48 vienen de la ronda de trazado de rayos, 47 distintos del upstream y 1 idéntico. Los otros 45 se tomaron del upstream el 2026-12-12 en dos tandas: la implementación de proporción de ventana de `de3b20bd` y su módulo de iconos, 41 archivos, y el tope del pool Shared por la RAM del invitado de `a6db15eb`, incluidos `pool.rs`, `pool/takes.rs` y `pool/tests.rs`. Los restantes ~150 archivos distintos no son cambios nuestros; ese árbol mismo es otra versión que el upstream de hoy.
- También comparamos uno por uno los 323 commits del upstream entre 12-06 y 12-09. La diferencia menor seguía siendo 225 entradas, 202 cambiadas y 23 borradas. Ningún commit del upstream reproduce este árbol.

Así que estos binarios corresponden a un árbol de fuentes descomprimido el 2026-12-08 a las 02:xx más el `overlay/` actual (93 archivos). No equivale a ningún commit del upstream, por eso no escribimos un bonito «commit X del upstream más overlay». El código correspondiente es el adjunto de Release `reims-vgpu-source-snapshot-20261208.zip`: 2,017 archivos, 56 MB, con `vendor/`, `target/` y `build/` quitados y todo lo demás como estaba. Descomprímelo, copia `overlay/` completo encima, y lo que compiles son estos binarios. Cómo compilar está en [docs/build.md](docs/build.md).

El lado de QEMU no se ve afectado y se puede clavar. Base `c143c2f437a0c6388bc90091aab8518624ec1b9f`, y este repositorio no cambió ni un carácter del código de QEMU: `git status --porcelain` muestra solo `?? build-reims/`, y `git diff HEAD --stat` está vacío. Así que toma el código de QEMU del upstream tal cual.

Licencia. El código del upstream se redistribuye bajo GPL-2.0-or-later o LGPL-3.0-or-later, elige quien lo recibe, con copyright de los autores del upstream. El lado de QEMU es GPL-2.0-or-later. La GPL exige que el código correspondiente esté disponible al distribuir binarios, y `reims-vgpu-source-snapshot-20261208.zip` es ese código, así que la combinación cumple y no hay que meter el código del upstream en el repositorio git.

## Scripts del host

No había SSH en esta instalación, y el QEMU arrancado con `-display none` no tenía `hostfwd` ni directorio compartido. Estos scripts eran la única forma de manejarlo.

| Script | Función |
| --- | --- |
| `scripts/launch-qemu.cmd` | el comando de QEMU que esta máquina corre de verdad: WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` 2560x1440, red user. Las rutas de dentro, `D:\ReimsVMs` y la ubicación de QEMU, son las de esta máquina; cámbialas. |
| `scripts/qmp.ps1` | envía un comando QMP por el socket unix (`-Socket`), por ejemplo `screendump` |
| `scripts/qmpseq.ps1` | una sesión QMP completa: captura, luego teclas una a una por qcode cada 120ms, o escribir un bloque de texto |
| `scripts/vmclick.ps1` | manda `WM_MOUSEMOVE`, `WM_LBUTTONDOWN` y `WM_LBUTTONUP` a la ventana de QEMU para hacer clic en el invitado, con coordenadas del framebuffer del invitado |
| `scripts/vmtype.ps1` | escribe texto en el invitado tecla a tecla, mayúsculas y símbolos por combinaciones de shift |
| `scripts/vmdrag.ps1` | arrastra una ventana dentro del invitado |

`vmclick.ps1` existe porque la inyección de ratón integrada de QMP no funciona aquí. Cada `input-send-event` con `btn` o `rel`/`abs` devuelve `{"return": {}}`, y el invitado ni se mueve ni ve el clic. El teclado por QMP funciona, siempre que los eventos vayan de uno en uno; 30 o más de golpe y se pierden teclas. Alinea el área cliente de la ventana con el framebuffer del invitado uno a uno (esta VM es 2336x1316, origen de ventana en pantalla 112,24) y las coordenadas enviadas equivalen a las del invitado.

## Cuando algo se rompe: saca el log primero

No describas el síntoma primero, entrega el log primero. Con un log se puede señalar la capa, si es el backend Vulkan del host, el protocolo de cable, el driver del invitado o la app misma; sin él solo queda adivinar. Los tres pasos de abajo van de rápido a completo, da todos si puedes.

Paso uno, el log del host. Un comando en Windows basta. El script de arranque ya redirige stdout y stderr de QEMU a `D:\ReimsGo\qemu-launch.log`, así que el log siempre está. Para líneas de driver más finas, pon una variable de entorno antes de arrancar:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace es lo más completo, pero enorme
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Adjunta `host-tail.log`. Si el tiempo entre reproducir y fallar es corto, mejor el `qemu-launch.log` entero.

Paso dos, el log del invitado, elige uno de dos. El de menos esfuerzo, un archivo para enviar, pide la contraseña de admin:

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Solo texto, sin paquete:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` es un archivo único, mándalo como adjunto. `rgfx-client.log` es texto plano, fácil de pegar en el mensaje.

Paso tres, el comando que corriste. Para cualquier comando de render, sonda o reproducción de app, añade `2>&1 | tee run.log` para que el log y el comando exacto queden juntos. Como la prueba de trazado de rayos de este repositorio, un comando da a la vez qué era el comando y qué fue el resultado:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

Trae estas cuatro cosas y las preguntas de seguimiento casi se acaban:

1. configuración, la salida de `system_profiler SPDisplaysDataType` en el invitado (nombre de GPU, versión de Metal, VRAM), más CPU, RAM y versión de Windows del host;
2. `host-tail.log` o el `qemu-launch.log` entero;
3. `rgfx.logarchive` o `rgfx-client.log`;
4. pasos de reproducción, cada comando desde el arranque hasta el fallo, reducido a la escena más pequeña que puedas, porque una escena más pequeña se localiza más rápido.

Con las cuatro, la mayoría de los problemas se localizan en una pasada. Sin logs solo queda probar y errar, el camino más lento para ambos lados.

## Límites

- `vendor/qemu` no está aquí; es el submódulo del upstream.
- No se suben binarios: la imagen de disco de macOS, los productos de compilación de QEMU y las toolchains se quedan fuera, y los pocos archivos grandes que se compilan viven solo en adjuntos de Release.
- Un host, una GPU, un build de macOS. Los números se midieron en esta máquina, y la variación citada en el texto es entre pasadas repetidas en ella, no entre máquinas.
- Las puntuaciones de Geekbench 6 y Geekbench 7 no son comparables; detalles en la página de detalle del benchmark.

## Licencia

Los archivos bajo `overlay/` son trabajo del upstream, redistribuido bajo los términos del proyecto: GPL-2.0-or-later o LGPL-3.0-or-later, elige quien lo recibe, copyright de los autores. Ver `LICENSE` y `LICENSES/` del upstream. Los documentos y scripts escritos aquí se entregan bajo los mismos términos. Metal y macOS son marcas de Apple Inc.; este repositorio no tiene relación con Apple Inc. ni con los autores de reims-vgpu, y no está respaldado por ellos.
