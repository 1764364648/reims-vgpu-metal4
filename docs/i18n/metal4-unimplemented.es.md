# Stubs de Metal 4: qué construimos de verdad, qué sigue vacío y por qué

<!-- edición es · 1:1 con la edición china de referencia · secciones, tablas y salidas medidas conservadas literalmente -->

Este documento responde tres preguntas: qué clases `MTL4` del bundle invitado son implementaciones reales, qué puntos de entrada se rechazan, cuáles se aceptan sin hacer el trabajo, y dónde se atasca cada uno. Todo se contrasta con el código: `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`.

## 1. Las seis clases realmente implementadas

Todas se apoyan en el mismo protocolo de cable clásico:

| Clase | Protocolo | Qué hace | Límite conocido |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | puro token: `allocatedSize` = 0, `reset` no hace nada | no hay ruta de recuperación por allocator en el cable |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | toma un `MTLCommandBuffer` de la única cola clásica en cada `beginCommandBuffer…`; `renderCommandEncoderWithDescriptor:` y `computeCommandEncoder` crean codificadores reales; `endCommandBuffer` contabiliza; `rgfxSubmit` confirma; los grupos de depuración pasan | sin resolución de dependencias en GPU; el orden de grabación es el orden de envío |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` llama a `rgfxSubmit` uno a uno; `signalEvent:value:` / `waitForEvent:value:` mediante un búfer clásico que lleva solo esa operación | sin drawable, sin mapeo sparse |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | anota cuatro nombres por slot: dirección GPU del búfer, ID de recurso, ID de textura, ID de sampler; **desde 12-14 también `attributeStride`** (`_bufferStrides`, el codificador de render envía realmente `setVertexBuffer:offset:attributeStride:atIndex:`) | la tabla no enlaza nada; el enlace ocurre en `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | pipeline, `setArgumentTable:` (resolución y enlace por slot), memoria de grupo, `dispatchThreadgroups:`/`dispatchThreads:` (hilos→grupos), dispatch indirecto por dirección GPU, `endEncoding` | `setImageblockWidth:height:` está vacío; `dispatchThreadsWithIndirectBuffer:` no codifica |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | copia íntegro el `MTL4RenderPassDescriptor` a un pass clásico, divide `setArgumentTable:atStages:` en vertex/fragment/tile, `endEncoding` | el resto de selectores va por `forwardingTargetForSelector:` |

Malentendido frecuente: el comentario de cabecera (hacia líneas 471–485) aún dice que los codificadores Metal 4 «no están aquí» y que ambos puntos de entrada devuelven nil — **ese comentario está obsoleto**. Hoy ambos devuelven codificadores reales. También hay dos selectores privados cableados: `newCommandQueue4` y `newDevicePoolAliasedCommandAllocator`.

## 2. Puntos de entrada que rechazan directamente

> **Revisión del 2026-12-14 (invitado `~/r/guest/bundle/src`, 223 archivos, estado 12-14)**: los ocho puntos de esta sección ya no son rechazos. El paquete de cable trae clases y cuerpos; cada fila lleva «**implementado en 12-14**» con archivo y línea. El `overlay/guest/bundle/src` del repo es la instantánea de 18 archivos de 12-08 y sigue en la versión de rechazo — esa fue la causa del error anterior, no una regresión. «Implementado», en los contadores, significa: objeto y almacenamiento existen y los valores se rellenan con `MTLCounterErrorValue` (0xFF…) o 0 — no nil, pero tampoco contadores GPU reales.

### Compilador y datos de pipeline

| Punto de entrada | Retorno | Razón |
| --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **implementado en 12-14**: `RgfxMTL4Compiler` (no nil), sin error | `Unsupported.mm:262` devuelve `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`; `@implementation` línea 1589, `RgfxMTL4CompilerTask` línea 1904; `newLibraryWithDescriptor` pasa de verdad a `newLibraryWithSource:`. `pipelineDataSetSerializer` sigue nil; `newDynamicLibrary:` en el compilador informa «Dynamic libraries have no creator on this device» |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1, «Device does not support Metal 4.» |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | sin comando equivalente en el cable |
| `newPipelineLibraryWithFilePath:error:` | nil | formato de archivo privado de Apple |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 → `MTLBinaryArchiveDomain` 2; si no, unsupported. **La cadena clásica `MTLBinaryArchive` está viva**: `Pipelines.mm:1218`, `RgfxBinaryArchive.mm:666` y siguientes, con add completo (compute/render/tile/mesh, function, library) y `serializeToURL:error:` con escritura atómica |

### Contadores y marcas de tiempo

| Punto de entrada | Retorno | Razón |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **implementado en 12-14**: `RgfxCounterHeap` (nil solo si descriptor nil o `count==0`) | `RgfxCounterHeap.mm`: búfer compartido `count * 8B`, valor inicial 0, `resolveCounterRange:` / `invalidateCounterRange:` reales |
| `newCounterSampleBufferWithDescriptor:error:` | **implementado**: `RgfxCounterSampleBuffer` | `Resources.mm:640`, stride según `counterSet` (conjunto vacío = 1), `MTLBuffer` compartido, `memset(0xFF)` — todas las muestras leen `MTLCounterErrorValue` |
| `resolveCounters:withRange:` | **resolve real**, delega a `resolveCounterRange:` (`Resources.mm:663`) | el antiguo «nil» era falso |
| `writeTimestampIntoHeap:atIndex:` | **escribe en silencio y sin registro** | `Unsupported.mm:674`, cuerpo vacío, comentario: el carril no lleva consulta de marca de tiempo, la entrada queda 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **realmente implementado**: resuelve la dirección GPU vía `RgfxAddressIndex` y envía una copia clásica (`Unsupported.mm:682`) | el antiguo «unsupported» era falso |

### Ray tracing: crear, enlazar, construir, instancias, heap, tamaño compacto, blit→build en el mismo búfer — todo pasa

Hay que separar: el lado host estaba listo desde hace tiempo; la clase de objeto invitada, los puntos de creación y el codificador de construcción están implementados y han acertado en un invitado macOS real (`HIT_DISTANCE: 1.000`). **La frase anterior «el codificador de construcción sigue devolviendo nil» está obsoleta**; valen esta sección y la sección «estado de implementación» al final.

