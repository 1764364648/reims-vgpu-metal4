# Stubs de Metal 4: qué construimos de verdad, qué sigue vacío y por qué

<!-- edición es · 1:1 con la edición china de referencia · secciones, tablas y salidas medidas conservadas literalmente -->

Este documento responde a tres cosas: qué clases `MTL4` del bundle invitado son implementaciones reales, qué puntos de entrada se rechazan de plano, cuáles se aceptan sin hacer el trabajo y dónde bloquea cada uno. Al final hay una sección específica sobre el estado de los stubs de ray tracing, porque ahí han cambiado muchas cosas en los últimos días.

Todas las afirmaciones van con evidencia de código: `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, números de línea según ese overlay.

> **Ámbito de aplicación (importante)**: todo lo que sigue — juicios sobre el estado de implementación, salidas de sonda, cifras de rendimiento, comandos de reproducción y conclusiones — **solo se ha medido en la única configuración auto-construida del autor**: host Windows más invitado x86_64 macOS (QEMU + reims-vgpu), GPU del lado invitado medida como `AMD - GeForce RTX 5060 Ti`, con las versiones de driver y bundle vigentes en las fechas indicadas. **En otra máquina, otra GPU, otra versión de driver, otro host o otra plataforma invitada no se garantiza ni que funcione ni que los resultados coincidan.** Nada aquí respalda entornos ajenos; mandan tus propias medidas.

## 一、Las clases MTL4 realmente implementadas: seis clásicas más las dos del compilador (revisión 2026-12-15)

De entre los objetos `MTL4` que exige Metal 4, seis están implementados. Todos pasan por el mismo protocolo clásico del cable: no existe transporte propio de Metal 4.

| Clase | Protocolo implementado | Qué hace realmente | Límite conocido |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | simple jeton: la asignación no ocupa memoria, `allocatedSize` es 0, `reset` no hace nada | no hay camino de recuperación por allocator en el cable; la memoria sale de la command buffer clásica |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | toma un `MTLCommandBuffer` de la única cola clásica del dispositivo en cada `beginCommandBuffer…`; `renderCommandEncoderWithDescriptor:` y `computeCommandEncoder` crean encoders reales; `endCommandBuffer` solo contabiliza; al hacer submit, `rgfxSubmit` valida la command buffer clásica; el grupo de depuración pasa de largo | Metal 4 no tiene resolución de dependencias en GPU; el orden codifica el orden de envío |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` llama a `rgfxSubmit` uno a uno; `signalEvent:value:` y `waitForEvent:value:` pasan por un buffer clásico con esa única operación, manteniéndose en el orden de codificación | sin drawable, sin sparse mapping |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | guarda cuatro nombres por slot: dirección GPU del buffer, ID de recurso del buffer, ID de textura, ID de sampler | `setAddress:attributeStride:atIndex:` guarda también el stride (`_bufferStrides`, y el encoder de render envía de verdad `setVertexBuffer:offset:attributeStride:atIndex:`) ; la tabla misma no lía nada, la liaison ocurre en `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | fija el pipeline, `setArgumentTable:` con resolución y liaison por slot, memoria de grupo, `dispatchThreadgroups:…`, `dispatchThreads:…` (convirtiendo threads a grupos), dispatch indirecto por dirección GPU (resolución de buffer y offset primero), `endEncoding` | `setImageblockWidth:height:` es una llamada vacía; `dispatchThreadsWithIndirectBuffer:…` no codifica nada |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | copia íntegro un `MTL4RenderPassDescriptor` a un pass clásico (attachments, valores de clear, load/store, tamaño, `visibilityResultBuffer`), separa `setArgumentTable:atStages:` en etapas vertex, fragment y tile, y llama a los setters clásicos slot a slot; `endEncoding` cierra | el resto de selectores van por `forwardingTargetForSelector:` al encoder clásico; lo que no se relaya no tiene implementación propia |

Un punto que se suele leer mal: el comentario de cabecera (hacia las líneas 471–485) sigue diciendo que los encoders Metal 4 « todavía no están aquí » y que `renderCommandEncoderWithDescriptor:` y `computeCommandEncoder` siguen devolviendo nil. **Ese comentario es más antiguo y hoy está desfasado.** Los dos puntos de entrada devuelven encoders reales.

También están cableados dos selectores privados: `newCommandQueue4` devuelve una `MTL4CommandQueue` normal y `newDevicePoolAliasedCommandAllocator` un allocator normal. Como este último no ocupa memoria de todos modos, « aliasing » ya no es aliasing.

## 二、Puntos de entrada que rechazan de plano: nil, error o una línea de log unsupported

> **Verificación del 2026-12-14 (invitado `~/r/guest/bundle/src`, 223 archivos, estado 12-14)**: los ocho puntos de esta sección ya no son rechazos. El paquete del cable contiene las clases y los cuerpos; cada línea lleva « **implementado en 12-14** » con archivo y línea. El `overlay/guest/bundle/src` del repositorio es la instantánea de 18 archivos del 12-08 y sigue en la versión de rechazo. Esa fue justamente la causa del error de esta sección, y no una regresión de la implementación. « Implementado », en las clases de contadores, quiere decir: el objeto y el almacenamiento existen de verdad, pero los valores de muestreo se rellenan con `MTLCounterErrorValue` (0xFF…) o 0. El punto de entrada, pues, no devuelve nil, pero los valores no son contadores GPU reales. Estas dos cosas hay que decirlas por separado.

### Compilador y datos de pipeline

| Punto de entrada | Retorno | Dominio/código de error | Razón |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **implementado en 12-14**: `RgfxMTL4Compiler` (no nil) | ninguno (sin error) | La frase anterior « no hay clase de implementación ni comando de compilación en el cable » seguía la instantánea 12-08. El cable `Unsupported.mm:262` devuelve `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`, `RgfxMTL4Compiler.mm` (`@implementation` línea 1589) reenvía el `MTL4LibraryDescriptor` al `newLibraryWithSource:options:error:` clásico del dispositivo, y `RgfxMTL4CompilerTask` (línea 1904) cubre la forma completionHandler. `pipelineDataSetSerializer` sigue nil, porque no hay serialización de conjunto en el cable; las dos variantes `newDynamicLibrary:` del compilador avisan explícitamente « Dynamic libraries have no creator on this device » |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1 (`MTLDeviceErrorNotSupported`), « Device does not support Metal 4. » | no hay camino de archive/inverse-archive, así que cualquier URL (incluida nil) se rechaza |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | log | no hay comando de cable correspondiente a la serialización de conjunto de pipelines |
| `newPipelineLibraryWithFilePath:error:` | nil | log | el formato de archivo de biblioteca de pipelines es privado de Apple |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 → `MTLBinaryArchiveDomain` 2 « At least one option must be set. » ; options≠0 → unsupported | el punto de entrada binary library de Metal 4 se rechaza igual. **Pero la cadena clásica `MTLBinaryArchive` está viva**: `newBinaryArchiveWithDescriptor:` crea realmente un objeto (`RgfxMetalDevice+Pipelines.mm:1218`), `RgfxBinaryArchive` tiene un add completo (pipeline compute, render, tile y mesh, function, library) y `serializeToURL:error:` (comprobación del directorio padre, ensamblado con `rgfxWriteArchiveFile`, escritura atómica con `RgfxWriteFileWhole`, `RgfxBinaryArchive.mm` desde la línea 666 más `RgfxBinaryArchiveFile.cpp`). La frase anterior « una binary library exige serializar la salida de compilación, ausente del cable » ya solo vale para Metal 4 |

### Contadores y marcas de tiempo

| Punto de entrada | Retorno | Razón |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **implementado en 12-14**: `RgfxCounterHeap`, no nil (nil solo si descriptor nil o `count==0`) | el paquete del cable contiene `RgfxCounterHeap.mm`: buffer compartido `count * 8B` del driver, valor inicial 0 (« nadie escribió » equivale al valor de resolve inválido 0), `resolveCounterRange:` e `invalidateCounterRange:` hacen trabajo real. La frase anterior « no hay comando Metal 4 counter heap en el cable » apuntaba a la ausencia de un comando de escritura de entrada en GPU; el punto de entrada mismo no rechaza |
| `newCounterSampleBufferWithDescriptor:error:` | **implementado en 12-14**: `RgfxCounterSampleBuffer`, no nil | `RgfxMetalDevice+Resources.mm:640` crea un objeto real, `RgfxCounterSampleBuffer.mm` deduce el stride de `counterSet.counters` (conjunto vacío contado como 1), crea un `MTLBuffer` compartido y lo rellena con `memset(0xFF)`; todas las muestras se leen como `MTLCounterErrorValue`, así que no hay contadores reales. Solo si descriptor es nil o `sampleCount==0` se obtiene `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **resolve real**: delega a `resolveCounterRange:` (el compartido devuelve valores, el privado o un rango fuera de límites devuelve nil) | el « nil » anterior contradice la fuente: `Resources.mm:663` devuelve `return [buffer resolveCounterRange:range]` |
| `writeTimestampIntoHeap:atIndex:` | **escribe en silencio y no registra log** | `Unsupported.mm:674` tiene un cuerpo vacío, el comentario avisa: esta vía no lleva petición de timestamp, la entrada queda 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **realmente implementado**: resuelve la dirección GPU de la `MTL4BufferRange` con `RgfxAddressIndex` a un buffer y envía una copia clásica | el « unsupported » anterior contradice la fuente: `Unsupported.mm:682` es una implementación real |

### Ray tracing: crear, ligar, construir, instancias, heap, tamaño compacto y blit→build en el mismo buffer, todos pasan

Hay que separar: el lado host estaba listo desde hace tiempo, la clase de objeto invitada, los puntos de entrada de creación y el encoder de construcción están implementados y han tocado en un invitado macOS real (`HIT_DISTANCE: 1.000`). **La frase de más arriba en este documento, « el encoder de construcción todavía devuelve nil », está desfasada**; vale esta sección y la sección « estado de implementación » al final. Además, la segunda medición del 2026-12-12 refutó los cuatro puntos « restantes » de la versión anterior (construcción de instancias, creación en heap, creación sobre buffer propio, reescritura de tamaño compacto): con el paquete del driver realmente instalado, los cuatro pasan, la evidencia está en « Segunda medición » abajo. El mismo día quedó cerrada la grieta semántica « en la misma command buffer, escribir vértices por blit y luego construir »: `mtas_stream`, `stream2` y `stream3` pasan todos de `-1.000` a `1.000`, y `mtas_query` y `mtas_inst` no regresan. La frase « queda exactamente una grieta real: la tabla de funciones de intersección » queda **anulada por la revisión del 2026-12-15**: la tabla ya pasa en el pipeline state (entradas, cinco etapas de render más el encoder de compute, y la lectura del slot de tabla visible en el shader de render, todo PASS en máquina real). Lo único que sigue sin pasar es 8.16 (un dispatch, varias tablas con sus propios parámetros de intersector) más la entrada de device `newIntersectionFunctionTableWithDescriptor:` que aún devuelve nil. Véase la sección 9.

**La parte ya implementada (todo añadido por nosotros, ausente upstream):**

| Capa | Qué se hizo realmente | Cómo se verifica |
| --- | --- | --- |
| Backend Vulkan del host | creado `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` (67 447 bytes, 1 342 líneas): `make`, `build_triangles`, `build_instances`, `copy_to` (con formato compacto), `sizes_for_triangles`, `gpu_address`, `destroy`, hasta `VkAccelerationStructureKHR` | upstream `rt_platform/` tiene solo 7 archivos y `acceleration.rs` **falta** |
| Objeto de plataforma | tres huecos en `core/platform/device.rs` (`new_acceleration_structure`, build, copy); `rt_platform.rs`: `type AccelerationStructure = acceleration::Acceleration`, `pub mod acceleration` | esos miembros de los dos archivos no existen upstream |
| Protocolo del cable | **seis comandos**: `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222), `_BUILD_BOXES` (0x223), `_BUILD_CURVES` (0x224) — `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687-1707` (la edición anterior sólo listaba los cuatro primeros) | en `wire.rs` upstream `ACCELERATION_STRUCTURE` aparece una vez y cero comandos |
| Decodificador host | **seis ramas** en `crates/reims-vgpu/src/graphics/decode/mod.rs` (números de línea re-verificados el 2026-12-15 contra el snapshot overlay): CREATE (5494), BUILD (5513), COPY (5635), BUILD_INSTANCES (5653), BUILD_BOXES (5725), BUILD_CURVES (5787); los números antiguos son anteriores a box y curve, con ciclo de vida por ID de objeto (`ObjHandle::AccelerationStructure`) | no hay ramas de esos comandos en el decodificador upstream |
| Liaison invitada | `setAccelerationStructure:atBufferIndex:` en compute (op 8224) y las cinco etapas de render vertex/fragment/tile/object/mesh (op 4191), pasan de **implementación vacía a codificación real** (`computeSetAccelerationStructure` / `renderSetAccelerationStructure`) | upstream la línea es `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`, no sale un byte |
| Cabecera C | `include/reims_graphics_wire.h` sincronizada con esas seis operaciones (0x21f-0x224) y las de liaison | ausente upstream |

**Añadido el 2026-12-12 y compilado en el invitado real:**

| Capa | Qué se hizo | Archivo |
| --- | --- | --- |
| Clase de objeto invitada `MTLAccelerationStructure` | creada `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`; fábrica `+accelerationStructureWithSize:type:device:serializer:`; `size` es el tamaño de creación, `gpuAddress` vale 0 (la colocación la hace el host y el create del cable no lleva dirección), `allocatedSize` = size, `storageMode` y `resourceOptions` en Private, `hazardTrackingMode` Tracked, `cpuCacheMode` DefaultCache; `dealloc` pasa por `rgfxRetireThen:nullptr`, el mismo camino de recuperación que los otros recursos | `RgfxAccelerationStructure.h` / `.mm` (nuevos) |
| Puntos de entrada de creación del dispositivo | cuatro creaciones reales: `newAccelerationStructureWithSize:`, `…WithSize:resourceIndex:`, `…WithDescriptor:`, `…WithSize:withDescriptor:`; las tres últimas leen el nivel bottom/top del `type` del descriptor (ausente = bottom level 1). Las dos variantes `…WithBuffer:offset:` de la instantánea devuelven nil (razón de entonces: el create no tiene campo buffer, devolver un objeto « puesto sobre el buffer propio de la app » habría sido mentira). **La versión del paquete del cable implementó las dos, medido `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`** | `RgfxMetalDevice+AccelerationStructure.mm` (nuevo) |
| Comando del cable | `RgfxSerializer::createAccelerationStructure(size, ty)`: reserva `obj_id`, rellena `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}` y publica `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f); si `size==0` devuelve valor vacío | `RgfxSerializer.hpp` / `.cpp` |
| Consulta de tamaño | `accelerationStructureSizesWithDescriptor:` estima desde el número de triángulos: estructura 160 B por triángulo más 4096 B de página inicial, scratch 224 B por triángulo, todo redondeado a 4 KiB; `heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` calculan igual, alineación 4096. **Estimación generosa**, para que el `VK_BUFFER` que el host asigna a ese tamaño alcance siempre | `RgfxMetalDevice+Queries.mm` |
| Tabla de rechazo | en `RgfxMetalDevice+Unsupported.mm` los seis selectores de creación y `accelerationStructureSizesWithDescriptor:` salen del rechazo, solo queda `newIntersectionFunctionTableWithDescriptor:` (re-verificado el 2026-12-15 en el paquete vivo: esa entrada sigue diciendo `RGFX_UNSUPPORTED(kRayTracing); return nil;` en la línea 314, así que las tablas deben crearse sobre un pipeline state) | `RgfxMetalDevice+Unsupported.mm` |

**Evidencia de compilación (no solo archivos modificados, sino compilados en el invitado):**

- Entorno: `hhh@hhhdeiMac`, Darwin 25.6.0 / macOS 26.7.3, `xcrun clang++` con `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`.
- `cd /tmp/R5/guest/bundle && make bundle` → código de salida 0, `grep -c "error:"` = 0, salida `build/reims-graphics.bundle` de 2 350 536 B.
- Los objetos nuevos están presentes: `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20 584 B), `RgfxMetalDevice+AccelerationStructure.o` (5 616 B).
- Símbolos de la salida: `nm -gU` muestra `_OBJC_CLASS_$_RgfxAccelerationStructure`, `_OBJC_METACLASS_$_RgfxAccelerationStructure`, `__ZN14RgfxSerializer27createAccelerationStructureEyj` ; `strings` muestra el nombre de clase y los cinco selectores `newAccelerationStructureWithSize…`.
- El único error de la primera pasada fue que `RgfxAccelerationStructure.mm` usaba `rgfxLogFirst` sin incluir `RgfxLogOnce.hpp`; tras añadir el include: 0 errores.

**Evidencia de ejecución (máquina real, driver nuevo instalado en la ruta de carga del sistema):**

El programa de prueba `mtas_create.m` (`MTLCreateSystemDefaultDevice()` → crear la estructura → consultar tamaños → consultar el encoder), segundo artefacto (2 355 288 B, 00:48), instalado en
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
(`/Library/GPUBundles/reims-graphics.bundle` apunta ahí) y ejecutado en su sitio:

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
exit code = 0
```

Tres conclusiones: la creación funciona de verdad (la lógica invitada solo devuelve nil si el host rechaza o el estado no es OK; aquí es `NON_NIL`, luego CREATE atravesó el cable hasta el host y el host respondió OK). Para 1000 triángulos se estimaron 167 936 / 229 376 B, coherente con 160 B y 224 B más el alineado de página de 4 KiB. En el momento de la prueba el selector del encoder existía pero devolvía nil (el segundo punto de abajo cuenta cómo se volvió objeto real).

Defectos encontrados y corregidos en esa pasada (todos forman parte de la implementación):

1. La estimación de tamaño solo leía el `triangleCount` del propio descriptor y daba 0 en un `MTLPrimitiveAccelerationStructureDescriptor` (geometrías en el array `geometryDescriptors`), así que apenas anunciaba 4096 B para 1000 triángulos — infraponderación. Ahora se suma `geometryDescriptors` y los descriptores de instancia se cuentan por `instanceCount` (una unidad por instancia, generoso).
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` no tenían entonces ninguna implementación en el driver, y una llamada de la app moría con `unrecognized selector`. Los dos selectores se rellenaron primero (devolviendo nil), **y luego se convirtieron en encoder real**: `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` líneas 1869–2118, 250 líneas), con `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:`, `copyAccelerationStructure:toAccelerationStructure:`, las dos sobrecargas `refitAccelerationStructure:` (implementadas por reconstrucción completa) y `copyAndCompactAccelerationStructure:toAccelerationStructure:` (por copia), más `endEncoding` ; en la máquina real `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`. **Estos dos selectores ya no devuelven nil, y el « siempre RGFX_UNSUPPORTED » anterior está desfasado.**

**Lo que no está hecho todavía:**

| Grieta | Estado | Bloqueo |
| --- | --- | --- |
| BUILD / COPY en el flujo de comandos | el invitado sigue usando un mensaje inmediato por el anillo de control (`RgfxSerializer.cpp` línea 1110 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`, `wire.rs` no tiene `RGFX_OP_*ACCEL*`). **El 2026-12-12 se añadió un flush diferido del lado host**: el punto de flush es después del `finish_command_buffer` de esa buffer, y los vértices se leen de la copia del lado GPU; así la misma buffer pasa de `-1.000` a `1.000` del blit al build | semánticamente equivalente, solo un envío de más; para el orden de codificación Metal exacto hace falta una familia de operaciones en el protocolo, es un punto de optimización |
| Tabla de funciones de intersección | **añadida el 2026-12-12**: puntos de entrada de creación a nivel de pipeline (1 compute y 5 render, todas las etapas), clase `RgfxIntersectionFunctionTable`, entradas de triángulo opaco, liaison en las cinco etapas de render y el encoder compute; sonda en la máquina real `RESULT: PASS` (ver « 八 ») | quedan solo los intersectors personalizados (box/curve) y la lectura de la tabla dentro de un shader de render; ambas están en la capa de traducción, detalles en « 八 » |
| AS en heap | en la instantánea, `RgfxHeap.mm` rechaza en 5 sitios (líneas 679/685/692/699/707); **el paquete del cable lo implementó**: `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | la instantánea va por detrás del paquete; hay que recuperar las fuentes correspondientes del paquete o añadir a la instantánea el ID de heap más el offset del CREATE |
| Construcción de instancias del invitado | en la instantánea, el cuerpo del método solo lee `geometryDescriptors.firstObject`, exige un `vertexBuffer` y sale en cuanto ve un descriptor de instancia; **el paquete del cable lo implementó**: `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | mismo « instantánea detrás del binario »; la rama de instancia añadida en el overlay diverge de la implementación del paquete y es código de prueba no verificado |
| AS sobre el buffer propio de la app | las dos variantes de la instantánea devuelven nil (`RgfxMetalDevice+AccelerationStructure.mm` líneas 73/79); **el paquete del cable lo implementó**: selector presente, `NON_NIL`, tras build `HIT 1.000` | como arriba |
| Reescritura del tamaño compacto | las dos sobrecargas de la instantánea avisan `RGFX_UNSUPPORTED`; **el paquete del cable lo implementó**: `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | como arriba |

**Por qué el encoder ya funciona aunque la semántica aún no sea estricta:**

CREATE, BUILD, COPY y BUILD_INSTANCES se tratan en el host como **mensaje inmediato por el anillo de control** (`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220, ejecutado en el acto en `decode/mod.rs` línea 5513), mientras los blits y compute de una command buffer clásica son operaciones ordenadas por la GPU. Este desfase se cerró en el host el 2026-12-12: el build se deja primero en espera al recibirlo (`PendingBuild` / `deferred_builds`) y solo se ejecuta después del `finish_command_buffer` de la command buffer siguiente, leyendo los vértices preferentemente de la copia del lado GPU (el mapeo invitado nunca lo reescribe la GPU; solo las partes escritas por la CPU son distintas de cero). Resultado: `STREAM_HIT_DISTANCE` pasa de `-1.000` a `1.000`, `stream2` y `stream3` vuelven a la normalidad, `query` e `inst` no regresan. Para el orden de codificación Metal exacto, BUILD debería pasar a ser una operación real del flujo de comandos (el invitado `RgfxEncoder` añade, el host `decode` recibe una rama de operación), pero es un punto de optimización, no una grieta.

En una frase: **creación, liaison, construcción de triángulos, consulta de rayo, construcción de instancias, creación en heap, creación sobre buffer propio, reescritura de tamaño compacto y blit→build en el mismo buffer pasan todos con el paquete del driver del cable; en la máquina real `HIT_DISTANCE: 1.000`, incluso atravesando una TLAS. La única grieta real que queda es la tabla de funciones de intersección.**

### Punteros de función y funciones binarias

- `functionHandleWithBinaryFunction:` → nil. El cable tiene el comando clásico de function handle (0x236), pero falta el objeto `MTL4BinaryFunction` mismo: sin compilación ni serialización no se puede hablar de handle.

### Bibliotecas dinámicas: dos realmente implementadas, cuatro rechazadas

El borrador anterior decía « todas nil, esa capa no existe en el cable ». Contradice la fuente y se corrigió tras la verificación del 2026-12-12:

| Punto de entrada | Realidad | Evidencia |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **realmente implementado**: exige `MTLLibrary.type == MTLLibraryTypeDynamic`, pasa por `RgfxDynamicLibrary` más `createDynamicLibrary`, y el host debe devolver OK o no hay objeto; para uno no dynamic, `MTLBinaryArchiveDomain` 5 (mismo texto medido en un Mac x86) | `RgfxMetalDevice+Pipelines.mm:680` ; `RgfxSerializer.cpp:1530` ; `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` en `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **realmente implementado**: lee el `.metallib` y reporta errores como el Mac x86 (URL nil, fallo de lectura, falta la slice AIR, tipo no dynamic) | mismo archivo desde la línea 725 |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | siguen nil, `MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

Que se pueda usar depende también del host: sin el trait `RGFX_FEATURE_DYNAMIC_LIBRARIES` se obtiene `setCarriesDynamicLibraries(false)` y los dos primeros también avisan unsupported (`RgfxMetalDevice.mm:1356`). La formulación correcta es « protocolo y lado invitado presentes, el host debe anunciar ese trait para que pase ».

### Objetos de disposición de argumentos

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Los argumentos de este proyecto se tratan en el host según la disposición del descriptor (`RgfxArgumentEncoder`); el modelo de objeto de disposición de Apple no se usa nunca, un objeto de disposición invitado no tendría sentido en el cable.

### Recursos, sparse y varios

| Punto de entrada | Retorno | Razón |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (dos sobrecargas) | nil + `MTLTensorDomain` / `InternalError` | no hay comando tensor en el cable ni backend en el host |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | el dispositivo no crea heaps sparse, el placement sparse no tiene dónde ponerse |
| `newSharedTextureWithHandle:withResourceIndex:` | **implementado en 12-14**: delega a `newSharedTextureWithHandle:` y devuelve una textura compartida real | el « nil, el llamante no puede dar ID » anterior contradice la fuente: `RgfxMetalDevice+Resources.mm:354/378`, comentario: « un handle compartido lleva el nombre que le dio el proceso creador, el lado que abre lo conserva, y el llamante no impone resourceIndex » |
| `newTextureViewPoolWithDescriptor:error:` | **implementado en 12-14**: `RgfxTextureViewPool` (no nil) | el « no hay pool de vistas en el cable » anterior contradice la fuente: entrada `Unsupported.mm:299`, `@implementation` línea 1440; dentro hay un array de slots `resourceViewCount`, `setTextureView:atIndex:` crea vistas reales (`newTextureViewWithPixelFormat:` y similares) y `rgfxStore:atIndex:` registra la vista en el directorio de nombres usado para resolver las tablas de argumentos y devuelve `gpuResourceID` |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | ningún concepto correspondiente en el cable |
| `newRenderPipelineStateWithTileDescriptor:…` (sync y async) | error en callback | no hay creación de pipeline tile en el cable; el render tile solo es parcialmente posible dentro del render pass |
| `newLogStateWithDescriptor:error:` | error `MTLLogStateErrorDomain` / `Invalid` | no existe estado de log de shader, ni en el cable ni en la runtime host |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | encoder ML de Metal 4: cero comandos `MACHINE_LEARNING` en el cable |
| `signalDrawable:` / `waitForDrawable:` de `MTL4Queue` | log unsupported | la presentación sigue usando drawables clásicos, la cola Metal 4 no tiene semántica de presentación |
| `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` de `MTL4Queue` | log unsupported | no hay comando de cable para el mapeo de páginas sparse |