Lado host (todo añadido por nosotros, ausente en upstream):

| Capa | Trabajo | Prueba |
| --- | --- | --- |
| Backend Vulkan | `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` nuevo: 67.447 bytes, 1.342 líneas — `make`, `build_triangles`, `build_instances`, `copy_to` (formato compacto incluido), `sizes_for_triangles`, `gpu_address`, `destroy`, hasta `VkAccelerationStructureKHR` | upstream `rt_platform/` tiene 7 archivos, falta acceleration.rs |
| Objeto de plataforma | `core/platform/device.rs`: tres huecos (`new_acceleration_structure`, build, copy); `rt_platform.rs`: `pub mod acceleration` | ausente en upstream |
| Protocolo de cable | cuatro comandos: `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222) | `wire.rs` upstream: `ACCELERATION_STRUCTURE` aparece una vez, cero comandos |
| Decodificador host | cuatro ramas en `graphics/decode/mod.rs`: CREATE (5445), BUILD (5462), COPY (5521), BUILD_INSTANCES (5539) | ausente en upstream |
| Enlace invitado | `setAccelerationStructure:atBufferIndex:` (compute, op 8224) y cinco etapas de render (op 4191) pasan de vacío a real | upstream: `if (as != nil) RGFX_UNSUPPORTED("ray tracing")` |
| Cabecera C | `include/reims_graphics_wire.h` sincronizada | — |

**Añadido el 2026-12-12 y compilado dentro del invitado real:**

| Capa | Trabajo | Archivo |
| --- | --- | --- |
| Clase de objeto invitada | `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`; `size` de creación, `gpuAddress` 0, `allocatedSize` = size, Private, Tracked, DefaultCache; `dealloc` vía `rgfxRetireThen:` | `RgfxAccelerationStructure.h/.mm` (nuevos) |
| Creación | cuatro puntos reales (`WithSize:`, `WithSize:resourceIndex:`, `WithDescriptor:`, `WithSize:withDescriptor:`), nivel según `descriptor.type` (por defecto bottom=1); las dos variantes `…WithBuffer:offset:` nil en la instantánea del repo, **el paquete las tiene**: `OVER_BUFFER_BUILD_STATUS: 4`, `OVER_BUFFER_HIT: 1.000` | `RgfxMetalDevice+AccelerationStructure.mm` (nuevo) |
| Cable | `RgfxSerializer::createAccelerationStructure(size, ty)` con `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` | `RgfxSerializer.hpp/.cpp` |
| Tamaños | 160 B/triángulo + página inicial 4096, scratch 224 B/triángulo, redondeo 4 KiB; heap con el mismo cálculo, alineación 4096 — deliberadamente holgado | `RgfxMetalDevice+Queries.mm` |
| Tabla de rechazo | seis selectores de creación y `accelerationStructureSizesWithDescriptor:` salen del rechazo; solo queda `newIntersectionFunctionTableWithDescriptor:` | `RgfxMetalDevice+Unsupported.mm` |

**Prueba de compilación**: `make bundle` en el invitado, salida 0, `grep -c "error:"` = 0, artefacto 2.350.536 bytes; `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20.584 B) y `RgfxMetalDevice+AccelerationStructure.o` (5.616 B) presentes; `nm -gU` muestra la clase y `__ZN14RgfxSerializer27createAccelerationStructureEyj`; el único error de la primera ronda fue un `#include` faltante de `RgfxLogOnce.hpp`.

**Prueba de ejecución** (máquina real, driver nuevo instalado en la ruta del sistema):

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
```

Tres conclusiones: la creación realmente cuaja (el invitado solo devuelve nil si el host rechaza o el estado no es OK); 167.936 / 229.376 bytes encajan con 160 B y 224 B más alineación de página; el selector de codificador existía pero entonces devolvía nil.

Fallas halladas y corregidas en esa ronda: (1) el tamaño solo leía `triangleCount` del descriptor e ignoraba `geometryDescriptors` → 1000 triángulos obtenían 4096 bytes; (2) faltaba `accelerationStructureCommandEncoder` y provocaba `unrecognized selector` — primero nil, luego **codificador real** `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` 1869–2118, 250 líneas) con `buildAccelerationStructure:descriptor:scratchBuffer:` / `copyAccelerationStructure:toAccelerationStructure:` / dos `refit…` (reconstrucción total) / `copyAndCompact…` (copia); en la máquina `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`.

**Aún abierto:**

| Hueco | Estado | Bloqueo |
| --- | --- | --- |
| BUILD/COPY como flujo de comandos | el invitado sigue usando mensaje inmediato por el anillo de control (`RgfxSerializer.cpp:1110`, `wire.rs` sin `RGFX_OP_*ACCEL*`). **El 12-12 el host igualó la semántica** con descarga diferida (tras `finish_command_buffer`, vértices desde la copia de GPU): `-1.000` → `1.000` | semántica equivalente, un envío de más; el orden estricto exige una familia de ops |
| Tabla de funciones de intersección | **añadida el 12-12**: creación a nivel pipeline (1 compute + 5 render, todas las etapas), `RgfxIntersectionFunctionTable`, entradas triángulo opaco, enlace en cinco etapas y el codificador compute, sonda `RESULT: PASS` | quedan intersecores personalizados (box/curve) y la lectura de la tabla en un shader de render (capítulo 8) |
| AS sobre heap | la instantánea rechaza en 5 puntos (679/685/692/699/707); **el paquete implementa**: `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | la instantánea va por detrás del paquete |
| Construcción de instancias | la instantánea solo lee `geometryDescriptors.firstObject` y sale con descriptor de instancia; **el paquete implementa**: `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | igual; la rama de instancia añadida en el overlay es código de prueba no verificado |
| AS sobre búfer propio | instantánea nil (líneas 73/79); **el paquete implementa**: selector presente, `NON_NIL`, `HIT 1.000` | igual |
| Reescritura del tamaño compacto | instantánea `RGFX_UNSUPPORTED`; **el paquete implementa**: `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | igual |