## 三、Aceptados pero degradados — y dos implementaciones que se tomaron por no-op

Estos tres puntos no avisan ningún error pero hacen realmente menos, lo que hace creer que todo se ha tenido en cuenta:

| Punto de entrada | Realidad |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **desde 12-14 el stride ya no se pierde**: se guarda junto a la dirección en `_bufferStrides`, y el encoder de render envía de verdad `setVertexBuffer:offset:attributeStride:atIndex:` consumiendo el slot (`RgfxMetalDevice+Unsupported.mm:987–995` escribe, `:1364` usa). El « el stride se tira » anterior describe el comportamiento 12-08 |
| `renderCommandEncoderWithDescriptor:options:` | el encoder sí se crea y se relaya a la variante sin `options`, las `options` se tiran: el particionado paralelo/interrumpible de Metal 4 no existe en el cable clásico (`Unsupported.mm:550`) |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`, add/remove residency de `MTL4Queue` | el lado invitado **sí lo sigue**: la clase `RgfxResidencySet` está implementada (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1` (`RgfxResidencySet.h:62`), un NSCountedSet cuenta los usos, las asignaciones se retienen en el orden de envío y las IOSurface se nombran al submit; si no hay comando residency en el cable es porque el host mantiene de todos modos esa asignación residente desde la creación hasta la liberación, así que la semántica ya se cumple |

**Implementaciones que el borrador juzgó mal y hemos corregido (no son no-op):**

- `setImageblockWidth:height:` se comporta distinto en las tres clases (reescrito tras la verificación del 12-14, cuando las tres iban en el mismo saco): **`RgfxComputeCommandEncoder` codifica de verdad** (`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → host `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`, `rt_platform/compute.rs:363`) ; **`RgfxIndirectComputeCommand` del ICB también codifica de verdad** (`RgfxIndirectCommandBuffer.mm:1120`) ; **`RgfxMTL4ComputeEncoder` sigue vacío** (`RgfxMetalDevice+Unsupported.mm:1152` es `(void)width; (void)height;`). Así que la tabla del capítulo 1 dice « el encoder MTL4 es una llamada vacía » — es correcto, y el borrador que lo tenía por falso era él mismo el error.
- `pushDebugGroup:` / `popDebugGroup:` de `MTL4CommandBuffer`: relayados a la buffer clásica, funcionan realmente desde el principio (el borrador ya lo tenía así, se conserva).

Si algún día una app se comporta raro bajo Metal 4, conviene mirar esta tabla primero: puede que haya seguido un camino « aceptado pero degradado ».

## 四、Por qué no pasa: cinco raíces

1. **Falta el paquete correspondiente en el cable.** Contadores, ML, drawable, tensor, conjuntos de pipelines, pools de vistas — se busca el nombre de los comandos en `wire.rs` y no aparece ninguno. Añadir una operación no es una línea, sino trabajo simultáneo en el encoder invitado, el decodificador host, el backend Vulkan y esa cabecera C.
2. **Falta el backend en el host.** Aun con el paquete, el host tiene que tener algo que ejecutar: pipelines tile, heaps sparse e inferencia ML no tienen ninguna implementación existente.
3. **Parte de la semántica Metal 4 empuja hacia objetos privados de Apple.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, objetos de disposición — su comportamiento está definido en el driver de Apple; el bundle solo puede construir un equivalente, y un equivalente exige o comandos nuevos en el cable o conocer el formato binario de Apple.
4. **Conflicto estructural con el protocolo clásico del cable.** Metal 4 dice « la tabla liga, los threads planifican, la cola envía », el cable clásico dice « el slot liga, los grupos planifican, una cola ». Lo que se puede alinear se alinea (tabla→slot, threads→grupo, commit→commit clásico) ; lo que no (threads-per-grid indirecto, options del encoder de render paralelo) no se codifica y no se presenta como implementado.
5. **A veces solo faltaba el último eslabón.** El ray tracing es de esos, y el 2026-12-12 se levantaron dos eslabones seguidos: backend Vulkan host (`rt_platform/acceleration.rs`, 67 447 B), cuatro comandos del cable, decodificador host, liaison invitada, clase invitada `MTLAccelerationStructure` con cuatro puntos de entrada de creación **y el encoder de construcción (`RgfxAccelerationStructureCommandEncoder`, BUILD/COPY de verdad, en la máquina real `HIT_DISTANCE: 1.000`)**; construcción de instancias, creación en heap y reescritura de tamaño compacto también pasan con el paquete del cable. La tabla de funciones de intersección ya no es un eslabón pendiente: pasa en el pipeline state y sus sondas dan PASS (véase la sección 8); sólo quedan 8.16 (un dispatch, varias tablas con sus propios parámetros) y la creación a nivel de device que devuelve nil. Queda además el punto de optimización de que BUILD pase del mensaje inmediato por el anillo de control a una operación del flujo de comandos.

## 五、Qué falta para avanzar

| Capacidad a añadir | Dónde intervenir | Dificultad |
| --- | --- | --- |
| Ray tracing Metal 4 | el encoder de build ya es usable, y con el paquete del cable pasan construcción de instancias, creación en heap, creación sobre buffer propio y reescritura de tamaño compacto. Quedan dos cosas: ① pasar BUILD/COPY del mensaje inmediato por el anillo de control a operaciones del flujo de comandos (el invitado `RgfxEncoder` añade, el host `decode` recibe una rama de operación) ; ② la tabla de funciones de intersección (hace falta primero tabla llamable y mapeo de SBT en el host) | el momento: un blit que rellena vértices en el mismo buffer debe ir antes del build, así que a la larga hace falta el flujo de comandos (hoy equivalente por el flush diferido del host). La tabla de intersección supone la cadena binary function / function handle |
| Compilador Metal 4 / conjuntos de pipelines | operaciones nuevas: descriptor de pipeline → binario, y serialización del conjunto | en el host una segunda cadena de compilación, a fusionar con la clásica o a llevar en paralelo |
| Contadores / timestamps (`MTL4CounterHeap`) | una operación de consulta de timestamp GPU más `vkCmdWriteTimestamp` en el host | conversión de dominio de tiempo, disposición del buffer de resolve |
| Encoder ML | una familia de operaciones nuevas y un backend | hoy totalmente vacío, sin base reutilizable |
| sparse / placement sparse | heaps sparse en el host más comandos de mapeo de páginas | el modelo de memoria de vídeo del dispositivo QEMU debe poder expresar « páginas sin mapear » |
| Drawable de la cola Metal 4 | una operación de semántica de presentación | a unificar con el camino drawable clásico, o hay dos temporizaciones |

## 六、Cómo verificarlo uno mismo

```sh
# ¿están realmente estas clases en el archivo
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# ¿rechazan estos puntos de entrada
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# qué clases de comandos hay en el cable
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# ray tracing: ¿existen la clase de objeto invitada y los puntos de entrada de creación (si existen, está implementado)
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# ray tracing: ¿el encoder de construcción es un objeto real (y no un rechazo)
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# ray tracing: dónde el rechazo sigue siendo real (esas son las grietas)
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

Si no se encuentra nada, la capacidad falta realmente en el cable; si hay coincidencia y el rechazo persiste, está « aún sin cablear », y la tabla del capítulo 5 dice qué capa falta.

## Estado de implementación de los stubs de ray tracing (estado 2026-12-12)

Todas las conclusiones siguientes vienen de ejecuciones reales en un invitado macOS de esta máquina, no de deducir a partir de que compile.

### Elementos implementados con prueba de ejecución

| Elemento | Estado | Evidencia |
|---|---|---|
| cuatro puntos de entrada de creación como `newAccelerationStructureWithSize:` | objetos reales | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | encoder real (antes nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | envía de verdad `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` (Completed) |
| origen de vértices en el host `build_triangles` | pasa a escritura directa de bytes de CPU, porque el buffer compartido invitado no tiene contrapartida Vulkan | `HIT_DISTANCE: 1.000` |
| consulta de rayo `acceleration_structure<>` en kernel compute | toque real | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | envía un mensaje COPY real (cable `0x221`) | pasa |
| `refit` / `copyAndCompact` | resueltos por reconstrucción completa / copia | semánticamente equivalente, no óptimo |

Prueba de toque: origen (0.2,0.2,1.0), dirección (0,0,-1), triángulo (0,0,0)-(1,0,0)-(0,1,0), así que la distancia geométrica es exactamente 1.0, medido `1.000`.

### Elementos no implementados y sus razones

| Elemento | Razón |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **añadido el 2026-12-12**: usa el vocabulario de las tablas visibles (`_pad` de `FUNCTION_TABLE_CREATE` vale 1 como tipo), las entradas de triángulo opaco usan una palabra reservada, la liaison reutiliza `FUNCTION_TABLE_SET`. El punto de entrada a nivel de dispositivo sigue nil (sin estado de pipeline no se pueden rellenar handles), los seis puntos de entrada de nivel de pipeline pasan todos |
| ~~blit en la misma command buffer y luego build~~ | **corregido el 2026-12-12**: el build se difiere hasta después del submit de la buffer, los vértices vienen de la copia del lado GPU, `mtas_stream` / `stream2` / `stream3` devuelven todos `1.000`. Ver la sección de abajo |

### Segunda medición del 2026-12-12: cuatro « grietas » están en realidad implementadas

La versión anterior listaba la creación en heap, la creación sobre buffer propio, la construcción de instancias y la reescritura de tamaño compacto como grietas — conclusión sacada solo de la instantánea de fuentes. Con el paquete del driver realmente instalado en el cable (2 477 744 B, `Contents/MacOS/reims-graphics`) reejecutado en el invitado, los cuatro pasan:

| Elemento | Salida medida | Conclusión |
|---|---|---|
| construcción de instancias (top-level) y recorrido | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | realmente implementado: la TLAS se crea, y un rayo toca con `intersector<triangle_data, instancing>` el triángulo dentro de la instancia, distancia exactamente 1.0 |
| creación sobre el buffer propio de la app (`newAccelerationStructureWithBuffer:offset:`) | selector presente; `NON_NIL` devuelto; build `OVER_BUFFER_BUILD_STATUS: 4`; `OVER_BUFFER_HIT: 1.000` | realmente implementado: la estructura se apoya de verdad en el buffer de la app, build y toque funcionan |
| reescritura del tamaño compacto (`writeCompactedAccelerationStructureSize:toBuffer:offset:`) | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | realmente implementado: tras crear, el tamaño se escribe en el buffer destino, el valor es el número de páginas que ocupa la estructura |
| creación en heap (`MTLHeap newAccelerationStructureWithDescriptor:`) | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | realmente implementado: el heap anuncia el tamaño, se obtiene la estructura del heap y el build pasa |

Comandos de reproducción (en el invitado, fuentes de prueba entre paréntesis):

```sh
# instancias: mtas_inst.m (BLAS triángulo + TLAS de una instancia + recorrido de instancia)
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# buffer propio / tamaño compacto: mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# buffer propio, build y toque: mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# heap: mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### La grieta inicial: blit y luego build en el mismo buffer (corregida el 2026-12-12)

El juicio inicial era que, al ser BUILD un mensaje inmediato por el anillo de control, el orden de un blit seguido de un build en la misma command buffer no era fiable. Las medidas confirmaron que el orden era la causa raíz, y **no** el origen de los bytes de vértices: el A/B del host (`REIMS_BUILD_NO_CPU_BYTES`, donde el build no toca en absoluto el mapeo CPU invitado) da la misma conclusión, y la regresión triángulo tampoco se rompe.

La cadena real tenía dos cosas mal a la vez:

- **El punto de ejecución es demasiado pronto**: BUILD es un mensaje del anillo de control, el host envía en el acto una command buffer desechable y espera la fence, mientras el blit que escribe los vértices está aún en la command buffer invitada y solo se envía en el `commit`. El build corre siempre antes del blit y la estructura no contiene nada.
- **Los vértices se leen en el sitio equivocado**: el mapeo CPU del buffer invitado **nunca lo reescribe la GPU**, así que por mucho que el build se retrase, el mapeo guarda los bytes nulos iniciales del buffer; solo la copia del lado GPU es correcta cuando es suficientemente tardía.

La corrección (`graphics.rs` más `decode/mod.rs` más `rt_platform/acceleration.rs`):

1. El punto de flush del build diferido pasa de « antes del inicio de la command buffer siguiente » a « después del `finish_command_buffer` de esa buffer » (es decir, tras enviar la buffer a la cola). Así la copia del build lee los bytes que el blit de la buffer anterior escribió.
2. La entrada del build usa preferentemente la copia del lado GPU y solo escribe bytes de CPU directos si el mapeo invitado contiene realmente datos (rellenados directamente por la CPU, no todos nulos). Así los dos caminos — « la CPU rellena los vértices » y « la GPU rellena por blit » — son correctos y el camino de instancias no regresa.
3. La `dst_access_mask` de la barrera tras la copia recibe `SHADER_READ` (la spec exige que el buffer de entrada del build esté sincronizado con `ACCELERATION_STRUCTURE_BUILD` más `SHADER_READ`), y el camino de escritura directa de CPU recibe una barrera `HOST → ACCELERATION_STRUCTURE_BUILD` con `HOST_WRITE`.

Medida en la máquina real tras la corrección (mismo exe, 2026-12-12):

| Sonda | antes de la corrección | después de la corrección |
| --- | --- | --- |
| `mtas_stream` (blit→build en el mismo buffer) | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` (blit enviado aparte, luego build) | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` (un buffer vacío extra) | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` (vértices de CPU más build diferido) | `1.000` | `1.000` |
| `mtas_stream5` (vértices de CPU más blit de un buffer ajeno) | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | sin regresión |

El log del host lo acompaña: antes de la corrección `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]` (todo nulo), después `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]` (exactamente ese triángulo).

La grieta pertinente que queda es únicamente la tabla de funciones de intersección. El build sigue implementado por flush diferido y no es una operación del flujo de comandos invitado; semánticamente es equivalente, pero cuesta un envío de más, y si algún día BUILD pasa al flujo de comandos, esa lógica de diferido podrá borrarse en dos sitios.

### Atención: la instantánea de fuentes va por detrás del paquete binario

Las fuentes invitadas bajo `overlay/guest` del repositorio son la instantánea 12-08; la rama de instancia, el heap, el buffer propio y el tamaño compacto faltan realmente ahí (es justamente por eso que la versión anterior las marcaba como grietas). Reconstruir el paquete del driver desde esa instantánea (`make -j6 bundle`) incluso hace regresar las medidas: `HIT_DISTANCE: -1.000`, los triángulos ya no se tocan tampoco; reinstalar el paquete original devuelve de inmediato `1.000`. De ahí:

- las capacidades se miden sobre el **paquete binario**, y el documento escribe las medidas tal como están;
- la rama de instancia añadida en la instantánea (`RgfxSerializer::buildAccelerationStructureInstances` más rama del encoder) es **código de prueba no verificado** que diverge de la implementación del paquete, no cuenta como capacidad verificada;
- para quitar esa incoherencia hay que recuperar las fuentes invitadas correspondientes del paquete e integrarlas al overlay, y no seguir parcheando sobre la instantánea vieja.

## 七、Auditoría de stubs (2026-12-12): confrontar cada stub con « ¿realmente pasa? »

Método: extraer todos los `RGFX_UNSUPPORTED` / `return nil;` de `overlay/guest/bundle/src/*.mm` (unos 270 sitios), agruparlos por mensaje de rechazo en 48 clases, y confrontar cada clase con los comandos de `wire.rs`, las ramas de `decode/`, la implementación backend de `reims-vgpu-vulkan` y las sondas reales. No hay dos desenlaces sino cuatro:

| Clase | Ejemplo | Veredicto |
| --- | --- | --- |
| ① realmente ausente | tensor, heap de contadores Metal 4, encoder ML, sparse/placement sparse, loop/conditional en GPU, pipeline tile, conjuntos de pipelines, cuatro variantes de biblioteca dinámica, depth bounds y color attachment mapping (ni una operación en el cable) | cero comandos en el cable, ningún backend en el host. El stub es correcto |
| ② ya funcional, solo algunos puntos de entrada invitados rechazan | tablas de funciones visibles: el host pone `RGFX_FEATURE_FUNCTION_POINTERS` (en la máquina real `SUPPORTS_FNPTR: 1`), existen los tres comandos `FUNCTION_HANDLE_CREATE` (0x236) / `FUNCTION_TABLE_CREATE` (0x237) / `FUNCTION_TABLE_SET` (0x238) más `decode::function_table` en el host y `RtFunctionTable` en Vulkan; el `+tableOfPipeline:` del pipeline compute invitado (`RgfxFunctionTable.mm`) también crea tablas | no es « falta en el host ». **Los setters de las etapas de render tampoco rechazan ya**: `RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` relayan todos los cinco a `newVisibleFunctionTableWithDescriptor:stage:` (línea 1559) y crean la tabla real para ese pipeline y esa etapa (fijado en 8.1). La línea « los setters de las etapas de render siguen rechazando » es un estado 12-08 |
| ③ instantánea detrás del paquete del cable | construcción de instancias, creación en heap, creación sobre buffer propio, reescritura de tamaño compacto, tabla de intersección aparte de los otros puntos de entrada AS | las medidas con el paquete del cable pasan todas (« Segunda medición »); la instantánea del repositorio aún tiene stubs |
| ④ stub condicional, no grieta | los 10 sitios residency bajo `#if RgfxMakesResidencySets`, los 27 sitios `kNoMeshes` como guarda « este encoder no tiene pipeline mesh », `function pointers, where the host makes none` decidido por `supportsFunctionPointers` | rama de plataforma o precontrol, no señalar como implementación faltante ni reconstruir |

Falsa grieta encontrada durante la auditoría y ya corregida: el `supportsRaytracing` invitado respondía siempre NO — el host `rt_platform/answers.rs` bloqueaba `Some(false)` aunque las estructuras de aceleración pasaban desde hace tiempo. Medida en la máquina real (antes de la corrección):

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- falsa grieta: las estructuras se construyen y tocan, pero el bit de capacidad dice no
DEVICE_INTERSECTION: NIL      <- punto de entrada de dispositivo aún nil (Metal crea las tablas en el estado de pipeline), el nivel de pipeline pasa
```

El punto de entrada de dispositivo `newIntersectionFunctionTableWithDescriptor:` sigue nil: sin estado de pipeline no se pueden rellenar los handles de esa etapa, por la misma razón que las tablas visibles a nivel de dispositivo. Los puntos de entrada reales de creación de tabla son los del estado de pipeline y pasaban todos el 2026-12-12, ver « 八 » al final del documento.

La corrección toca dos sitios, y uno solo no basta:

1. `rt_platform/answers.rs`: añadir `raytracing` a `Facts`, determinar el valor según que `VK_KHR_acceleration_structure` esté realmente activo tras crear el dispositivo RT (verdadero solo si figura en `device.extensions()`), y sustituir el `Some(false)` bloqueado de `supports_raytracing` en `identity` por ese valor, con un test unitario.
2. `lane()` de `graphics/device_info.rs`: ahí `supports_raytracing` (y `supportsRaytracingFromRender`, `primitiveMotionBlur`, etc.) estaba **otra vez forzado a `Some(false)`**, compromiso conservador de la fase de prueba inicial. Es justamente por eso que el primer sitio solo no produce nada — antes de la corrección, el log del host muestra dos líneas, verdadera y falsa:

```
REIMS_RT: acceleration_structure_enabled true        <- la plataforma calcula bien
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- el bit 13 (supportsRaytracing) lo vuelve a 0 lane()
```

Tras quitar `supports_raytracing` de la lista forzada:

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- bit 13 a 1, bit 14 (punteros de función) a 1
Sonda invitada: SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender` seguía entonces en false: no se había medido que un shader fragment lance rayos, y una sonda lo devolvería (**ya devuelto: tras la sonda fragment `fragrt.m` PASS el 2026-12-13, pasado a `true`, ver 8.12**). Regresión: `mtas_stream`, `mtas_query` y `mtas_inst` devuelven tras la corrección `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN`, sin regresión. Este punto importa más que rellenar un stub: las apps preguntan primero `supportsRaytracing` y, con NO, van directamente al camino raster, así que la implementación de ray tracing detrás ni siquiera llega a ejecutarse.

Conviene ser claro también con los punteros de función: que `newVisibleFunctionTableWithDescriptor:` devuelva nil en el **dispositivo** sigue a Metal mismo (ese punto de entrada está ahí desfasado, las tablas se crean por pipeline) y no es una grieta del host; lo que crea tablas de verdad son los puntos de entrada de `MTLComputePipelineState`, y están implementados.

En la máquina real también se añadió la tabla de funciones de intersección (2026-12-12, ver « 八 » al final): existen puntos de entrada de creación a nivel de estado de pipeline, vocabulario, entradas de triángulo opaco y liaison en las cinco etapas de render más el encoder compute, y la sonda en la máquina real anuncia `RESULT: PASS`. Lo que aún no pasa son los intersectors personalizados box y curve (`setFunction` solo puede rellenar el vocabulario aceptado por los triángulos, la capa de traducción sigue tratando la intersección box/curve como `not_implemented`) y la **lectura** de un slot de tabla de funciones visibles dentro de un shader de render (la capa de traducción ve `DrawInput { cause: Slot }`). Ambas limitaciones están documentadas con evidencia en « 八 ».

## 八、Tabla de intersección y tabla visible en render: medidas tras el complemento (2026-12-12)

Los capítulos anteriores describían la « tabla de intersección » como la última grieta real. Esta sección es el estado tras el complemento. El resultado primero: **el objeto, el vocabulario, las entradas de triángulo opaco y la liaison en las cinco etapas de render más el encoder compute pasan todos, y la sonda en la máquina real anuncia PASS.** La tabla de funciones visibles del lado render también se puede crear, rellenar de handles, ligar y enviar. Lo que sigue sin pasar se reduce a dos cosas, ambas en la capa de traducción vendored y no en un stub invitado: los intersectors personalizados (box/curve) y la lectura por un shader de render de un slot de tabla visible.

### 8.1 Qué se cambió

Lado invitado (fuentes del paquete realmente instalado en la máquina real, `~/r/guest/bundle/src`):

| Archivo | Cambio |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | nueva clase `RgfxIntersectionFunctionTable` (`MTLIntersectionFunctionTable`): `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` y su forma de rango; `gpuResourceID` / `allocatedSize` / `resourceOptions` rellenados desde la respuesta de creación. `setBuffer:offset:atIndex:` y `setBuffers:` solo escriben una línea de log y no envían nada (el host no tiene camino para argumentos de intersección) |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable` (mismo `FUNCTION_TABLE_CREATE`, `_pad` vale 1 como tipo), `setFunctionTableEntriesOpaque` (palabra de entrada `0xFFFF…FFFF`, es decir « ID sin handle ») |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:` pasa de `RGFX_UNSUPPORTED("ray tracing")` a creación real de tabla (etapa 0) |
| `RgfxRenderPipelineState.mm` | los cinco `newXxxIntersectionFunctionTableWithDescriptor:` y `newIntersectionFunctionTableWithDescriptor:stage:` pasan del relay al dispositivo o de nil a la creación para ese pipeline y esa etapa; los cinco `xxxFunctionHandleWithFunction:` pasan de vacío a relay hacia `functionHandleWithFunction:stage:`; los cinco `newVisibleFunctionTableFromXxxStageWithDescriptor:` pasan del relay al dispositivo (que devuelve siempre nil) al relay hacia la variante de etapa de ese pipeline |
| `RgfxCommandObjects.mm` | 2 sitios del encoder compute y 2 por etapa de render (unitario y en rango) para `setIntersectionFunctionTable(s)` pasan de vacío a envío real de `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)`: el vocabulario y la semántica de liaison de la tabla de intersección y la tabla visible son totalmente idénticos |

Lado host:

| Archivo | Cambio |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | nuevo `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX`, con el comentario de que una entrada de triángulo opaco no es un handle |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set` pasa de « un mensaje, un `set_functions` » a una división en tramos del mismo tipo: los tramos de handles van a `set_functions`, los opacos a `set_opaque_triangles`, los rangos continúan tramo a tramo |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | `set_opaque_triangles(range)` añadido al trait, con la nota « palabra reservada, los candidatos triángulo se toman tal cual » |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | implementación: si `range.location` pasa de 32 bits se reporta como `u32::MAX`, y lo que cae fuera del rango lo cuenta el rechazo de rt (`RtRefusal`) |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | implementación falsa: las entradas pasan de `set` al conjunto `opaque`, nada se pone fuera de rango |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `set_opaque_triangle(index)` y `set_opaque_triangles(first, count)` añadidos a `VisibleFunctionTable`, con `FunctionHandle::RESERVED_WORD` (conforme a la disposición del vocabulario en `bind/table.rs`) |

### 8.2 Sonda en la máquina real (paquete, exe 256 009 216 B)

Tabla de intersección (`mtas_itable`, un pipeline compute más una etapa fragment de render, 4 entradas cada uno, opacas y nil mezcladas, ligadas al buffer 0, dibujo de un triángulo):

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_RAYTRACING: 1
COMPUTE_PIPELINE: OK
COMPUTE_INTERSECTION_TABLE: OK
COMPUTE_TABLE_RID: 170983424
COMPUTE_TABLE_SIZE: 4096
COMPUTE_TABLE_OPTIONS: 512
COMPUTE_TABLE_ENTRIES: OK
COMPUTE_TABLE_BUFFERS: OK
RENDER_PIPELINE: OK
RENDER_INTERSECTION_TABLE: OK
RENDER_TABLE_RID: 171048960
RENDER_COMMIT: COMPLETED
PIXEL: ff407fbf
RESULT: PASS (0 failures)
```

Tabla visible en render (`mtas_vftbind`: handle por `functionHandleWithFunction:stage:` → crear la tabla visible del fragment → `setFunction:atIndex:` → ligar al buffer 0 → dibujar un triángulo):

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 Los dos puntos bloqueados de entonces y su evidencia (el segundo se corrigió en 8.15)

1. **intersectors personalizados (box/curve).** El vocabulario de la tabla es usable y la liaison pasa, pero la capa de traducción sigue tratando la intersección box/curve como `Unsupported::not_implemented(Feature::IntersectionFunctionTable)` (`intersection_candidates` y `select_table` de `vendor/metal2vulkan/.../lower/raytracing/mod.rs`): solo acepta la forma « cada lectura, en una sola llamada intersect, no lee más que esa tabla ». Así que la mitad Metal « los candidatos triángulo se toman tal cual » es expresable; los intersectors box/curve personalizados esperan el backend.
2. **Un shader de render lee un slot de tabla visible.** Creación, handles, liaison y envío pasan todas (PASS en la sección anterior), pero un shader fragment que realmente lee la tabla como entrada lo rechaza la capa de traducción:

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

En el mismo lanzamiento llega `RENDER_PIPELINE: OK`, `COMMIT: COMPLETED` si el shader omite el argumento de tabla y deja solo la liaison. La limitación es clara: **objeto tabla y liaison en render están implementados, la lectura de la tabla falla en el slot de entrada de render de la capa de traducción.**

*（Añadido del 2026-12-14: este punto está **ya corregido**, ver 8.15 — la runtime ya no limita las entradas de render a buffers normales con `kind == BufferKind::Buffer`. El párrafo de arriba y el texto de error quedan como historia; no hay que concluir de ahí que « el render no puede leer la tabla ».)*

Los argumentos de intersección (`setBuffer:offset:atIndex:`) solo producen lado invitado una línea de log y no envían nada: el host no tiene camino para argumentos de intersección y enviar sería rechazado. Mejor escribirlo que disimularlo.

### 8.4 Front-end AIR para intersectors personalizados (noche del 2026-12-12, commit `71a19d3`)

Antes, un MSL con función de intersección ni siquiera pasaba el AIR: el decodificador de `metal2vulkan-air` fallaba en la primera etapa de metadatos, porque `air.intersection` no figuraba en la lista de claves conocidas de `abi/module.rs`.

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

Ahora pasa: `air.intersection` se reconoce como `Named::Intersection`, se leen por entrada la función, el tipo de candidato (determinado por los tags `air.bounding_box` / `air.triangle` / `air.curve`) y el número de argumentos, guardados en `AirAbi::intersection_functions` y registrados por nombre de símbolo en la entrada de función de biblioteca (`EntrySource::Intersection` pasa por `FunctionSource::Visible`). Verificado con AIR real:

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5` corresponde exactamente a `origin / direction / min_distance / max_distance / primitive_id`, el desplegado de WWDC20, sin buffer de liaison extra. Las funciones de intersección llevan además un nombre (obtenido del símbolo al decodificar). En `Entry` aparece `intersector: vocabulario de entrada de tabla → función`, y la implementación de dispatch lo usa directamente. En el lowering no hace falta tabla propia.

**Este es el estado « decodificado y registrado », no « toca ».** El dispatch de ejecución aún no tiene una línea escrita, el comportamiento es exactamente el de 8.3. La posición del documento no cambia. Para hacerlo funcionar de verdad hacen falta tres cosas:

1. En `lower/raytracing/emit.rs`, `traverse()` aún se salta los candidatos AABB (tipo 1). En su lugar hay que tomar la caja del candidato, llamar al intersector y, si acepta, emitir `OpRayQueryGenerateIntersectionKHR(t)`.
2. La llamada al intersector debe sintetizarse en la capa canon — `intersect()` es intrínseca, el AIR no tiene llamada indirecta de entrada de tabla, y el camino « reescribir la llamada indirecta » de `devirt` está vacío. `link.rs` ha preparado la correspondencia « vocabulario de entrada de tabla → función importada » con `Candidate { word, def }` y `LinkedName.handle`; lo que falta es generar el bloque, la llamada y la selección del retorno.
3. Las funciones de intersección que leen buffers extra (`setBuffer:offset:atIndex:`) no las envía el invitado, y el host no tiene camino.

Es la forma exacta de la grieta hoy: **no « el front-end AIR no toma en absoluto las funciones de intersección », sino « el front-end está, falta el dispatch »**. El origen del AIR merece también constar: el invitado no tiene compilador `metal` de línea de comandos, y la serialización por `MTLBinaryArchive` solo da un archivo vacío de 102 B. Utilizable: el SPI privado de la misma etapa, `-bitcodeData` (sonda de dos líneas: declaración del protocolo, luego `[(id<SPIProbe>)fn bitcodeData]`).

### 8.5 Firma del intersector decodificada, perímetro restante del dispatch reducido (final del 2026-12-12, commit `6ebc59b`)

Para que el dispatch pueda llamar a un intersector, primero debe conocer su firma. La firma bounding box de Apple tiene cinco argumentos fijos en orden fijo, el resultado es una estructura con `accept_intersection` y `distance`. Estos datos ya no son una nota « así lo dice la doc » sino datos del código: `abi::IntersectionFunction::layout()` devuelve desde el tipo y el número de argumentos un `Vec<IntersectionParam>` (`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`) y un `IntersectionResult { accept, distance }`; para triangle, curve y todo lo que baja de cinco argumentos devuelve `None` por unanimidad (se siguen rechazando, no se llama con argumentos falsos). Verificado en la máquina real: `box_isect.air` da `params=5`, `layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`, tres tests unitarios verdes.

De paso, una frase de la versión anterior se endereza: **el camino « compilar una segunda función » existe de verdad en el lado SPIR-V**, no falta. `kept_routine(ret)` en `spirv/builder/module.rs:984` está pensado para funciones que el lowering define una vez y llama en varios sitios (hoy lo usan las emulaciones texel/sampling), `param(ty)` en `function.rs:339` añade argumentos, `call(func, args)` en `ops/memory.rs:191` sabe emitir `OpFunctionCall`. « Crear en el mismo módulo una función de cinco argumentos que devuelva `{accept, distance}` y llamarla en `traverse` » pasa, pues, a nivel del builder.

Lo que queda de verdad es un solo punto, y su perímetro es menor que antes: **compilar el cuerpo AIR del intersector mismo en esa rutina**. Hoy `emit_module` en `lower/emit.rs:1645` solo toma `e.module.func(e.func)` (el cuerpo del punto de entrada), `EmitCx::for_new_function` (`emit.rs:288`) es « función envolvente del mismo cuerpo, misma entrada, mismo plan » y no sabe cambiar a otro cuerpo de función AIR. `Entry` (`canon/mod.rs:234`) construye todo el aparato de canonización (`ep`, `cfg`, `dom`, `structs`…) para una sola función de entrada, para una segunda no existe. El corte mínimo para el dispatch es por tanto: **canon debe poder entregar una unidad lowerable también para funciones que no son de entrada**, el lowering las compila vía `kept_routine`, y al final se conectan la rama AABB de `traverse` y `GenerateIntersection`. Sigue siendo un cambio de la capa núcleo, no son unas líneas, pero la limitación es clara y ya no es « no se sabe si se puede ».

### 8.6 Leer de verdad la firma desde el AIR y dejar pasar `Stage::Intersection` (2026-12-12)

8.5 decía « `layout()` devuelve desde el tipo y el número de argumentos los cinco argumentos », y eso era una **suposición**: el número es correcto, el tipo es correcto, el orden venía de la doc de Apple. Ahora se lee de verdad: los cinco identificadores de argumento y los campos de resultado están en la lista de hijos del nodo `!air.intersection` (primero la lista de resultado: `air.accept_intersection`, `air.distance`; luego la de argumentos: `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id`, cada uno con `air.arg_type_name`, `air.arg_name`, `air.arg_unused`). Estos datos **no** están en los atributos de argumento de función — leerlos primero da `attrs=[]` en la medida, y la suposición de la versión anterior no tenía base.

La corrección: `intersection_signature()` en `abi/module.rs` sigue ese nodo y escribe `params_roles` y `result` en `IntersectionFunction`; `layout()` solo devuelve `Some` si los cinco primeros identificadores son exactamente los cinco de Apple y en orden; reordenar, faltar un identificador o faltar un tag dan `None` (se sigue rechazando, para no llamar con argumentos falsos). Medido: `box_isect.air` da `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, tres tests unitarios nuevos (orden invertido rechazado, tag ausente rechazado, cuatro argumentos rechazados) cubren cada punto.

A la vez `Stage::Intersection` entra de verdad en la ABI: lado `metal2vulkan-air` dos sitios `stage_bit` (no corresponde a ningún bit de etapa, devuelve 0) y `max_total_threads` (`None`); lado `metal2vulkan` cinco sitios (reflexión rechazada, slot `Payload` rechazado, `library::FunctionStage::Intersection`, la variante ya existía con TYPE 6, `memory::static_root::stage_of` devuelve `Result` y los llamantes rechazan, `stage_io::plan` con bloque base de etapa vacío). Compilación `EXIT=0`, 617 passed / 1 failed en total (el único fallo es el viejo caso del directorio de fixtures `metal2vulkan-validation/.../engine` ausente, independiente de este cambio).

**Este paso no cambia el comportamiento en ejecución**: las funciones de intersección siguen rechazando por unanimidad en `lower/raytracing/mod.rs:1265` (`Feature::IntersectionFunctionTable`), ninguna línea está disimulada. Solo la pregunta « de dónde vienen los argumentos, cuál es el resultado, es una unidad compilable » pasó de suposición a medida.

### 8.7 Base del dispatch: el intersector se convierte en « segunda función compilable del mismo módulo » (2026-12-12)

La frase que 8.5/8.6 dejaban era « `emit_module` compila solo un cuerpo de punto de entrada ». Resuelto en tres gestos:

1. **lado canon**: `Entry::function_entry(func, ep)` (cerca de `canon/mod.rs:337`) devuelve una vista sobre el mismo conjunto de módulos, con los mismos structs/samplers/facts, pero `func`/`dom` recalculados para el cuerpo `func`, como unidad lowerable autónoma. El viejo invariante « un módulo tiene exactamente una función de definición » **no** se toca — vale para la construcción de `Entry`, no para las vistas.
2. **lado select**: `Plan` recibe `intersector: Option<Intersector>` (`intersector = def` más `EntryPoint` de intersección más `Plan` propio). `select()` hace correr recursivamente `select` sobre la función que `e.intersector` señala, y guarda el segundo `Plan` en una `Box`. La recursión no da vueltas: `function_entry` pone `intersector` de la vista a `None`.
3. **lado emit**: `emit_module` estructura tras `declare()` y antes de la función de entrada, vía `emit_intersection_function()`, el segundo cuerpo como función SPIR-V, llama a `finish()` y guarda la `FuncId` en `EmitCx::intersector`. El `traverse` de la función de entrada recoge ahí la función a llamar. La callee se compila antes de la llamante, para no chocar con la restricción `UnfinishedFunction` del builder; `declare()` son declaraciones de módulo (tipos, globals, rutinas compartidas), las dos funciones las comparten y no redeclaran nada.

Estado: `mtv-check.sh` EXIT=0, todos los tests air 617 passed / 1 failed (el único fallo es el viejo caso de fixtures validation ausentes). **El comportamiento en ejecución sigue sin cambiar ni una línea**: `lower/raytracing/mod.rs:1265` rechaza aún por unanimidad, y la rama AABB de `traverse` aún no confirma, de modo que tras el ensamblado no aparece un falso « parece que está soportado ».

Quedan tres cosas, y las limitaciones son concretas:

1. **Emitir la firma del intersector.** Los `OpFunctionParameter` del punto de entrada hoy son solo liaisons (buffer/texture/AS). Los cinco argumentos del intersector son **argumentos por valor** (`vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`) y el retorno es `{ bool accept, float distance }`. `ParamRole::IntersectionArgument(_)` en el lowering solo está unido a `LowerFamily::RayTracing`, « emitir como argumento de función » no está implementado y hay que añadirlo.
2. **La llamada desde el candidato.** La rama AABB de `traverse()` toma `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)` como `primitive_id`, llama a `EmitCx::intersector` con `origin/direction/tmin/tmax` de la query y, si `accept` es cierto, emite `OpRayQueryGenerateIntersectionKHR(distance)` y pasa a `Proceed`.
3. **Abrir el rechazo.** En `lower/raytracing/mod.rs:1265`, pasar `refuse(Feature::IntersectionFunctionTable)` a « dejar pasar si existe `plan.intersector` ».

Una verificación conviene dejarla planteada para evitar un rodeo: **el identificador de primitiva de un candidato AABB está disponible.** La regla de `OpRayQueryGetIntersectionPrimitiveIndexKHR` en `SPV_KHR_ray_query` es explícita — indefinido solo si `ProceedKHR` no devolvió true —, y como `GetIntersectionBarycentricsKHR` / `FrontFaceKHR` no exige además que el tipo de candidato sea triangle. « Sacar `primitive_id` de un intersector bounding box desde `Candidate` » es, pues, lícito en Vulkan, ese camino es posible. No hace falta cambiar a « meter la traversía a mano ».

### 8.8 Los tres puntos restantes, todos resueltos: firma, llamada desde el candidato, rechazo retirado (2026-12-12)

Los tres puntos de 8.7 se consignaron todos el mismo día. Uno a uno:

1. **Emisión de la firma** (`emit_intersection_function` en `lower/emit.rs`). El intersector no se emite por `mb.function(void)` sino con firma real: cinco `OpFunctionParameter` para `vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`, retorno `OpTypeStruct` para `{ bool accept, float distance }`. Los argumentos se guardan en `EmitCx` en el orden AIR `Value::Arg(0..4)`, y el cuerpo de la función lee esos cinco valores. Uno a uno con los cinco operandos del sitio de llamada.
2. **Llamada desde el candidato** (`traverse` en `lower/raytracing/emit.rs`). En el bucle, un paso se añade tras la confirmación del triángulo: si el tipo de candidato es bounding box (`OpRayQueryGetIntersectionTypeKHR` == 1), se toma `OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)` como `primitive_id`, se llama al intersector con `origin/direction/tmin/tmax` de la query, se extraen `accept` y `distance` por `composite_extract`, y si `accept` es cierto se emite `OpRayQueryGenerateIntersectionKHR(distance)`, luego como antes `Proceed` para el siguiente turno.
3. **Rechazo retirado** (`lower/raytracing/mod.rs`). El guarda de argumentos de tabla pasa de « si hay candidatos de intersección, rechazar por unanimidad » a « dejar pasar si el plan tiene función de intersección que llamar (`cx.entry.intersector.is_some()`), o si no hay tabla de candidatos », y solo rechaza si la tabla queda sin función llamable.

Se suma una **puerta de llamada**, para evitar « la tabla ligó otra función, pero llamamos a nuestro propio intersector »: `Intersector` recibe `word` (el vocabulario `FunctionHandle` con que la entrada de tabla lo selecciona), `EmitCx::intersector_word` lo lleva a la emisión. La rama bounding box lee primero, vía el `InstanceShaderBindingTableRecordOffset` del candidato, el vocabulario de entrada de tabla y llama **solo si coincide con ese `word`**. Tabla vacía, tabla sin ligar, entrada vacía, palabra reservada de triángulo opaco (1) y vocabulario de otra función no llaman, y el candidato sigue las reglas de triángulo. Así el contenido de la tabla decide en ejecución « si se llama o no », nada se disimula en compilación.

Nueva superficie SPIR-V: `RayQueryInst::Generate { query, t }` (`OpRayQueryGenerateIntersectionKHR` = 4475), `builder::ops::ray::ray_query_generate`, lista de valores de serialización y rama `Write::Pointer`; en `spv.rs` desaparece el `#[cfg(test)]` de 4475 (y el arm `Debug for Op` asociado debe irse también, o el match no es exhaustivo fuera de test).

**Verificación en esta máquina** (aquí faltan validation profiles, así que la etapa « compila realmente un punto de entrada » no se alcanza, se queda en el nivel estructurado):

- `mtv-check.sh` EXIT=0 (`cargo check -p metal2vulkan -p metal2vulkan-air` limpio).
- todos los tests air, 619 en total: 617 passed / 1 failed / 1 ignored. El único fallo es el viejo caso `container::tests::committed_air_fixtures_parse_and_link` por las `metal2vulkan-validation/fixtures` ausentes, independiente de este cambio.
- los tres `engine_intersector` de `metal2vulkan` pasan todos, pero sin profiles se **saltan explícitamente** y no sirven de prueba.

**Lo que falta aún para « realmente se va a llamar »**: emisión y puerta de entrada de tabla están. Para que en ejecución haya un vocabulario que leer, tiene que « estar realmente en la tabla ese `word` » — el `MTLIntersectionFunctionTable setFunction:atIndex:` invitado pasa por `FUNCTION_TABLE_CREATE` de la tabla visible más `function_table_set`, y lo que se escribe es el vocabulario del `FunctionHandle`. El `RtFunctionTable` host envuelve `rt::VisibleFunctionTable`, y las dos cadenas se entienden en la disposición del vocabulario (`pipeline::table::FunctionHandle`). El siguiente paso es, pues, una sonda en la máquina real: compilar en el invitado un kernel con `[[intersection(bounding_box)]]`, tomar el handle de esa función de intersección por `functionHandleWithFunction:`, ligarlo al índice 0 de la tabla de intersección con `setFunction:atIndex:0` y enviar un rayo contra una estructura de bounding box pura con `intersect()`, y luego comprobar si el log del host y el valor releído alcanzan realmente `OpRayQueryGenerateIntersectionKHR`. Mientras esa sonda no pase, este punto no se escribirá como « validado ».

### 8.9 Primer punto cerrado: el intersector box toca una primitiva AABB real (2026-12-13)

Esta sección trata una cosa: **un intersector personalizado (bounding box) toca la primitiva AABB misma, y la sonda bidireccional es la prueba. No es un reemplazo por casco de triángulos.**

**1) La vieja afirmación « los AABB no pueden entrar en la BVH » se retira.** Con la capa de validación activa (`VK_LAYER_KHRONOS_validation`) salió el problema real: `VK_KHR_acceleration_structure` estaba activo pero faltaba la extensión requerida `VK_KHR_deferred_host_operations` (VUID `01387`). Tras añadirla, las estructuras AABB se crean y se recorren. La sonda `OUT_CANDIDATE_TYPE=1.0` (enumeración de candidato SPIR-V AABB=1) quiere decir: **el candidato box está realmente en la BVH y visible desde el shader.** El punto bloqueante no era la construcción, sino el tratamiento de los candidatos en el shader.