**Por qué el codificador corre pero la semántica aún no es estricta:** CREATE/BUILD/COPY/BUILD_INSTANCES son mensajes inmediatos en el anillo de control, mientras los blits/compute clásicos son ops en orden de GPU. Ese desfase se cerró del lado host el 12-12 (build se retiene en `PendingBuild` y se descarga tras `finish_command_buffer`, leyendo vértices primero de la copia de GPU). Resultado: `mtas_stream` / `stream2` / `stream3` de `-1.000` a `1.000`, `query` / `inst` sin regresión.

En una frase: **crear, enlazar, construir triángulos, consultar rayos, construir instancias, crear sobre heap, crear sobre búfer propio, reescribir el tamaño compacto y blit→build en el mismo búfer pasan con el paquete de driver de cable; en la máquina `HIT_DISTANCE: 1.000` (también a través de una TLAS). El único hueco real que queda es la tabla de funciones de intersección.**

### Punteros de función

- `functionHandleWithBinaryFunction:` → nil. El comando de cable (0x236) existe, pero falta el objeto `MTL4BinaryFunction`: sin compilación ni serialización no hay handle.

### Bibliotecas dinámicas: dos reales, cuatro rechazadas

| Punto de entrada | Estado | Prueba |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **real**, exige `MTLLibraryTypeDynamic`, pasa por `RgfxDynamicLibrary` + `createDynamicLibrary`; si no, `MTLBinaryArchiveDomain` 5 | `Pipelines.mm:680`, `RgfxSerializer.cpp:1530`, `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **real**, lee el `.metallib` y reporta errores como el Mac x86 | `Pipelines.mm:725` y siguientes |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | nil, `MTLDynamicLibraryErrorUnsupported` | `Unsupported.mm:303–334` |

Además el host debe reportar `RGFX_FEATURE_DYNAMIC_LIBRARIES`, si no `setCarriesDynamicLibraries(false)` y los dos reales informan unsupported (`RgfxMetalDevice.mm:1356`).

### Objetos de disposición de argumentos

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Los argumentos los maneja el host según la disposición del descriptor (`RgfxArgumentEncoder`); el modelo de objetos de Apple nunca se usa, y un objeto de disposición invitado no tendría sentido en el cable.

### Recursos, sparse y otros

| Punto de entrada | Retorno | Razón |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (dos variantes) | nil + `MTLTensorDomain`/`InternalError` | sin comando tensor ni backend |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | sin heap sparse |
| `newSharedTextureWithHandle:withResourceIndex:` | **implementado en 12-14**: delega a la variante sin índice (`Resources.mm:354/378`) | el antiguo «nil» era falso |
| `newTextureViewPoolWithDescriptor:error:` | **implementado**: `RgfxTextureViewPool` (entrada `Unsupported.mm:299`, `@implementation` 1440): `resourceViewCount` slots, `setTextureView:atIndex:` crea vistas reales, `rgfxStore:atIndex:` las registra para la resolución y devuelve `gpuResourceID` | el antiguo «ausente del cable» era falso |
| `newLateEvalEvent`, `newPerformanceStateAssertion:error:`, `newProfileWithExecutionSize:` | nil | sin concepto en el cable |
| `newRenderPipelineStateWithTileDescriptor:…` (sync/async) | error | sin creación de pipeline tile |
| `newLogStateWithDescriptor:error:` | `MTLLogStateErrorDomain`/`Invalid` | sin estado de log de shader |
| `machineLearningCommandEncoder` | nil | cero comandos `MACHINE_LEARNING` |
| `signalDrawable:` / `waitForDrawable:` | log unsupported | la presentación usa drawables clásicos |
| `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | log unsupported | sin comando de paginación sparse |

## 3. Aceptado pero degradado — y dos implementaciones tomadas por error como no-op

| Punto de entrada | Realidad |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **desde 12-14 el stride no se pierde**: `_bufferStrides` (`Unsupported.mm:987–995`), enviado en `:1364` |
| `renderCommandEncoderWithDescriptor:options:` | el codificador es real, `options` se descarta — sin codificación paralela/interrumpible (`Unsupported.mm:550`) |
| `useResidencySet:` / `useResidencySets:count:` / add-remove residency | **realmente seguido**: `RgfxResidencySet` (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1`, NSCountedSet, nombrado de IOSurface al enviar; sin comando de cable porque el host mantiene la asignación residente desde la creación hasta la liberación |

**Corrección de un juicio errado:** `setImageblockWidth:height:` se comporta distinto en tres clases: `RgfxComputeCommandEncoder` codifica **de verdad** (`RgfxCommandObjects.mm:6144` → `computeSetImageblockWidth` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → Vulkan `e.set_imageblock_size`, `rt_platform/compute.rs:363`); `RgfxIndirectComputeCommand` también (`RgfxIndirectCommandBuffer.mm:1120`); `RgfxMTL4ComputeEncoder` sigue vacío (`Unsupported.mm:1152`). La tabla del capítulo 1 acierta; la frase anterior «en realidad está implementado» era el error. `pushDebugGroup:`/`popDebugGroup:` pasan de verdad.

## 4. Cinco raíces

1. **No hay paquete de cable correspondiente.** Contadores, ML, drawable, tensor, conjuntos de pipeline, pools de vistas: ningún nombre de comando en `wire.rs`. Añadir una op exige tocar a la vez el codificador invitado, el decodificador host, el backend Vulkan y la cabecera C.
2. **No hay backend del lado host.** Pipelines tile, heaps sparse, inferencia ML no tienen implementación existente.
3. **Algunas semánticas Metal 4 crecen sobre objetos privados de Apple.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, objetos de disposición: su comportamiento está en el driver de Apple; un equivalente requiere comandos nuevos o conocer el formato binario.
4. **Conflicto estructural con el protocolo clásico.** Metal 4 = «la tabla enlaza, los hilos planifican, la cola envía»; clásico = «el slot enlaza, los grupos planifican, una cola». Lo alineable está alineado (tabla→slot, hilos→grupo, commit→clásico); lo no alineable (threads-per-grid indirecto, opciones de render paralelo) no se codifica ni se simula.
5. **A veces faltaba solo el último eslabón.** Ray tracing era de esos; el 12-12 se soltaron dos, queda uno (tabla de funciones de intersección) más la optimización de BUILD al flujo de comandos.

## 5. Qué falta para seguir

| Capacidad | Dónde intervenir | Dificultad |
| --- | --- | --- |
| Ray tracing Metal 4 | el codificador de build ya sirve; el paquete maneja instancias, heap, búfer propio, tamaño compacto. Quedan: ① BUILD/COPY como ops de flujo; ② tabla de funciones de intersección (el host necesita primero una tabla invocable y el mapeo SBT) | el momento: un blit antes del build en el mismo búfer obliga al flujo de comandos (hoy equivalente por descarga diferida); la tabla exige binary function/function handle |
| Compilador / conjuntos de pipeline | ops nuevas: descriptor → binario, serialización de conjunto | segunda cadena de compilación junto a la clásica |
| Contadores/marcas (`MTL4CounterHeap`) | op de marca GPU + `vkCmdWriteTimestamp` | conversión de dominio temporal, disposición del resolve |
| Codificador ML | familia de ops + backend | totalmente vacío, sin base |
| Sparse/placement sparse | heap sparse + comandos de paginación | el modelo de VRAM de QEMU debe expresar páginas no mapeadas |
| Drawable en la cola Metal 4 | ops de presentación | unificar con la ruta clásica o quedan dos juegos de tiempos |

## 6. Comprobarlo uno mismo

```sh
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

Sin resultado: la capacidad falta de verdad en el cable. Con resultado pero rechazo: aún «no cableada» — la tabla 5 dice qué capa falta.

## Estado de implementación de los stubs de ray tracing (2026-12-12)

Todas las conclusiones vienen de ejecuciones reales en el invitado macOS, no de deducciones por compilación.

| Elemento | Estado | Prueba |
| --- | --- | --- |
| cuatro puntos de creación | objetos reales | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | codificador real (antes nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | envía realmente `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` |
| origen de vértices en el host | bytes de CPU directos, el búfer compartido no tiene contrapartida | `HIT_DISTANCE: 1.000` |
| `acceleration_structure<>` en kernel compute | acierto real | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:…` | COPY real (cable `0x221`) | pasa |
| `refit` / `copyAndCompact` | reconstrucción / copia | equivalente, no óptimo |

Sonda de acierto: origen (0.2,0.2,1.0), dirección (0,0,-1), triángulo (0,0,0)-(1,0,0)-(0,1,0) → distancia geométrica exactamente 1.0, medido `1.000`.

**No implementado:** `newIntersectionFunctionTableWithDescriptor:` (añadido el 12-12: mismo vocabulario que las tablas visibles, `_pad` = 1 como tipo, triángulo opaco por palabra reservada, enlace vía `FUNCTION_TABLE_SET`; nivel device sigue nil, las seis del nivel pipeline pasan); blit→build en el mismo búfer (corregido el 12-12, ver abajo).

### Segunda medición del 12-12: cuatro «huecos» están implementados

Con el paquete de driver instalado (2.477.744 B) en el invitado:

| Elemento | Salida | Conclusión |
| --- | --- | --- |
| construcción de instancias | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | real |
| AS sobre búfer propio | `NON_NIL`, `OVER_BUFFER_BUILD_STATUS: 4`, `OVER_BUFFER_HIT: 1.000` | real |
| tamaño compacto | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | real |
| AS sobre heap | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | real |

Reproducción (invitado): `mtas_inst.m`, `mtas_gaps.m`, `mtas_gaps2.m`, `mtas_heap.m`, con `xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal`.

### Hueco original: blit y luego build en el mismo búfer (corregido el 12-12)

El orden era la causa, **no** el origen de los bytes de vértices (prueba host A/B con `REIMS_BUILD_NO_CPU_BYTES`: mismo resultado). Dos fallas simultáneas: BUILD salía como mensaje inmediato antes del blit; y la página de mapeo de CPU nunca la reescribe la GPU, así que estaba llena de ceros. Corrección en `graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs`: (1) descarga tras `finish_command_buffer` del búfer; (2) vértices desde la copia de GPU, bytes de CPU solo si el mapeo tiene datos reales; (3) `SHADER_READ` en la barrera de copia y `HOST_WRITE` para la ruta CPU.

| Sonda | antes | después |
| --- | --- | --- |
| `mtas_stream` | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` / `stream5` | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | sin regresión |

Log del host: antes `written=false [0.0 × 9]`, después `written=false [0.0,0.0,0.0,1.0,0.0,0.0,0.0,1.0,0.0]`.

### Atención: la instantánea de fuentes va por detrás del paquete binario

`overlay/guest` es el estado 12-08; recompilar (`make -j6 bundle`) hace regresar las mediciones (`HIT_DISTANCE: -1.000`), reinstalar el paquete devuelve de inmediato `1.000`. Por tanto: medir capacidades sobre el **paquete binario**, la rama de instancias añadida en el overlay es código de prueba no verificado, y la solución limpia es traer las fuentes invitadas correspondientes del paquete al overlay en vez de parchear una instantánea vieja.

## 7. Auditoría de stubs (2026-12-12): cada stub frente a «¿de verdad pasa?»

Método: todos los `RGFX_UNSUPPORTED` / `return nil;` de `overlay/guest/bundle/src/*.mm` (unos 270) agrupados por mensaje en 48 clases, cada clase contrastada con los comandos de `wire.rs`, las ramas de `decode/`, el backend Vulkan y sondas reales. Cuatro salidas:

| Clase | Ejemplo | Veredicto |
| --- | --- | --- |
| ① realmente ausente | tensor, heap de contadores Metal 4, codificador ML, sparse/placement sparse, loop/conditional GPU, pipeline tile, conjuntos de pipeline, cuatro variantes de biblioteca dinámica, depth bounds y color attachment mapping | cero comandos, sin backend — stub correcto |
| ② ya funciona, solo algunos puntos invitados rechazan | tablas de funciones visibles: `SUPPORTS_FNPTR: 1`, `FUNCTION_HANDLE_CREATE` (0x236) / `FUNCTION_TABLE_CREATE` (0x237) / `FUNCTION_TABLE_SET` (0x238), host `decode::function_table`, Vulkan `RtFunctionTable`; los cinco selectores de render delegan desde 8.1 a `newVisibleFunctionTableWithDescriptor:stage:` (`RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308`, 1559) | no es «falta en el host» |
| ③ instantánea detrás del paquete | instancias, heap, búfer propio, tamaño compacto | el paquete pasa, la instantánea sigue stub |
| ④ stub condicional, no hueco | residency (10, bajo `#if RgfxMakesResidencySets`), `kNoMeshes` (27), `function pointers, where the host makes none` | guarda de plataforma / precomprobación |

Hueco falso encontrado y corregido durante la auditoría: `supportsRaytracing` respondía siempre NO, `rt_platform/answers.rs` fijaba `Some(false)` y `device_info.rs::lane()` lo forzaba **otra vez**. Arreglar un solo sitio no sirve — log del host antes: `REIMS_RT: acceleration_structure_enabled true` y `REIMS_IDENTITY: flags […, 0, 0, 0, 1, …]`; tras quitar ambos: `SUPPORTS_RAYTRACING: 1`, `REIMS_IDENTITY: flags […, 0, 1, 1, …]`. `supportsRaytracingFromRender` quedó false y pasó a `true` el 12-13 tras la sonda de fragmento (capítulo 8, 8.12).

## 8. Tablas de intersección y tablas visibles de render: mediciones tras añadirlas (2026-12-12)

Resultado primero: **objeto, vocabulario, entradas triángulo opaco y enlace en cinco etapas de render más el codificador compute pasan, sonda PASS.** En la etapa de render, creación, llenado de handles, enlace y envío funcionan. Quedan dos cosas, ambas en la capa de traducción vendored: intersecores personalizados (box/curve) y «el shader de render lee un slot de tabla visible».

### 8.1 Qué cambió

Invitado (`~/r/guest/bundle/src`): `RgfxFunctionTable.h/.mm` con `RgfxIntersectionFunctionTable` (`MTLIntersectionFunctionTable`), `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` (+ rangos), `gpuResourceID`/`allocatedSize`/`resourceOptions` desde la respuesta; `setBuffer:offset:atIndex:` solo registra. `RgfxSerializer`: `createIntersectionFunctionTable` (`FUNCTION_TABLE_CREATE` con `_pad` = 1), `setFunctionTableEntriesOpaque` (ID `0xFFFF…FFFF`). `RgfxComputePipelineState.mm`: punto de entrada de `RGFX_UNSUPPORTED` a tabla real. `RgfxRenderPipelineState.mm`: cinco puntos de tabla, cinco de handle y cinco de tabla visible reales. `RgfxCommandObjects.mm`: compute 2 + cinco etapas × 2 setters codifican de verdad.

Host: `wire.rs` `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX`; `decode/function_table.rs` parte `function_table_set` en tramos por tipo (handles → `set_functions`, opaco → `set_opaque_triangles`); `core/platform/function_table.rs` + `rt_platform/function_table.rs` + implementación falsa + `metal2vulkan-runtime/src/function_table.rs` (`set_opaque_triangle`, `RESERVED_WORD`).

### 8.2 Mediciones (paquete, exe 256.009.216 B)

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

Tabla visible en la etapa de render (`mtas_vftbind`): `RENDER_PIPELINE: OK`, `FRAGMENT_HANDLE: OK`, `FRAGMENT_VISIBLE_TABLE: OK`, `TABLE_RID: 170983424`, `COMMIT: COMPLETED`, `RESULT: PASS`.

### 8.3 Los dos puntos entonces abiertos

1. **Intersecores personalizados (box/curve).** El vocabulario sirve y el enlace pasa, pero la capa de traducción trata box/curve como `Unsupported::not_implemented(Feature::IntersectionFunctionTable)`; solo acepta «cada lector lee esta tabla en la llamada intersect». Expresable es la mitad Metal «los candidatos triángulo se toman tal cual».
2. **Lectura de un slot de tabla visible en un shader de render.** Creación, handle, enlace y envío pasan, pero un shader fragment que lee de verdad la tabla es rechazado: `RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }` / `metal2vulkan-runtime refused it (a render pipeline state with DrawInput { cause: Slot } is not built)`. Sin argumento de tabla: `RENDER_PIPELINE: OK`.

*（Añadido 2026-12-14: este punto está **corregido**, ver 8.15 — la runtime ya no acepta solo `BufferKind::Buffer`. El texto anterior queda como historial.）*

## 8.4–8.16 (continuación)

**8.4 Frontend AIR de intersecores (12-12, `71a19d3`).** Antes, un MSL con función de intersección se atascaba ya en el decodificador AIR (`InvalidInput(InputError { kind: Abi(UnknownKey), at: Metadata { entry: Some("air.intersection") …`). Ahora `air.intersection` se reconoce como `Named::Intersection`, cada entrada da función, tipo de candidato (mediante `air.bounding_box` / `air.triangle` / `air.curve`) y número de argumentos, registrados en `AirAbi::intersection_functions`. Medición: `box_isect.air → DECODE OK: … isect=1, func=Some("box_isect") kind=BoundingBox params=5`; `params=5` coincide exactamente con `origin / direction / min_distance / max_distance / primitive_id`. Eso es «decodificado y registrado», **no «acierta»**: el dispatch de ejecución sigue sin escribirse. Falta: tratar el candidato AABB en `traverse()` y emitir `OpRayQueryGenerateIntersectionKHR(t)`; sintetizar la llamada en la capa canon (`link.rs` ya preparó `Candidate { word, def }` y `LinkedName.handle`, falta generar bloque/llamada/valor de retorno); ruta de búfer de la función de intersección.

**8.5 Decodificación de firma (`6ebc59b`).** `abi::IntersectionFunction::layout()` deduce de tipo y número de argumentos un `Vec<IntersectionParam>` y un `IntersectionResult { accept, distance }`; Triangle/Curve y menos de cinco argumentos → `None` (rechazo mantenido). Corrección: el builder SPIR-V **sí sabe** compilar una segunda función (`kept_routine` `module.rs:984`, `param` `function.rs:339`, `call` `memory.rs:191`); lo abierto es compilar el cuerpo del intersecor mismo — `emit_module` toma solo el punto de entrada, `EmitCx::for_new_function` es un wrapper del mismo cuerpo, y `Entry` canoniza una sola función.

**8.6 Leer la firma de verdad desde AIR y dejar pasar `Stage::Intersection` (12-12).** Los cinco IDs de argumento y los campos de resultado están en los hijos del nodo `!air.intersection` (resultados primero, luego `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id` con `air.arg_type_name`, `air.arg_unused`), **no** en los atributos de argumento de función (medido `attrs=[]`). `intersection_signature()` los lee; `layout()` solo devuelve `Some` si los cinco IDs son exactamente los de Apple en orden; reordenación, ID faltante, etiqueta faltante → `None`. Medido `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, tres pruebas unitarias nuevas. `Stage::Intersection` ya está en el ABI en dos sitios (`stage_bit` → 0, `max_total_threads` → `None`) y se deja pasar en `metal2vulkan` en cinco sitios; `EXIT=0`, 617 passed / 1 failed (fixtures de validación ausentes, caso antiguo).

**8.7 Base del dispatch: la función de intersección pasa a «segunda función compilable del mismo módulo».** canon: `Entry::function_entry(func, ep)` da una vista sobre el mismo conjunto de módulo con `cfg`/`dom` propios (el invariante «el módulo tiene exactamente una función de definición» vale para construir `Entry`, no para las vistas). select: `Plan.intersector: Option<Intersector>` con `select` recursivo (la vista pone `intersector = None`, sin recursión infinita). emit: `emit_intersection_function()` declara y compila el segundo cuerpo antes de la función de entrada, el `FuncId` va a `EmitCx::intersector`. `EXIT=0`, 617 passed / 1 failed; comportamiento en ejecución sin cambios (sigue `refuse(Feature::IntersectionFunctionTable)`). Faltan: emitir la firma como argumentos de valor; llamar en la rama AABB (`PrimitiveIndexKHR(query, Candidate)` como `primitive_id`, `origin/direction/tmin/tmax` de la query, `GenerateIntersection(distance)` si `accept`); levantar el rechazo `mod.rs:1265`. Aclarado: el ID primitivo de un candidato AABB es legal (`OpRayQueryGetIntersectionPrimitiveIndexKHR` solo exige `ProceedKHR` = true, no tipo triángulo).

**8.8 Los tres puntos resueltos (12-12).** Firma real con cinco `OpFunctionParameter` y `{ bool accept, float distance }`; llamada en la rama AABB con `composite_extract`; rechazo retirado. Además una **compuerta de llamada**: `Intersector.word` y `EmitCx::intersector_word`; la rama AABB lee `InstanceShaderBindingTableRecordOffset` del candidato y solo llama si coincide — tabla vacía o no enlazada, entrada vacía, reserva triángulo opaco (1) o palabra ajena no llaman. Nueva cara SPIR-V: `OpRayQueryGenerateIntersectionKHR` (4475), `builder::ops::ray::ray_query_generate`. Verificación: `mtv-check.sh` Exit 0; 617 passed / 1 failed (fixtures antiguas); las tres pruebas `engine_intersector` explícitamente omitidas por falta de profiles y **no usadas como prueba**. Falta la sonda real en ejecución (el invitado compila `[[intersection(bounding_box)]]`, enlaza el handle en slot 0, lanza un rayo a una estructura puramente AABB). Mientras la sonda no pase, el punto no se da por «conseguido».

**8.9 Primer punto cerrado: el intersecor box acierta primitivos AABB reales (12-13).** Se retira la afirmación «los AABB no entran en la BVH»: con la capa de validación activa faltaba `VK_KHR_deferred_host_operations` (VUID 01387); después las estructuras AABB se construyen y se recorren (`OUT_CANDIDATE_TYPE=1.0`). Dos causas en la ruta de candidatos: se usaba `OpRayQueryConfirmIntersectionKHR` para candidato AABB (legal solo para triángulos; AABB exige `GenerateIntersection(distance)`), ahora `traverse()` ramifica por tipo; y la geometría era `OPAQUE`, así que los aciertos de caja nunca llegaban al shader — ahora no opaca, los aciertos van al intersecor, `SkipAABBs` sigue `geometry_cull`. Mezclar caja y triángulo en una BLAS es ilegal (`VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792`).

Medición (exe 256.324.608 B, bundle 2.491.488 B, sin `REIMS_AABB_*`): `-DSIDED=1` → `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`; `-DSIDED=0` → `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`; regresión `tri.m` → `D=2.0000 prim=0.0 kind=1.0 geom=0.0`. La distancia `1.000000` es la constante escrita en el intersecor (la cara de la caja estaría en 2.0/3.0), así que solo puede venir de su valor de retorno; `OUT_CANDIDATE_TYPE=2.0` es `bounding_box` de Metal. Quedan: modelo de firma Triangle/Curve, ruta de búfer, `supportsRaytracingFromRender`, nivel de objeto.

**8.10 Segundo punto cerrado: ruta de búfer del intersecor (12-13).** Cadena: invitado `setBuffer:offset:atIndex:` → `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (n.º 578; 772 lo rechaza la compuerta del kext, hacen falta 513..751) → kext → host `function_table_set_buffer` → slot sintético 30 (`INTERSECTOR_ARGUMENT_SLOT_BASE`, descendente, debe ser `< BUFFER_SLOTS = 31`) → enlace en el dispatch → el shader lee `scale[0]`. Tres bloqueos reales: colocación del push (el plan del intersecor pasa por `Stage::Intersection`, `push::window` devuelve `(0,0)` → recursión en su propia dirección de bloque de argumentos; colocación fusionada + filtro `ArgumentTableAddress`), la runtime rechaza la colocación `Stage::Intersection` (`pipeline.rs`, ahora aceptada), el objeto tabla no guarda el argument buffer (`argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>`, enlace en los dos brazos `SetVisibleFunctionTable`).

Medición (`boxbuf.m`, exe 257.727.488 B): `OUT_DISTANCE: 3.000000` (constante de la tabla enlazada; la cara de la caja sería 1.0/2.0), `OUT_PRIMITIVE_ID: 0.0`, `OUT_TYPE: 2.0`, `OUT_ENCODER_SCALE: 7.0`, `INTERSECTOR_BUFFER_READ: OK`, `RESULT: PASS`. Límite: solo índice 0 (`checked_sub` salta >0), y `[[buffer(30)]]` en el shader colisiona sin detección.

**8.11 Tercer punto cerrado: intersecor de triángulo (12-13).** Firma oficial: `bool f(uint primitive_id, uint geometry_id, float2 barycentric, device X *bufs)`, retorno `bool`, **sin distancia** (la lleva la query); `geometry_id` opcional (medido `params=3, roles=[PrimitiveId, Barycentric]`); `opaque=YES` salta el intersecor (doc de Apple, WWDC20 10012, WWDC21 10149). ABI: `IntersectionParam::GeometryId` y `Barycentric`; `layout()` Triangle exige una **subsecuencia** estrictamente creciente de `[PrimitiveId, GeometryId, Barycentric]`, `params >= len`, `accept=true && distance=false`, si no `None`. El primer intento «prefijo estricto» falló en la máquina (`layout=false`, `INTERSECTOR_RAN: FAIL`, `OUT_ISECT_COUNT: 0`, pero `TRIANGLE_HIT: OK`); la traza `RT isect plan:` mostró los roles reales y la subsecuencia desbloqueó. Emisión genérica sobre `i.ep.params`; `traverse` ramifica por tipo y solo llama para candidato triángulo con `PrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics`. Dos muros más: `select_param` ignoraba `ParamRole::IntersectionArgument` (`Invariant: an acceleration structure without its role`), y `triangles()` era `OPAQUE` (`OUT_ISECT_COUNT: 0.0`) — ahora no opaca.

Medición (`triisect.m`, exe 257.674.240 B, bundle 2.491.536 B): `OUT_DISTANCE: 2.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_TYPE: 1.0`, `OUT_BARY_X/Y: 0.250000`, `OUT_ISECT_COUNT: 2.0`, `OUT_REJECT_DISTANCE: 0.000000`, `REJECT_TYPE: 0.0`; siete aserciones OK, `RESULT: PASS`. Log del host: `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `chosen=true` → `RT isect: merged=Some(f4)` → `emitted` → `RT traverse: call=true table=true`. Quedan: `IntersectionKind::Curve`, `supportsRaytracingFromRender`, nivel de objeto.

**8.12 Cuarto punto cerrado: rayos dentro del pipeline de render (12-13).** Sonda `fragrt.m` (triángulo a pantalla completa, 1×1 píxel, `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` lanza un rayo y escribe la distancia): ya pasaba con el **exe antiguo con la bandera 0** (`PIXEL: R=1 G=255 B=0 A=255`, `FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED OK`) — la cadena nunca bloqueó, solo la respuesta. Luego cambió la respuesta: `answers.rs` `supports_raytracing_from_render = Some(facts.raytracing)` con prueba unitaria, `device_info.rs::lane()` lo saca de la lista forzada. Medición (exe 257.691.648 B): `SUPPORTS_RAYTRACING_FROM_RENDER: 1`, `PIXEL R=1 G=255`, `RESULT: PASS`. De paso se corrigió una regresión real: el punto de llamada en `traverse` añadía **siempre** el fat pointer de slot de argumentos, impidiendo compilar el intersecor box de cinco argumentos (`Internal(Build)`); ahora vía `EmitCx::intersector_own`. Las cuatro sondas (boxone dos variantes, boxbuf, triisect, fragrt) pasan. Quedan: nivel de objeto, cuatro banderas cerradas, sin sonda de intersecor en fragmento.

**8.13 Quinto punto cerrado: primitivos curve e intersecor curve (12-13).** Dos huecos independientes: geometría e intersecor. Firma: `accept_intersection` sin distancia, más `curve_parameter`; `intersection_type::curve` = **3**. Invitado: SDK demasiado antiguo — descriptor vía `NSClassFromString` + KVC, el codificador reconoce curves vía `respondsToSelector:@selector(controlPointBuffer)`; nuevo comando `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7×u64 + 11×u32 + reservado, 112 bytes, si no E0277 por padding); `rgfxASTriangles` suma `segmentCount * 256` (si no, solo 4096 B, visible como `CURVE sizes=4198400`). Host: `rt_platform/curve.rs` (`SAMPLES=9`, `SIDES=6`, 96 triángulos por segmento, Linear/Bezier(3,4)/CatmullRom(4)/B-Spline(3,4), radio con la misma función base, tangente numérica, marco ortogonal, salida en triangle soup). Fallo real: la primera versión emitía 54 vértices por anillo declarando 288 → solo servían los 54 primeros (`OUT_HIT=0`); triangle soup → `OUT_DIST=1.7500`. Intersecor: `IntersectionParam::CurveParameter`, `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, `air.curve_parameter` reconocido; `curve_candidate()` calcula `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8`; dos sitios upstream con rechazo explícito de curves (`mod.rs` `if t.curve_data { return Err(...) }` y `canon/intersector.rs::plan` filtro `BoundingBox | Triangle`, si no `chosen=false`). Dos fallos reales: `committed()` devolvía siempre tipo 3 para curve incluso sin acierto (ahora solo con commit real), y el ID primitivo era el número de triángulo Vulkan (47) en vez del segmento (ahora división por 96); además el candidato se leía con `true` (sentido commit), así que `curve_parameter` valía siempre 0.

Medición (exe 257.728.512 B, bundle 2.495.872 B). `curvebuild.m`: `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`; log del host `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m`: `OUT_DISTANCE 1.750000`, `OUT_PRIMITIVE_ID 0.0`, `OUT_TYPE 3.0`, `OUT_CURVE_PARAM 0.500000`, `OUT_REJECT_DISTANCE 0.0`, `OUT_REJECT_TYPE 0.0`, `OUT_ISECT_SEGMENT 0.0`, `OUT_ISECT_COUNT 3.0`, `OUT_ISECT_PARAM 0.500000`, ocho aserciones OK, `RESULT: PASS`. Regresión completa con el mismo exe: las seis sondas PASS. Postura: distancias y segmentos son **precisión de teselación** (9×6, tubos lineales), no valores analíticos exactos; `type` = 3 solo vale porque el invitado pone una geometría curve por BLAS; `curveType=Flat`, extremos y mapeo multi-geometría siguen abiertos.

**8.14 Sexto punto cerrado: semántica de tabla a nivel de objeto (12-13).** Metal suma offsets de instancia y geometría (Apple `intersectionFunctionTableOffset`); Vulkan devuelve solo la mitad de instancia vía `InstanceShaderBindingTableRecordOffset` (sin efecto funcional para ray queries) — **la mitad de geometría la debe sumar la capa de traducción**. Host: `AccelerationStructure.table_offset` (`AtomicU32`), `build_triangles`/`build_aabbs` con offset de geometría, `build_instances` con `tables: &[u32]` y `table = instance_offset + geometry_table`, límite `0x00ff_ffff` o rechazo, `Packed24_8::new(table, flags)`; tres capas de trait y el cable transmitido (tri 80 B, box 40→48 B, curve 13→14 u32), `PendingBuild.table_offset`, `geometry_tables: Mutex<HashMap<u64,u32>>`. Invitado: `intersectionFunctionTableOffset` en tres sitios, curve protegido por `respondsToSelector`.

Semántica de objeto: la rama de triángulo en `traverse()` llamaba **siempre** a `fb.call`, mientras `intersector_bound()` (líneas 476–505) existía y **nunca se llamaba** — una tabla vacía llamaba igual. Ahora `reached = triangle && intersector_bound(...)`; sin tabla se mantiene el comportamiento anterior (no hay entrada que examinar).

Medición (`insttable.m`, un dispatch por traza): `RT inst record: instance=1 geometry=0 entry=1`, `instance=0 geometry=1 entry=1`, `instance=0 geometry=0 entry=0`; `A_INSTANCE_OFFSET: distance 2.000000 calls 1.0`, `B_GEOMETRY_OFFSET: 2.000000 calls 1.0`, `C_NO_OFFSET: -1.000000 calls 0.0`, `RESULT: PASS`. C muestra que una entrada vacía ya no llama ni produce candidato. Regresión completa PASS.

**Error de apreciación retirado (sin escapatoria):** la frase anterior «solo el primer sitio intersect de una invocación llama al intersecor» es **falsa**. Medido con `k_two` / `k_miss_hit`: `MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0`, `TWO_SITES_SAME_TABLE: 0.0 / 2.0`, `TWO_SITES: first 2.00/0.0 second 2.00/2.0`, `TWO_SITES_SWAPPED` sigue el orden de enlace. Los sitios posteriores no se suprimen. El problema real es el slot de argument buffer: un solo slot sintético por dispatch (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, `< BUFFER_SLOTS = 31`), varias tablas enlazadas se pisan — **límite de diseño del slot único**, no «no se llama». Resolverlo exigiría «30 + k» con bifurcación por ID de tabla, un `BUFFER_SLOTS` mayor y el ID en el setter invitado.

**8.15 Segundo punto cerrado: lectura de tablas visibles en la etapa de render (12-13).** Causa: `render.rs` solo aceptaba `buffer.kind == BufferKind::Buffer`, así que las tablas visibles y de intersección («búfer readonly de vocabulario u32») caían y el pipeline era rechazado con `DrawInput { cause: Slot }`. Corrección: quitar el `if`, aceptar los tres `BufferKind` como búferes readonly en el descriptor. Sonda `fragtable` (`visible_function_table<int(int)> ft [[buffer(0)]]`, `is_null_visible_function_table`): `RENDER_PIPELINE: OK`, `TABLE: OK`, `COMMIT: COMPLETED`, `PIXEL R=255 G=0 B=0`, `TABLE_READ: OK`. `insttable` en el mismo arranque sin regresión (`A` 2.0/1, `B` 2.0/1, `C` -1/0).

**8.16 Octavo punto: varias tablas con sus propios argumentos de intersecor en un dispatch (frontera de arquitectura, 12-13).** Metal enlaza argumentos al objeto tabla, así que el momento de la llamada decide qué datos se leen. Esta capa no puede hacer esa mitad. Siete intentos: (1) tirar el slot por ambos lados → `calls 0`; (2) el host enlaza 29 → `DEVICE_LOST at vkQueueSubmit2`; (3) instrumentación → `table_slot=Some(3) slot=27` pero ningún `RT table bind`; (4) offsets de 16 bytes → A/B `calls` 1→0, C 0; (5) búfer de empaquetado (scratch host, paso 4096) → `calls 0`, el intersecor escribe en el scratch y no ve la reescritura del `ctl` invitado; (6) ocho slots sintéticos → pipeline en pie pero `BLAS_BUILD_0/1 FAILED`, `device … was lost at vkWaitSemaphores`, porque `memory/plan.rs` solo coloca argumentos **referenciados**; (7) tabla de ocho elementos → rechazo en `cause: ArgumentTable`, `location: Function { func: "tri_isect", block: 0, inst: 0 }`, porque la planificación exige «argumento = raíz de 8 elementos» y `lower/access/buffer_table.rs::table_operand` solo permite acceso por índice.

Conclusión: el modelo «un argumento ↔ un slot, solo argumentos referenciados» con `count != 1` → `AccessCause::BufferArray` es la frontera. Dos direcciones limpias a largo plazo: ① `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer`, pero cambia todos los punteros de «slot+offset» a direcciones host de 64 bits, con efecto en visitas, atómicas, copias, replay de ICB y los seis puntos conseguidos); ② zona de fusión del lado host con sincronización copy-in/copy-out.