**2) La causa raíz: dos sitios, ambos en el camino del candidato.** Para los candidatos AABB se llamaba `OpRayQueryConfirmIntersectionKHR` (lícito solo para candidato triángulo; un candidato AABB exige `OpRayQueryGenerateIntersectionKHR(distance)`). `traverse()` ahora se ramifica por tipo de candidato: box → la `distance` del intersector crea el toque, triángulo (el casco de `REIMS_BOX_AS_HULLS`) → confirm como antes. Además el slot de geometría era `OPAQUE`, así que un toque de box opaco terminaba la traversía él mismo y el shader nunca veía el candidato. Ahora el valor por defecto es no opaco y los toques de box van al intersector; `SkipAABBs` tampoco sigue « fijo a 0 » sino `geometry_cull` y emite de verdad.

**3) Un box y un triángulo no pueden ir en la misma BLAS.** `VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` exige que los `geometryType` de todas las subgeometrías coincidan, mezclar está prohibido (la consulta de tamaño de aquel lanzamiento era un valor ilícito y no sirve de prueba). En la ruta AABB los box son la única geometría.

**4) La ruta estándar, sonda bidireccional (exe 256 324 608 B, bundle invitado 2 491 488 B, sin interruptor `REIMS_AABB_*`).** En el mismo MSL solo se cambió la constante `accept` del intersector entre `true`/`false`:

- `-DSIDED=1`: `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`.
- `-DSIDED=0`: `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`, `RESULT: PASS`.
- Regresión triángulo (`tri.m`): `D=2.0000 prim=0.0 kind=1.0 geom=0.0`, `TRIANGLE_HIT: OK`.

**5) Por qué estos dos lanzamientos son autoprueba y no indicio.** La distancia del toque `1.000000` es la constante `distance = 1.0` escrita en el intersector y no la distancia geométrica de la superficie de la caja (la caja tiene z∈[0,1], el rayo parte de z=-2, la superficie debería anunciar 2.0 o 3.0). La distancia solo puede venir del retorno del intersector, lo que significa: se le llamó realmente desde el candidato y su respuesta se registró como toque. `OUT_CANDIDATE_TYPE=2.0` es `intersection_type::bounding_box` de Metal, luego el toque registrado es una box y no un triángulo. Del lado del rechazo, mismo árbol, mismo rayo, misma tabla con la constante cambiada, y el toque es 0 — el resultado lo decide el `accept` del intersector.

**6) Lo que falta aún (sin disimulo).** Modelado de la firma para intersectors triángulo/curve (`abi::IntersectionFunction::layout()` sigue devolviendo `None` para triangle/curve), camino de buffer de la función de intersección misma (el `setBuffer:offset:atIndex:` invitado solo registra log), `supportsRaytracingFromRender` aún `false`, semántica de objeto de la tabla — cuatro puntos abiertos. La ruta por cascos queda como repli explícito (`REIMS_BOX_AS_HULLS`); en esa ruta la `primitive_id` es el plegado « número de triángulo de casco → número de box » por `/12`.

### 8.10 Segundo punto cerrado: camino de buffer propio de la función de intersección (2026-12-13)

Una cosa: **un buffer que `MTLIntersectionFunctionTable setBuffer:offset:atIndex:` liga a la tabla en el invitado se lee realmente en `[[buffer(0)]]` del intersector, no solo se registra.**

**1) La cadena.** `RgfxFunctionTable.mm::setBuffer:offset:atIndex:` invitado → comando `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (n.º 578; el original 772 lo rechaza la puerta de entrada del kext, debe caer en 513..751) → kext `rgfxSubmitAdmitted` → host `decode/function_table.rs::function_table_set_buffer` → el objeto tabla guarda buffer/offset bajo el índice → el traductor asigna al propio argumento buffer del intersector el slot sintético 30 (`INTERSECTOR_ARGUMENT_SLOT_BASE`, de 30 hacia abajo, debe ser `< BUFFER_SLOTS=31`) → en el dispatch el buffer de argumentos de la tabla se liga al slot 30 → el shader lee `scale[0]`.

**2) Los tres sitios que bloqueaban de verdad.** La colocación en el merge de push (el plan de memoria del intersector pasa por `Stage::Intersection`, y `push::window` devuelve `(0,0)` para esa etapa, así que todos los campos desbordan al bloque de argumentos: « leer la dirección del bloque de argumentos » lee entonces primero la dirección del bloque de argumentos, o sea recursivamente a sí mismo. Corregido fusionando los campos intersector y kernel en una sola colocación y filtrando `ArgumentTableAddress`). La runtime rechaza la colocación de `Stage::Intersection` (`metal2vulkan-runtime/src/pipeline.rs`, la resolución de KernelInput solo conoce el kernel; ahora la colocación `Stage::Intersection` y `SlotRef{stage:Intersection}` se aceptan, `push_len`/`block_len` vienen siempre del kernel). El objeto tabla no guarda el buffer de argumentos (`argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>` más función de acceso añadida en `rt_platform/function_table.rs`, liaison en los dos arms `SetVisibleFunctionTable` / `SetVisibleFunctionTables` de `rt_platform/compute.rs` en el slot sintético 30).

**3) Prueba en la máquina real (`boxbuf.m`, exe 257 727 488 B).**

```
OUT_DISTANCE: 3.000000      <- distancia leída por el intersector en el buffer de tabla, 3.0
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               <- bounding_box de Metal
OUT_ENCODER_SCALE: 7.0      <- buffer propio del encoder, sin colisión de slot
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE` es la constante 3.0 que el intersector lee del buffer ligado a la tabla (la distancia geométrica de la superficie de la caja sería 1.0/2.0), y `OUT_ENCODER_SCALE` vale a la vez 7.0, lo que muestra: « slot de liaison de tabla » y « slot de liaison directa del encoder » son dos caminos independientes.

**4) Límites conocidos.** El slot sintético hoy es solo el índice 0 (el bucle `checked_sub` salta todo >0), y si el usuario escribe `[[buffer(30)]]` hay colisión sin detección. Ambos se anotan aquí y no se ocultan.

### 8.11 Tercer punto cerrado: modelado de la firma y llamada real del intersector triángulo (2026-12-13)

Una cosa: **una función de intersección `[[intersection(triangle, triangle_data)]]` pasa en la máquina real por toda la cadena: modelado de la firma, selección de pipeline, emisión y llamada real desde cada candidato triángulo.**

**1) Primero sentar la posición oficial (la petición del usuario era « buscar primero, escribir después »).** La firma del intersector triángulo es `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])`, retorno `bool` (aceptar/rechazar), **sin salida de distancia** — la distancia la lleva la query misma. Solo la box tiene `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`. `[[geometry_id]]` puede omitirse (metadatos AIR medidos `params=3, roles=[PrimitiveId, Barycentric]`). Para recordar: con `opaque=YES`, **Metal se salta el intersector** y trata el toque directamente (texto oficial de la doc de `MTLAccelerationStructureGeometryDescriptor.opaque`). Fuentes: WWDC20 10012, WWDC21 10149, doc de Apple sobre `opaque` y `MTLAccelerationStructureGeometryDescriptor`.

**2) Modelado ABI (`metal2vulkan-air/src/abi`).** `IntersectionParam` recibe `GeometryId` y `Barycentric`; `layout()` de `IntersectionFunction` se ramifica por tipo: bounding box conserva la lógica anterior; triangle exige que los roles declarados sean una **subsecuencia estrictamente creciente** de `[PrimitiveId, GeometryId, Barycentric]` (saltar `geometry_id` está permitido), `params >= stated.len()`, y el resultado `accept=true` con `distance=false`, si no `None`. `abi/module.rs::intersection_signature` lee además `air.geometry_id` y `air.barycentric_coord`. De paso se cometió un error real: la primera versión exigía « prefijo estricto » y fallaba en la máquina real con `layout=false`; el plan no elegía el intersector, los candidatos triángulo se confirmaban directamente por `table_accepts` — la forma de repli (`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`, pero `TRIANGLE_HIT: OK`). El diagnóstico `RT isect plan:` mostraba los roles reales `[PrimitiveId, Barycentric]`, y con el modelo de subsecuencia llegó `layout=true`, `chosen=true`.

**3) Emisión y llamada.** `lower/emit.rs::emit_intersection_function` abandona la forma fija « 5 argumentos más un fat-pointer » y pasa por `i.ep.params`: `IntersectionArgument` determina el tipo desde el rol (Origin/Direction → `vec3<f32>`, Min/MaxDistance → `f32`, PrimitiveId/GeometryId → `u32`, Barycentric → `vec2<f32>`), `IntersectorArgument` cuenta los argumentos propios (cada uno un fat-pointer `vec2<u32>`), el tipo de retorno es `{bool,f32}` o `bool` según `i.result.distance`. `lower/raytracing/emit.rs::traverse` se ramifica por tipo: un intersector triángulo solo viene de un candidato triángulo, recoge sucesivamente `RayQueryGetIntersectionPrimitiveIndexKHR`, `GeometryIndex` y `Barycentrics` (`vec2<f32>`), construye los argumentos en el orden `ids`, añade el fat-pointer y llama; el `bool` devuelto decide la `confirm`. `Intersector` en `lower/select.rs` lleva `kind` / `result`, `EmitCx` los transmite a la emisión y a la llamada.

**4) Dos últimas murallas en la máquina real.** `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })`: `select_param` en `lower/raytracing/mod.rs` no trataba `ParamRole::IntersectionArgument` (en la sonda box esos argumentos nunca se leían, así que no se notaba). Con « los valores de query vienen del sitio de llamada, el plan no necesita liaison » la compilación pasó. Tras compilar, `OUT_ISECT_COUNT: 0.0`: la geometría triángulo Vulkan tenía `OPAQUE` fijo, y los candidatos opacos terminaban la traversía ellos mismos en lugar de ir al shader. `rt_platform/acceleration.rs::triangles()` pasado a no opaco (como AABB), y la sonda también con `opaque = NO`.

**5) Pruebas en la máquina real (`triisect.m`, exe 257 674 240 B, bundle invitado 2 491 536 B).** Una BLAS triángulo de una primitiva, `opaque=NO`; el intersector tiene dos argumentos `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`, incrementa `ctl[2]++` en el cuerpo, pone `ctl[1]=prim` y devuelve `bary.x >= ctl[0]`; el kernel pone `ctl[0]=2.0` y lanza una vez, luego otra.

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               <- triangle de Metal
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        <- el intersector se llamó realmente dos veces (dos lanzamientos)
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   <- bary.x >= 2.0 es falso, el rechazo actúa
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED todos OK
RESULT: PASS (0 failures)
```

El log del host corresponde a toda la cadena: `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`. El 2 y el rechazo 0 solo pueden venir de la ejecución del intersector mismo.

**6) Lo que falta aún.** `IntersectionKind::Curve` no está modelado (`layout()` devuelve `None`, hace falta geometría curve y `geometry_type`, y el invitado ni tiene descriptor de geometría curve) ; `supportsRaytracingFromRender` aún `false` ; la semántica de objeto de la tabla abierta. Los tres figuran en la lista de abajo.

### 8.12 Cuarto punto cerrado: rayos dentro de un pipeline de render (`supportsRaytracingFromRender` pasa a true de verdad) (2026-12-13)

Este punto significa: **un shader fragment lanza rayos dentro del render pass mismo y lee el toque**, y `supportsRaytracingFromRender` pasa de 0 a 1 — no abriendo el flag y disimulando, sino cambiando la respuesta solo tras prueba por sonda.

**1) Probar la capacidad primero, cambiar el flag después.** La sonda fragment `fragrt.m`: un triángulo a pantalla completa dibuja un píxel 1×1, la función fragment `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` lanza con `intersector<triangle_data>` un rayo de `(0.25,0.25,-2)` en `+z` contra una BLAS triángulo, escribe la distancia del toque en el color attachment y la relee por blit. **Incluso con el exe viejo, cuando el flag valía aún 0**, ya pasaba:

```
PIXEL: R=1 G=255 B=0 A=255      <- G=255 es el toque triángulo, R=1 es el redondeo de 8 bits de la distancia 2/400
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED todos OK
RESULT: PASS (0 failures)
```

La cadena — `setFragmentAccelerationStructure:atBufferIndex:` invitado (`RgfxCommandObjects.mm:5796`) → estructura en `[[buffer(0)]]` del shader fragment → consulta → relectura del toque — pasaba, pues, desde el principio; lo bloqueado era solo la respuesta.

**2) Cambiar la respuesta toca dos sitios, y los dos dicen « la plataforma responde como calcula ».** `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs`: `supports_raytracing_from_render` pasa de `Some(false)` a `Some(facts.raytracing)`, con un test unitario que afirma la misma respuesta que `supports_raytracing`. `crates/reims-vgpu/src/graphics/device_info.rs::lane()`: `supports_raytracing_from_render` sale de la lista de off forzados (el comentario original decía que podría abrirse cuando se detectaran rayos en fragment, ya está hecho). Los otros cuatro puntos (`primitive_motion_blur`, `function_pointers_from_render`, `render_dynamic_libraries`, `placement_sparse`) siguen `false` forzados e intactos.

**3) Prueba en la máquina real (`fragrt.m`, exe 257 691 648 B, bundle invitado 2 491 536 B).**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     <- de 0 a 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4) Una regresión real corregida de paso.** Tras el cambio del flag, en la primera entrada de regresión el intersector box de cinco argumentos (`[[intersection(bounding_box)]]` solo recibe origin/direction/min/max/primitive_id y **no declara buffer propio**) dejó de compilar, `newComputePipelineState…` avisaba `Internal(Build)`. Causa: el sitio de llamada de `lower/raytracing/emit.rs::traverse` añadía **incondicionalmente** el fat-pointer del slot de argumentos de tabla como sexto argumento (esa firma tiene cinco). Corrección: `CandidateCall` / `EmitCx` reciben `intersector_own` (el número de `ParamRole::IntersectorArgument` del plan), el sitio de llamada añade exactamente tantos fat-pointers y ninguno para 0; la rama triángulo también añade según el número.

Tras la corrección, la regresión completa sobre cuatro sondas (mismo exe):

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 siete aserciones OK         RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                RESULT PASS
```

**5) Lo que falta aún.** La semántica de objeto de la tabla, y `function_pointers_from_render` más los otros tres siguen cerrados; del lado render solo se reconoce « un fragment lanza rayos más una estructura triángulo », la tabla de intersección en fragment (interfaz invitada presente, no ejecutada) no está cubierta. `IntersectionKind::Curve` se añadió en 8.13.

### 8.13 Quinto punto cerrado: primitiva curve e intersector curve (2026-12-13)

Las curves de Metal 3.1 tienen dos grietas independientes: **la geometría** (un `MTLAccelerationStructureCurveGeometryDescriptor` como BLAS) y **el intersector** (`[[intersection(curve, curve_data)]]`). Las dos tienen que estar terminadas para que pase de verdad. Solo la geometría significa: una curve solo se puede tocar con el intersector triángulo estándar.

**1) Leer con precisión la posición oficial.** Campos del descriptor: `controlPointBuffer(+Offset)`, `controlPointCount`, `controlPointFormat` (Float3=30, Float=28, Float4=31), `controlPointStride` (0 = compacto), `radiusBuffer(+Offset)`, `radiusFormat`, `radiusStride` (0 = 4), `indexBuffer(+Offset)`, `indexType`, `segmentCount`, `segmentControlPointCount` (2/3/4), `curveType` (Round=0/Flat=1), `curveBasis` (BSpline=0/CatmullRom=1/Linear=2/Bezier=3), `curveEndCaps` (None=0/Disk=1/Sphere=2). La firma del intersector curve solo tiene `accept_intersection` (**sin distancia**), en las entradas se añade `curve_parameter` (float, calculado por Metal y transmitido), y `intersection_type::curve` vale **3** (none 0 / triangle 1 / box 2).

**2) Lado invitado: el SDK es demasiado viejo, la clase viene por nombre.** En las cabeceras invitadas, `MTLCurveBasis` y `MTLCurveGeometryDescriptor` dan cero resultados. El descriptor se rellena por `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` más KVC, y el encoder reconoce la geometría curve por `respondsToSelector:@selector(controlPointBuffer)`. Nuevo `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7×u64 + 11×u32 + `reserved` explícito, 112 B en total. Sin eso el relleno de alineación de 8 B de los últimos 44 B provoca un E0277 en `IntoBytes`). En `RgfxMetalDevice+Queries.mm::rgfxASTriangles` se suma `segmentCount * 256` — si no, un descriptor curve obtiene 0 triángulos y una sola página de 4096 B, la teselación del host no entra (visible con el valor de repli `CURVE sizes=4198400`).

**3) Lado host: la curve se tesela en una malla de triángulos tubular.** `rt_platform/curve.rs` nuevo: `SAMPLES=9`, `SIDES=6`, 96 triángulos por segmento, pesos para Linear/Bezier (3,4)/CatmullRom (4)/BSpline uniforme (3,4), el radio interpolado con la misma función base, la tangente diferenciada numéricamente y un sistema ortogonal construido sobre ella, la salida como **abanico de triángulos** (triangle soup, número de vértices = 3×número de triángulos). Un error real aquí: la primera versión emitía 54 vértices por anillo pero declaraba 288 (96×3), y una geometría triángulo Vulkan sin índice solo cubre los 54 primeros, el resto es 0 — el rayo pasaba de largo (`OUT_HIT=0`). Con triangle soup: `OUT_DIST=1.7500`.

**4) intersector curve: modelado ABI, llamada desde el candidato y apertura de tres rechazos aguas arriba.** `abi/mod.rs`: `IntersectionParam::CurveParameter` ; `layout()` con `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, reglas como el triángulo (subsecuencia estrictamente creciente, resultado `accept && !distance`) ; `abi/module.rs::intersection_signature` reconoce `air.curve_parameter`. `lower/emit.rs::emit_intersection_function` : `CurveParameter => f32t`. `lower/raytracing/emit.rs` : `curve_candidate()` convierte el índice de triángulo del candidato en `(segment, t)` — `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8` ; la rama curve del `traverse` (llama solo desde un candidato triángulo, pasa seg/geom/t en el orden de la firma, completa el fat-pointer vía `intersector_own`, y en caso de aceptar `ray_query_confirm`). Aguas arriba hay dos sitios que dicen explícitamente « curves no soportadas » — los dos deben volverse contraimplementaciones, o no compila nada: el rechazo uniforme `if t.curve_data { return Err(...) }` en `lower/raytracing/mod.rs` y el filtro `matches!(kind, BoundingBox | Triangle)` en `canon/intersector.rs::plan` (por eso el intersector curve no se elegía, `chosen=false`). Sin cambios, los errores son `curve tags refused` e `Internal(Invariant)`.

**5) Dos errores reales (encontrables solo por la sonda).** `committed()` escribía para curve el tipo siempre como constante 3, anunciando así también `type=3` **sin toque**, lo que parece que el camino de rechazo no muerde — cambiado a « solo en un commit real (distinto de 0) el tipo 3, si no 0 ». La `PrimitiveId` de `committed()` devolvía el número de triángulo Vulkan (47) tal cual, cuando un toque curve de Metal quiere el **número de segmento** (0) — para curve, dividir por 96. Más escondido aún: el sitio de llamada leía el candidato con `ray_query_get(..., true)` (sentido commit), es decir 0 en fase de candidato, por lo que `curve_parameter` del intersector era siempre 0. La rama triángulo usa `false`, y quien lo imita ha corregido; tras la corrección el intersector recibe 0.5 como argumento de segmento.

**6) Pruebas en la máquina real (exe 257 728 512 B, bundle invitado 2 495 872 B).** `curvebuild.m` (geometría): `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`, `CURVE_BUILD PASS`. Log del host `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m` (intersector): una curve linear (puntos de control `(0,0,0)-(1,0,0)`, radio 0.25, índices uint16), `intersector<curve_data>` desde `(0.5,-2,0)` en `+y`; el intersector `[[intersection(curve, curve_data)]]` recibe `primitive_id`/`curve_parameter` más `[[buffer(0)]]` propio y acepta si `tparam >= ctl[0]`:

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   (segundo lanzamiento con umbral 2.0, rechazo correcto)
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED todos OK        RESULT: PASS (0 failures)
```

Regresión completa con el mismo exe: `boxone -DSIDED=1` (1.0/2.0), `boxone -DSIDED=0` (0.0/0.0), `boxbuf` (3.0/7.0), `triisect` (D=2.0, prim=0, type=1, bary 0.25/0.25, count 2.0), `fragrt` (`FROM_RENDER 1`, PIXEL R=1 G=255), `curvebuild` (1.75/47) todos `RESULT: PASS`.

**7) Decir la posición con claridad, no presentarla como solución.** Distancias y argumento de segmento son **precisión de teselación** (9 samples × 6 lados, tubos lineales) y no el valor analíticamente exacto de una curve. Quien quiera reducir el error sube los samples y paga en triángulos. La hipótesis « `type` vale siempre 3 » se debe a que el invitado hoy monta una sola geometría curve por BLAS; mezclar triángulo y curve en una misma BLAS no está soportado. No implementado: `curveType=Flat` (solo tubos redondos), `curveEndCaps != None`, la semántica a nivel de objeto de las primitivas curve más allá de `[[primitive_id]]` (con varias geometrías, la atribución de tipo y número de segmento debería ramificarse por `geometry_id`).

### 8.14 Sexto punto cerrado: semántica a nivel de objeto de la tabla (las dos mitades del índice de tabla, las entradas vacías no llaman) (2026-12-13)

La grieta del sexto punto no es « ¿se puede llamar al intersector » sino **con qué entrada se le llama**. Las dos posiciones oficiales hay que leerlas juntas: **Metal** (doc de Apple `intersectionFunctionTableOffset`) dice que el índice de tabla es el offset de la instancia más el offset de la geometría, texto original « Metal adds this offset to the instance offset … The sum of these offsets provides an index » ; **Vulkan** (GLSL `gl_RayQueryCandidateIntersection` / `InstanceShaderBindingTableRecordOffset` de la ray query SPIR-V) solo da a la ray query la mitad instancia y dice en original « for ray queries this member has no functional effect, but is provided for completeness ». **La mitad geometría la tiene que sumar la capa de traducción misma.**

**1) Lado host: sumar las dos mitades y escribirlas como offset de registro de instancia.** `rt_platform/acceleration.rs`: `AccelerationStructure` recibe `table_offset: AtomicU32` con `table_offset()` / `set_table_offset()` ; `build_triangles` / `build_aabbs` toman el offset de geometría como último argumento y lo memorizan ; `build_instances` recibe `tables: &[u32]`, calcula por instancia `table = instance_offset + geometry_table`, rechaza por encima de `0x00ff_ffff` (no cabe en 24 bits) y escribe `instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`. Tres capas de paso en `rt_platform/device.rs` (`CurveBuild` con `table_offset`, los tres métodos de trait de build con `_table_offset`, las instancias con `_tables`). Cable: el `_pad` del registro triángulo pasa a `intersection_table_offset` (sigue 80 B), el registro box crece de 40 a 48 B, el registro curve de 13 a 14 u32 ; `decode/mod.rs` transmite en tres sitios, `PendingBuild.table_offset` y un `geometry_tables: Mutex<HashMap<u64,u32>>` común (memoriza el offset de geometría bajo el ID de objeto AS invitado y lo recupera al build de instancias — evita « build diferido aún sin terminar, así que 0 leído »). Invitado: las tres funciones de codificación de `RgfxSerializer.cpp/.hpp` toman el parámetro y lo escriben ; los tres sitios de `RgfxAccelerationStructureEncoder.mm` pasan `intersectionFunctionTableOffset` (para curve protegido por `respondsToSelector`, porque el SDK viejo no tiene el atributo), y el protocolo de `RgfxCurveGeometryDescriptor` recibe el propietario del atributo (sin él `-Werror` no pasa).

**2) Semántica de objeto: la entrada de tabla decide la llamada.** Grieta: la rama intersector triángulo de `lower/raytracing/emit.rs::traverse()` llamaba **incondicionalmente** `fb.call` sobre un candidato triángulo. Existía la función de comprobación `intersector_bound()` (líneas 476–505), pensada para saber « ¿tiene este entry de verdad este intersector », **estaba escrita y sin un solo sitio de llamada en todo el archivo**. Consecuencia: aunque la entrada 0 de la tabla no tuviera nada, se llamaba — algo que Metal no permite (una entrada sin poner ignora esa intersección y no registra candidato alguno). Corrección: `reached = triangle && intersector_bound(fb, query, table, c.word)` ; sin tabla (`table.is_none()`) queda el comportamiento anterior « cada candidato triángulo alcanza el intersector » (sin tabla no hay « entrada » que comprobar). `intersector_bound` lee `InstanceShaderBindingTableRecordOffset` como índice, toma por `SIZE_WORD`/`FIRST_ENTRY_WORD` la entrada del rango, 0 fuera del rango, y compara al final con el vocabulario `FunctionHandle` del intersector mismo (`NULL_WORD`/`RESERVED_WORD` no coinciden, obviamente).

**3) Pruebas en la máquina real.** La sonda `insttable.m` se rehízo en **un dispatch por estructura** (`k_b` tres veces seguidas, A/B/C una vez cada una), cada lanzamiento dispatchado por separado para evitar interferencia entre sitios múltiples:

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A muestra que la mitad instancia actúa (entry=1 se llama), B que la suma del host de la mitad geometría también actúa (entry=1 se llama), y C que una entrada vacía (entry=0, sin `setFunction`) **ya no llama al intersector** y no registra candidato (distance -1, calls 0). Es el caso donde, antes del cableado de `intersector_bound`, se medía realmente `distance 2.0 / calls 1.0`, así que hay comparación antes/después.

Regresión completa con el mismo exe (sin regresión): `boxone -DSIDED=1` (`INTERSECTOR_RAN` y `HIT_IS_BOUNDING_BOX`), `-DSIDED=0` (`INTERSECTOR_REFUSAL_HONOURED`), `boxbuf` (3.0/7.0 más `INTERSECTOR_BUFFER_READ`), `triisect` (prim/bary/rechazo cinco), `fragrt` (`PIXEL R=1 G=255`), `curveisect` (argumentos/segmento/rechazo cinco), `curvebuild` (`OUT_HIT=1.0 OUT_DIST=1.7500`) todos `RESULT: PASS`.

**4) Otra limitación encontrada en la misma pasada (un juicio anterior se retira y se anota sin rodeos).** Aquí ponía « dentro de una invocation, solo el primer sitio intersect llama realmente al intersector » — **es falso y se retira.** Medido de nuevo con la sonda « cada sitio tiene su tabla, su contador » (`k_two` / `k_miss_hit` en `insttable.m`): delante de cada sitio hay una `OpRayQueryInitializeKHR` de ocho argumentos distintos (las tres `OpFunctionCall` de SPIR-V apuntan al intersector). Los datos reales:

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     (miss y luego hit: el sitio más tardío también llama)
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   (misma tabla en dos slots: dos llamadas)
TWO_SITES: first 2.00/0.0 second 2.00/2.0        (dos tablas: dos llamadas, en el contador de la segunda)
TWO_SITES_SWAPPED: sigue el orden de liaison y aterriza en la nueva tabla final
```

Conclusión: **los sitios más tardíos no se suprimen**, las llamadas multi-sitio existen. El problema real es el slot de buffer de argumentos — por dispatch hay un solo slot de argumentos de intersector sintético (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, y `< BUFFER_SLOTS = 31`), y varias tablas de intersección ligadas a la vez se pisan, así que el intersector recibe los `[[buffer(n)]]` de la última tabla. Es una **limitación de diseño del slot sintético único** y no « no se llama ». Para que varias tablas tengan cada una sus argumentos en un dispatch, habría que hacer crecer el slot sintético de « solo 30 » a « 30 + k », ramificar por ID de tabla, ampliar `BUFFER_SLOTS` y poner el ID de tabla en el `setBuffer:offset:atIndex:` invitado — eso toca el cable y el presupuesto de slots, es un punto aparte, que no se cambió a la ligera en esta pasada.

### 8.15 Segundo punto cerrado: leer tablas de funciones visibles en render (2026-12-13)

El segundo punto de 8.3, « un shader de render lee un slot de tabla visible », está corregido. La causa era que la runtime, al construir las entradas de render, dividía los slots en tres tipos y solo aceptaba buffers normales:

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

Las tablas de funciones visibles y las tablas de intersección son ambas, en `pipeline::table`, « un buffer readonly de vocabulario u32 », y esa condición las echaba fuera, de modo que todo el pipeline de render se rechazaba con `DrawInput { cause: Slot }`. La corrección quita ese `if` y pone los tres `BufferKind` como buffers readonly en el descriptor (`metal2vulkan-runtime/src/render.rs`, una condición en un sitio).

La sonda en la máquina real, `fragtable` (un `visible_function_table<int(int)> ft [[buffer(0)]]` declarado en el fragment, leído por `is_null_visible_function_table(ft)`, una tabla vacía de 8 entradas ligada, un triángulo a pantalla completa dibujado en 4×4 RGBA8):

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

El punto clave: `is_null_visible_function_table` devuelve false con una tabla realmente ligada, y el código fragment toma la rama « no vacía » y escribe rojo — es decir, « la tabla se ha leído ». Antes del cambio, la misma sonda se rechazaba en `RENDER_PIPELINE`.

En el mismo lanzamiento se ejecutó luego `insttable` para comprobar que la regresión de los seis puntos no se ve afectada: `A_INSTANCE_OFFSET` 2.0/1 OK, `B_GEOMETRY_OFFSET` 2.0/1 OK, `C_NO_OFFSET` -1/0 OK. Sigue abierto el punto « argumentos de dos tablas » (octavo punto, aparte).

Falta aún un punto: varias tablas con cada una su propia colección de argumentos de intersector en un dispatch (final de 8.14). Es un límite de arquitectura, ver 8.16.

### 8.16 Octavo punto: varias tablas con sus propios argumentos de intersector en un dispatch (límite de arquitectura, 2026-12-13)

La semántica de Metal dice: los argumentos se liga al objeto de la tabla de intersección, y el momento de la llamada decide qué datos se leen (ver `setIntersectionFunctionTables(_:bufferRange:)` y el `get_buffer` de WWDC22). Esta capa no puede esa mitad. La cadena de evidencia en cinco intentos:

**Intento 1｜tirar el slot de tabla desde los dos lados** (`emit` y host juntos `30 - table_slot`): compila ; en la máquina real A/B/C `calls 0` (distancia sigue 2.0), no muere, `COMPLETED`.

**Intento 2｜solo el host liga a 29**: real `ERROR_DEVICE_LOST at vkQueueSubmit2`, `BLAS_BUILD_* FAILED … victim of GPU error/recovery`.

**Intento 3｜instrumentación**: el host escribe `RT isectroot: table_slot=Some(3) slot=27`, pero `RT table bind` nunca aparece — prueba de que « el número de slot tiene que existir de verdad en el layout/plan ».

**Intento 4｜diferenciación por offset**: cambiando el offset del puntero del sitio de llamada de 0 a 16 B, `calls` pasa de 1 a 0 en A/B, C ya era 0 — prueba de que el intersector usa el base+offset que da el sitio de llamada (los offsets están permitidos), y no el número raíz fijo.

**Intento 5｜buffer de packing**: el número raíz queda 30, `slot de tabla × 4096` como offset, el host copia los argumentos de cada tabla a un scratch buffer host y lo liga en bloque a 30. Compila, real A/B/C todos `calls 0`. Causa: el buffer de argumentos es memoria invitada, pero el intersector escribe en el packing buffer del host y no ve la reescritura del `ctl` invitado — un error de dirección.

**Intento 6｜ocho slots de argumentos sintéticos**: siete `ParamBinding` para argumentos de intersector en la ABI (números de argumento AIR falsos), la raíz del sitio de llamada `slot_root(slot_root(30 - table_slot))`, el host liga a `30 - (s+index)`. El pipeline aguanta (`COMPUTE_PIPELINE: OK`, `FUNCTION_HANDLE: OK`, `INTERSECTION_TABLE: OK`), pero `BLAS_BUILD_0/1` ambos `FAILED`, host `device … was lost at vkWaitSemaphores`. Causa: `memory/plan.rs` solo asigna slots a argumentos **realmente referenciados** (`if !u.referenced { continue; }`). Los números de argumento falsos no están referenciados y no coinciden con la firma de la función, así que el slot no existe.

**Intento 7｜modelar el argumento como tabla de ocho elementos** (`selectable` en `provenance::BufferTable`, lectura de todo el rango, la capa de planificación pone el slot por la cabecera de tabla, el sitio de llamada toma el elemento por el slot de tabla, el host liga por el slot de tabla): compila, pipelines render y compute rechazados directamente, y el log del host muestra el sitio exacto:

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

O sea la primera instrucción de la función de intersección. La causa es el conflicto de las dos mismas mitades: la capa de planificación exige « argumento = raíz de ocho elementos », la capa de lowering (`lower/access/buffer_table.rs::table_operand`) solo permite « el acceso a un elemento de tabla debe llevar el índice de elemento », y una función de intersección es normalmente una resolución de referencia de puntero sin índice.

**Conclusión**: el modelo de esta capa de traducción para `[[buffer(n)]]` es « un argumento ↔ un slot, slots solo para argumentos referenciados », y `count != 1` se rechaza directamente por `AccessCause::BufferArray`. Para dejarlo pasar de verdad hace falta una nueva representación de puntero donde « un argumento se proyecta sobre varios descriptores y elige por número en ejecución », y las dos capas — planificación y lowering — deben cambiar: una capacidad nueva, no una reparación. Se anota aquí para no repetir los siete intentos. Dos direcciones de largo plazo conocidas como correctas: ① `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer` resuelve la referencia directamente, pero exige pasar todas las representaciones de puntero de dispositivo de « slot más offset » a « dirección host de 64 bits », con efecto en visitas, atómicos, copias, replay de ICB y los seis puntos superados) ; ② una zona de merge en el host más sincronización copy-in/copy-out (para eso hacen falta un buffer de merge visible del invitado y reidentificar los conjuntos leídos/escritos de los argumentos).

## 9. Revisión documento contra código, 2026-12-15: errores corregidos

| Edición anterior | Lo que dice el código | Cómo re-verificar |
| --- | --- | --- |
| «seis clases realmente implementadas» | seis clásicas más las dos del compilador de 12-14; 8 `@implementation RgfxMTL4` en el paquete vivo, 6 en el overlay 12-08 | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| «cuatro comandos del cable 0x21f-0x222» | **seis**, más `_BUILD_BOXES` = 0x223 y `_BUILD_CURVES` = 0x224 | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs` (líneas 1687-1707) |
| «cuatro ramas de decodificación 5445/5462/5521/5539» | **seis** 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs` «67,447 bytes / 1,342 líneas» | **105,071 bytes / 2,041 líneas** en el overlay (árbol de trabajo 105,710 / 2,054) | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| «la única grieta restante es la tabla de funciones de intersección» | la tabla pasa en el pipeline state; abiertos sólo 8.16 y la creación device que devuelve nil | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` (línea 314) |
| introducción de la sección 8: «sólo faltan dos cosas: intersector box/curve y el slot de tabla visible» | ambas cerradas en 8.9 / 8.13 / 8.15 y probadas en máquina real; la introducción queda anulada | salidas de sonda en 8.9, 8.13, 8.15 |
| el grep de la sección 6 apunta a `overlay/.../RgfxHeap.mm` | el overlay tiene 18 archivos y **no** tiene `RgfxHeap.mm`; ese comando no hace nada allí | `ls overlay/guest/bundle/src | wc -l` (18); `ls ~/r/guest/bundle/src | wc -l` (221) |
