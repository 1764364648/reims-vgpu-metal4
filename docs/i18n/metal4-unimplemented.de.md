# Metal-4-Stubs: was wir wirklich gebaut haben, was noch leer ist und warum

<!-- de edition · 1:1 mit der chinesischen Hauptfassung · Gliederung, Tabellen und Messausgaben wortgleich erhalten -->

Diese Datei beantwortet drei Fragen: Welche `MTL4`-Klassen im Gast-Bundle sind echte Implementierungen? Welche Einstiegspunkte werden abgelehnt? Welche werden angenommen, ohne die Arbeit zu tun? Und woran hängt jeder einzelne? Alle Aussagen sind am Code belegt: `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`.

## 1. Die sechs wirklich implementierten Klassen

Alle sind auf demselben klassischen Wire-Protokoll aufgebaut:

| Klasse | Protokoll | Was sie tut | Bekannte Grenze |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | reines Token: `allocatedSize` = 0, `reset` tut nichts | kein Per-Allocator-Rückgewinnungspfad im Wire |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | nimmt pro `beginCommandBuffer…` einen `MTLCommandBuffer` von der einzigen klassischen Queue; `renderCommandEncoderWithDescriptor:` und `computeCommandEncoder` erzeugen echte Encoder; `endCommandBuffer` bucht; `rgfxSubmit` committet; Debug-Gruppen werden durchgereicht | keine GPU-seitige Abhängigkeitsauflösung; Aufzeichnungsreihenfolge = Einreichungsreihenfolge |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` gibt einzeln an `rgfxSubmit`; `signalEvent:value:` / `waitForEvent:value:` über einen klassischen Buffer mit genau dieser Operation | kein Drawable, kein sparses Mapping |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | zeichnet pro Slot vier Namen auf: GPU-Adresse des Buffers, Ressourcen-ID, Textur-ID, Sampler-ID; **seit 12-14 auch `attributeStride`** (`_bufferStrides`, der Render-Encoder sendet wirklich `setVertexBuffer:offset:attributeStride:atIndex:`) | die Tabelle bindet nicht selbst; Bindung geschieht in `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | Pipeline, `setArgumentTable:` (Auflösung und Bindung pro Slot), Threadgroup-Speicher, `dispatchThreadgroups:`/`dispatchThreads:` (Threads→Gruppen), indirekter Dispatch über GPU-Adresse, `endEncoding` | `setImageblockWidth:height:` ist leer; `dispatchThreadsWithIndirectBuffer:` kodiert nicht |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | kopiert den `MTL4RenderPassDescriptor` vollständig in einen klassischen Pass, teilt `setArgumentTable:atStages:` in Vertex/Fragment/Tile auf, `endEncoding` | alle übrigen Selektoren gehen per `forwardingTargetForSelector:` an den klassischen Encoder |

Häufiges Missverständnis: Der Kopfkommentar (ca. Zeile 471–485) sagt noch, die Metal-4-Encoder seien „hier noch nicht vorhanden" und beide Einstiegspunkte gäben nil zurück — **dieser Kommentar ist veraltet**. Beide liefern heute echte Encoder. Zwei private Selektoren sind ebenfalls verdrahtet: `newCommandQueue4` und `newDevicePoolAliasedCommandAllocator`.

## 2. Einstiegspunkte, die direkt ablehnen

> **Prüfung vom 2026-12-14 (Gast `~/r/guest/bundle/src`, 223 Dateien, Stand 12-14)**: Die acht Punkte dieses Abschnitts sind keine Ablehnungen mehr. Die Wire-Paket-Fassung enthält Implementierungsklassen und -körper; unten steht je Punkt „**in 12-14 implementiert**" mit Datei und Zeile. Das Repo-`overlay/guest/bundle/src` ist der 18-Dateien-Schnappschuss vom 12-08 und bleibt bei der Ablehnungsfassung — das war die Ursache des früheren Fehlers, keine Regression. „Implementiert" heißt bei den Zählerklassen: Objekt und Speicher existieren, Werte werden mit `MTLCounterErrorValue` (0xFF…) bzw. 0 gefüllt — kein nil, aber auch keine echten GPU-Zähler.

### Compiler und Pipeline-Daten

| Einstiegspunkt | Rückgabe | Grund |
| --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **in 12-14 implementiert**: `RgfxMTL4Compiler` (nicht nil), keine Fehler | `Unsupported.mm:262` liefert `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`; `@implementation` ab Zeile 1589, `RgfxMTL4CompilerTask` ab 1904; `newLibraryWithDescriptor` reicht wirklich an `newLibraryWithSource:` weiter. `pipelineDataSetSerializer` bleibt nil, `newDynamicLibrary:` auf dem Compiler meldet „Dynamic libraries have no creator on this device" |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1, „Device does not support Metal 4." |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | keine Wire-Entsprechung |
| `newPipelineLibraryWithFilePath:error:` | nil | Apples privates Dateiformat |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 → `MTLBinaryArchiveDomain` 2; sonst unsupported. **Die klassische `MTLBinaryArchive`-Kette lebt**: `Pipelines.mm:1218`, `RgfxBinaryArchive.mm:666` ff. mit vollständigem add (compute/render/tile/mesh, function, library) und `serializeToURL:error:` samt Atomschreiben |

### Zähler und Zeitstempel

| Einstiegspunkt | Rückgabe | Grund |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **in 12-14 implementiert**: `RgfxCounterHeap` (nil nur bei descriptor nil oder `count==0`) | `RgfxCounterHeap.mm`: `count * 8B` Shared-Buffer, Startwert 0, `resolveCounterRange:` / `invalidateCounterRange:` echt |
| `newCounterSampleBufferWithDescriptor:error:` | **implementiert**: `RgfxCounterSampleBuffer` | `Resources.mm:640`, stride aus `counterSet` (leere Menge = 1), Shared `MTLBuffer`, `memset(0xFF)` — alle Samples lesen `MTLCounterErrorValue` |
| `resolveCounters:withRange:` | **echtes Resolve**, delegiert an `resolveCounterRange:` (`Resources.mm:663`) | frühere „nil"-Angabe falsch |
| `writeTimestampIntoHeap:atIndex:` | **schreibt still und ohne Log** | `Unsupported.mm:674`, leerer Körper, Kommentar: Lane trägt keine Zeitstempelabfrage, Eintrag bleibt 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **echt implementiert**: GPU-Adresse über `RgfxAddressIndex` auf einen Buffer auflösen, klassischen Copy senden (`Unsupported.mm:682`) | frühere „unsupported"-Angabe falsch |

### Raytracing: Erzeugen, Binden, Bauen, Instanzen, Heap, kompakte Größe, Blit→Build im selben Buffer — alles läuft

Diese Aussage muss getrennt werden: Host-Seite war längst fertig, Gast-Objektklasse, Erzeugungs-Einstiegspunkte und Build-Encoder sind implementiert und haben auf einem echten macOS-Gast getroffen (`HIT_DISTANCE: 1.000`). **Der frühere Satz „der Build-Encoder gibt weiter nil zurück" ist veraltet**; maßgeblich sind dieser Abschnitt und der Abschnitt „Implementierungsstand" am Ende.

Die Host-Seite (alles von uns ergänzt, im Upstream nicht vorhanden):

| Ebene | Was getan wurde | Nachweis |
| --- | --- | --- |
| Vulkan-Backend | `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` neu: 67.447 Bytes, 1.342 Zeilen — `make`, `build_triangles`, `build_instances`, `copy_to` (inkl. compact), `sizes_for_triangles`, `gpu_address`, `destroy`, am Ende `VkAccelerationStructureKHR` | Upstream-`rt_platform/` hat 7 Dateien, acceleration.rs **fehlt** |
| Plattformobjekt | `core/platform/device.rs`: drei Lücken (`new_acceleration_structure`, build, copy); `rt_platform.rs`: `pub mod acceleration` | im Upstream nicht vorhanden |
| Wire-Protokoll | vier Kommandos: `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222) | Upstream-`wire.rs` erwähnt `ACCELERATION_STRUCTURE` genau einmal, null Kommandos |
| Host-Decoder | vier Zweige in `graphics/decode/mod.rs`: CREATE (5445), BUILD (5462), COPY (5521), BUILD_INSTANCES (5539) | Upstream: keine |
| Gast-Bindung | `setAccelerationStructure:atBufferIndex:` (compute, op 8224) und fünf Render-Stufen (op 4191) von leer auf echte Kodierung | Upstream: `if (as != nil) RGFX_UNSUPPORTED("ray tracing")` |
| C-Header | `include/reims_graphics_wire.h` synchron | — |

**Am 2026-12-12 ergänzt und im echten Gast kompiliert:**

| Ebene | Was | Datei |
| --- | --- | --- |
| Gast-Objektklasse | `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`; `size` aus Erzeugung, `gpuAddress` 0, `allocatedSize` = size, Private, Tracked, DefaultCache; `dealloc` über `rgfxRetireThen:` | `RgfxAccelerationStructure.h/.mm` (neu) |
| Erzeugung | vier echte Einstiegspunkte (`WithSize:`, `WithSize:resourceIndex:`, `WithDescriptor:`, `WithSize:withDescriptor:`), Level aus `descriptor.type` (Default bottom=1); die zwei `…WithBuffer:offset:`-Varianten im Repo-Schnappschuss nil — **die Wire-Paket-Fassung hat beide**, gemessen `OVER_BUFFER_BUILD_STATUS: 4`, `OVER_BUFFER_HIT: 1.000` | `RgfxMetalDevice+AccelerationStructure.mm` (neu) |
| Wire | `RgfxSerializer::createAccelerationStructure(size, ty)` mit `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` | `RgfxSerializer.hpp/.cpp` |
| Größenabfrage | 160 B/Tri + 4096 B Startseite, Scratch 224 B/Tri, auf 4 KiB aufgerundet; Heap dieselbe Rechnung, Ausrichtung 4096 — bewusst großzügig | `RgfxMetalDevice+Queries.mm` |
| Ableitungstabelle | sechs Erzeugungsselektoren und `accelerationStructureSizesWithDescriptor:` aus der Ablehnung entfernt, nur `newIntersectionFunctionTableWithDescriptor:` bleibt | `RgfxMetalDevice+Unsupported.mm` |

**Kompiliernachweis** (nicht nur Dateien geändert): `make bundle` im Gast, Exit 0, `grep -c "error:"` = 0, Ausgabe 2.350.536 Bytes; `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20.584 B) und `RgfxMetalDevice+AccelerationStructure.o` (5.616 B) vorhanden; `nm -gU` zeigt die Klasse und `__ZN14RgfxSerializer27createAccelerationStructureEyj`; der einzige Fehler der ersten Runde war ein fehlender `#include` von `RgfxLogOnce.hpp`.

**Laufzeitnachweis** (echter Rechner, neuer Treiber im System-Ladepfad):

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
```

Drei Schlüsse: Erzeugung landet wirklich (der Gast gibt nur nil zurück, wenn der Host ablehnt oder der Status nicht OK ist); 167.936 / 229.376 Bytes passen zu 160 B und 224 B plus Seitengröße; der Encoder-Selektor existierte, lieferte damals aber nil.

In dieser Runde gefundene und behobene Fehler: (1) Größe las nur `triangleCount` des Descriptors und übersah `geometryDescriptors` → 1000 Dreiecke bekamen 4096 Bytes; (2) `accelerationStructureCommandEncoder` fehlte und löste `unrecognized selector` aus — zuerst nil, dann **echter Encoder** `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` 1869–2118, 250 Zeilen) mit `buildAccelerationStructure:descriptor:scratchBuffer:` / `copyAccelerationStructure:toAccelerationStructure:` / zwei `refit…` (vollständiger Neubau) / `copyAndCompact…` (Copy); auf dem echten Rechner `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`.

**Noch offen:**

| Lücke | Stand | Blockade |
| --- | --- | --- |
| BUILD/COPY als Kommandofluss | Gast nutzt weiterhin Sofortnachricht über den Steuerring (`RgfxSerializer.cpp:1110`, `wire.rs` hat keine `RGFX_OP_*ACCEL*`). **Am 12-12 hostseitig durch verzögertes Flush semantisch gleichgezogen** (Flush nach `finish_command_buffer`, Vertexe aus der geräteseitigen Kopie): `-1.000` → `1.000` | Semantik äquivalent, eine Einreichung mehr; echte Ordnungstreue braucht eine Op-Familie im Protokoll |
| Schnittstellentabelle | **am 12-12 ergänzt**: Erzeugung auf Pipeline-Ebene (1 compute + 5 render, alle Stufen), `RgfxIntersectionFunctionTable`, Opaque-Triangle-Einträge, Bindung in fünf Render-Stufen und Compute-Encoder, Probe `RESULT: PASS` | offen bleiben benutzerdefinierte Intersectoren (Box/Curve) und das Lesen der Tabelle im Render-Shader (Kapitel 8) |
| AS auf dem Heap | Schnappschuss lehnt an 5 Stellen ab (679/685/692/699/707); **Wire-Paket implementiert**: `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | Schnappschuss hinkt dem Paket hinterher |
| Instanz-Build im Gast | Schnappschuss liest nur `geometryDescriptors.firstObject` und kehrt bei Instanz-Descriptor sofort zurück; **Paket implementiert**: `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | dito; der neu ergänzte Instanz-Zweig im Overlay ist ungeprüfter Versuchscode |
| AS auf eigenem App-Buffer | Schnappschuss nil (Zeile 73/79); **Paket implementiert**: Selektor vorhanden, `NON_NIL`, `HIT 1.000` | dito |
| Kompakte Größe zurückschreiben | Schnappschuss `RGFX_UNSUPPORTED`; **Paket implementiert**: `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | dito |

**Warum der Encoder läuft, die Semantik aber noch nicht streng ist:** CREATE/BUILD/COPY/BUILD_INSTANCES sind Sofortnachrichten auf dem Steuerring, klassische Blits/Compute laufen als Operationen in GPU-Reihenfolge. Diese Verschiebung wurde am 12-12 hostseitig geschlossen (Build wird als `PendingBuild` zurückgestellt und nach `finish_command_buffer` geflusht, Vertexe bevorzugt aus der geräteseitigen Kopie). Ergebnis: `mtas_stream` / `stream2` / `stream3` von `-1.000` auf `1.000`, `query` / `inst` ohne Regression.

Ein Satz zum Stand: **Erzeugen, Binden, Dreiecksbau, Strahlabfrage, Instanzbau, Erzeugung auf dem Heap, Erzeugung auf eigenem Buffer, Zurückschreiben der kompakten Größe und Blit→Build im selben Buffer laufen mit dem Wire-Treiberpaket; auf dem echten Rechner `HIT_DISTANCE: 1.000` (auch über eine TLAS). Die einzige echte verbleibende Lücke ist die Schnittstellentabelle.**

### Funktionszeiger

- `functionHandleWithBinaryFunction:` → nil. Das Wire-Kommando (0x236) existiert, aber das `MTL4BinaryFunction`-Objekt fehlt: ohne Kompilierung und Serialisierung gibt es keinen Handle.

### Dynamische Bibliotheken: zwei echt, vier abgelehnt

| Einstiegspunkt | Stand | Beleg |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **echt**, verlangt `MTLLibraryTypeDynamic`, geht über `RgfxDynamicLibrary` + `createDynamicLibrary`; nichts anderes → `MTLBinaryArchiveDomain` 5 | `Pipelines.mm:680`, `RgfxSerializer.cpp:1530`, `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **echt**, liest die `.metallib` und meldet Fehler wie der x86-Mac | `Pipelines.mm:725` ff. |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | nil, `MTLDynamicLibraryErrorUnsupported` | `Unsupported.mm:303–334` |

Zusätzlich muss das Host-Merkmal `RGFX_FEATURE_DYNAMIC_LIBRARIES` gesetzt sein, sonst `setCarriesDynamicLibraries(false)` und auch die zwei echten melden unsupported (`RgfxMetalDevice.mm:1356`).

### Argument-Layout-Objekte

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Argumente laufen über den Host nach Descriptor-Layout (`RgfxArgumentEncoder`); Apples Layout-Objektmodell wird nie benutzt, ein Gast-Layout hätte im Wire keinen Sinn.

### Ressourcen, sparse und Sonstiges

| Einstiegspunkt | Rückgabe | Grund |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (zwei Varianten) | nil + `MTLTensorDomain`/`InternalError` | kein Tensor-Kommando, kein Backend |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | kein Sparse-Heap |
| `newSharedTextureWithHandle:withResourceIndex:` | **in 12-14 implementiert**: leitet an die Variante ohne Index weiter (`Resources.mm:354/378`) | frühere „nil"-Angabe falsch |
| `newTextureViewPoolWithDescriptor:error:` | **implementiert**: `RgfxTextureViewPool` (Einstieg `Unsupported.mm:299`, `@implementation` 1440): `resourceViewCount` Slots, `setTextureView:atIndex:` erzeugt echte Views, `rgfxStore:atIndex:` registriert sie für die Argumentauflösung und liefert `gpuResourceID` | frühere „nicht im Wire"-Angabe falsch |
| `newLateEvalEvent`, `newPerformanceStateAssertion:error:`, `newProfileWithExecutionSize:` | nil | kein Konzept im Wire |
| `newRenderPipelineStateWithTileDescriptor:…` (sync/async) | Fehler-Callback | kein Tile-Pipeline-Aufbau |
| `newLogStateWithDescriptor:error:` | `MTLLogStateErrorDomain`/`Invalid` | kein Shader-Log-State |
| `machineLearningCommandEncoder` | nil | null `MACHINE_LEARNING`-Kommandos |
| `signalDrawable:` / `waitForDrawable:` | unsupported-Log | Darstellung läuft über klassische Drawables |
| `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | unsupported-Log | kein Sparse-Paging-Kommando |

## 3. Angenommen, aber degradiert — und zwei fälschlich als No-op markierte Implementierungen

| Einstiegspunkt | Tatsächlich |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **seit 12-14 geht der Stride nicht verloren**: `_bufferStrides` (`Unsupported.mm:987–995`), gesendet in `:1364` |
| `renderCommandEncoderWithDescriptor:options:` | Encoder wird echt erzeugt, `options` verworfen — kein paralleles/unterbrechbares Encoding (`Unsupported.mm:550`) |
| `useResidencySet:` / `useResidencySets:count:` / add/remove residency | **echt verfolgt**: `RgfxResidencySet` (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1`, NSCountedSet, IOSurface-Benennung bei Einreichung; kein Wire-Kommando, weil der Host die Allokation ohnehin von Erzeugung bis Freigabe resident hält |

**Korrigierte Fehleinschätzung:** `setImageblockWidth:height:` verhält sich in drei Klassen unterschiedlich: `RgfxComputeCommandEncoder` kodiert **echt** (`RgfxCommandObjects.mm:6144` → `computeSetImageblockWidth` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → Vulkan `e.set_imageblock_size`, `rt_platform/compute.rs:363`); `RgfxIndirectComputeCommand` ebenfalls echt (`RgfxIndirectCommandBuffer.mm:1120`); `RgfxMTL4ComputeEncoder` bleibt leer (`Unsupported.mm:1152`). Die Tabelle in Kapitel 1 hat also recht; der frühere Satz „das ist doch implementiert" war selbst der Fehler. `pushDebugGroup:`/`popDebugGroup:` gehen wirklich durch.

## 4. Fünf Wurzeln

1. **Kein passendes Paket im Wire.** Zähler, ML, Drawable, Tensor, Pipeline-Sets, View-Pools: in `wire.rs` kein Kommandoname. Eine Op zu ergänzen heißt Gast-Encoder, Host-Decoder, Vulkan-Backend und C-Header gleichzeitig zu ändern.
2. **Kein Backend auf der Host-Seite.** Tile-Pipelines, Sparse-Heaps, ML-Inferenz haben keine fertige Implementierung.
3. **Einige Metal-4-Semantiken wachsen auf Apples privaten Objekten.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, Layout-Objekte: ihr Verhalten steckt im Apple-Treiber; ein Äquivalent braucht neue Kommandos oder Kenntnis des Binärformats.
4. **Struktureller Konflikt mit dem klassischen Protokoll.** Metal 4 ist „Tabelle bindet, Threads planen, Queue reicht ein", klassisch „Slot bindet, Gruppen planen, eine Queue". Was passt, ist angepasst (Tabelle→Slot, Threads→Gruppe, commit→klassisch); was nicht passt (indirekte threads-per-grid, parallele Render-Optionen), wird nicht kodiert und nicht vorgetäuscht.
5. **Manches hing nur am letzten Glied.** Raytracing gehörte dazu; am 12-12 wurden zwei Glieder gelöst, ein Glied bleibt (Schnittstellentabelle) plus die Optimierung BUILD in den Kommandofluss zu holen.

## 5. Was fehlt, um weiterzukommen

| Fähigkeit | Wo ansetzen | Schwierigkeit |
| --- | --- | --- |
| Metal-4-Raytracing | Build-Encoder nutzbar; Paket kann Instanzen, Heap, eigenen Buffer, kompakte Größe. Offen: ① BUILD/COPY als Kommandofluss-Ops; ② Schnittstellentabelle (Host braucht erst aufrufbare Tabelle + SBT-Mapping) | Zeitpunkt: Blit vor Build im selben Buffer → am Ende Kommandofluss (heute äquivalent via verzögertem Flush); Tabelle braucht binary function/function handle |
| Compiler / Pipeline-Sets | neue Ops: Descriptor → Binär, Set-Serialisierung | zweite Kompilierkette neben der klassischen |
| Zähler/Zeitstempel (`MTL4CounterHeap`) | GPU-Zeitstempel-Op + `vkCmdWriteTimestamp` | Zeitdomänen-Umrechnung, Resolve-Layout |
| ML-Encoder | neue Op-Familie + Backend | völlig leer, keine Basis |
| Sparse/Placement-Sparse | Sparse-Heap + Paging-Kommandos | QEMU-VRAM-Modell muss „nicht gemappte Seiten" ausdrücken |
| Drawable in der Metal-4-Queue | Present-Ops | muss mit dem klassischen Pfad vereinheitlicht werden |

## 6. Selbst nachprüfen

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

Findet man nichts, fehlt die Fähigkeit wirklich im Wire; findet man einen Treffer und wird trotzdem abgelehnt, ist sie „noch nicht verdrahtet" — Tabelle 5 sagt, welche Ebene fehlt.

## Implementierungsstand der Raytracing-Stubs (Stand 2026-12-12)

Alle folgenden Ergebnisse stammen aus echten Läufen im macOS-Gast, nicht aus Kompilierannahmen.

| Element | Stand | Beleg |
| --- | --- | --- |
| vier Erzeugungs-Einstiegspunkte | echte Objekte | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | echter Encoder (vorher nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | sendet wirklich `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` |
| Vertex-Quelle im Host | CPU-Bytes direkt, da der Shared-Buffer kein Gegenstück hat | `HIT_DISTANCE: 1.000` |
| `acceleration_structure<>` im Compute-Kernel | echter Treffer | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:…` | echtes COPY (wire `0x221`) | bestanden |
| `refit` / `copyAndCompact` | Neubau / Copy | semantisch gleich, nicht optimal |

Trefferprobe: Ursprung (0.2,0.2,1.0), Richtung (0,0,-1), Dreieck (0,0,0)-(1,0,0)-(0,1,0) → geometrische Distanz exakt 1.0, gemessen `1.000`.

**Nicht implementiert:** `newIntersectionFunctionTableWithDescriptor:` (am 12-12 ergänzt: gleiches Vokabular wie sichtbare Tabellen, `_pad` = 1 als Art, Opaque-Triangle über Reservierungswort, Bindung über `FUNCTION_TABLE_SET`; Device-Ebene bleibt nil, Pipeline-Ebene sechs Einstiegspunkte bestanden); Blit→Build im selben Buffer (am 12-12 behoben, siehe unten).

### Zweite Messung am 12-12: vier „Lücken" sind implementiert

Mit dem installierten Treiberpaket (2.477.744 B) im Gast:

| Element | Ausgabe | Schluss |
| --- | --- | --- |
| Instanz-(Top-Level-)Build | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | echt |
| AS auf eigenem Buffer | `NON_NIL`, `OVER_BUFFER_BUILD_STATUS: 4`, `OVER_BUFFER_HIT: 1.000` | echt |
| Kompakte Größe | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | echt |
| AS auf dem Heap | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | echt |

Reproduktion (Gast): `mtas_inst.m`, `mtas_gaps.m`, `mtas_gaps2.m`, `mtas_heap.m`, jeweils mit `xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal`.

### Ursprüngliche Lücke: Blit dann Build im selben Buffer (am 12-12 behoben)

Die Ordnung war die Ursache, **nicht** die Herkunft der Vertex-Bytes (Host-A/B mit `REIMS_BUILD_NO_CPU_BYTES` ergab dasselbe). Zwei Fehler gleichzeitig: BUILD lief als Sofortnachricht vor dem Blit; und die CPU-Mapping-Seite wird von der GPU nie zurückgeschrieben, war also voller Nullen. Korrektur in `graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs`: (1) Flush erst nach `finish_command_buffer` des Buffers; (2) Vertexe aus der geräteseitigen Kopie, CPU-Bytes nur wenn das Mapping echte Daten hat; (3) `SHADER_READ` in der Copy-Barriere plus `HOST_WRITE` für den CPU-Pfad.

| Probe | vorher | nachher |
| --- | --- | --- |
| `mtas_stream` | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` / `stream5` | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | keine Regression |

Host-Log: vorher `written=false [0.0 × 9]`, nachher `written=false [0.0,0.0,0.0,1.0,0.0,0.0,0.0,1.0,0.0]`.

### Achtung: Der Quell-Schnappschuss hinkt dem Binärpaket hinterher

`overlay/guest` ist der Stand 12-08; ein Neubau (`make -j6 bundle`) daraus lässt die Messungen regressieren (`HIT_DISTANCE: -1.000`), Neuinstallation des Pakets bringt sofort `1.000` zurück. Also: Fähigkeiten am **Binärpaket** messen, der im Overlay neu ergänzte Instanz-Zweig ist ungeprüfter Versuchscode, und die saubere Lösung ist, die passenden Gast-Quellen des Pakets ins Overlay zu übernehmen statt auf dem alten Schnappschuss zu patchen.

## 7. Stub-Audit (2026-12-12): jeden Stub gegen „läuft er wirklich?" prüfen

Methode: alle `RGFX_UNSUPPORTED` / `return nil;` in `overlay/guest/bundle/src/*.mm` (ca. 270) nach Meldung zu 48 Klassen bündeln und je Klasse gegen `wire.rs`-Kommandos, `decode/`-Zweige, Vulkan-Backend und echte Proben stellen. Vier Ausgänge:

| Klasse | Beispiel | Urteil |
| --- | --- | --- |
| ① wirklich nicht da | Tensor, Metal-4-Counter-Heap, ML-Encoder, sparse/placement-sparse, GPU-Loop/Conditional, Tile-Pipeline, Pipeline-Sets, vier Dynamic-Library-Varianten, depth bounds und color attachment mapping | null Kommandos, kein Backend — Stub richtig |
| ② läuft bereits, nur manche Gast-Einstiegspunkte lehnen noch ab | sichtbare Funktionstabellen: `SUPPORTS_FNPTR: 1`, `FUNCTION_HANDLE_CREATE` (0x236) / `FUNCTION_TABLE_CREATE` (0x237) / `FUNCTION_TABLE_SET` (0x238), Host `decode::function_table`, Vulkan `RtFunctionTable`; die fünf Render-Selektoren leiten seit 8.1 an `newVisibleFunctionTableWithDescriptor:stage:` (`RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308`, 1559) | nicht „fehlt im Host" |
| ③ Schnappschuss hinter dem Paket | Instanz-Build, Heap, eigener Buffer, kompakte Größe | Paket besteht, Schnappschuss stubbt |
| ④ bedingter Stub, keine Lücke | Residency (10, unter `#if RgfxMakesResidencySets`), `kNoMeshes` (27), `function pointers, where the host makes none` | Plattform-/Vorprüfung |

Beim Audit gefundene und behobene **Scheinlücke**: `supportsRaytracing` antwortete immer NO, weil `rt_platform/answers.rs` `Some(false)` festnagelte und `device_info.rs::lane()` es **erneut** auf `Some(false)` zwang. Nur eine Stelle zu ändern wirkt nicht — Host-Log vorher: `REIMS_RT: acceleration_structure_enabled true` und `REIMS_IDENTITY: flags […, 0, 0, 0, 1, …]`; nach Entfernen beider Zwänge `SUPPORTS_RAYTRACING: 1` und `REIMS_IDENTITY: flags […, 0, 1, 1, …]`. `supportsRaytracingFromRender` blieb damals false und wurde am 12-13 nach dem Fragment-Probebild auf `true` gesetzt (Kapitel 8, 8.12).

## 8. Schnittstellentabellen und sichtbare Render-Tabellen: Messungen nach der Ergänzung (2026-12-12)

Ergebnis vorweg: **Objekt, Vokabular, Opaque-Triangle-Einträge und Bindung in fünf Render-Stufen plus Compute-Encoder bestehen, Probe PASS.** Im Render-Schritt funktionieren Erzeugung, Handle-Füllen, Bindung, Einreichung. Offen sind nur zwei Dinge, beide in der vendored Übersetzungsschicht: benutzerdefinierte Intersectoren (Box/Curve) und „Render-Shader liest einen Slot sichtbarer Tabellen".

### 8.1 Was geändert wurde

Gast (`~/r/guest/bundle/src`): `RgfxFunctionTable.h/.mm` mit `RgfxIntersectionFunctionTable` (`MTLIntersectionFunctionTable`), `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` (+ Range), `gpuResourceID`/`allocatedSize`/`resourceOptions` aus der Antwort; `setBuffer:offset:atIndex:` loggt nur. `RgfxSerializer`: `createIntersectionFunctionTable` (`FUNCTION_TABLE_CREATE` mit `_pad` = 1), `setFunctionTableEntriesOpaque` (Eintrags-ID `0xFFFF…FFFF`). `RgfxComputePipelineState.mm`: Einstiegspunkt von `RGFX_UNSUPPORTED` auf echte Tabelle. `RgfxRenderPipelineState.mm`: fünf Tabellen-Einstiegspunkte, fünf Handle-Einstiegspunkte und fünf sichtbare-Tabellen-Einstiegspunkte echt. `RgfxCommandObjects.mm`: compute 2 + fünf Render-Stufen je 2 Setter kodieren wirklich.

Host: `wire.rs` `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX`; `decode/function_table.rs` teilt `function_table_set` nach Art in Läufe (Handles → `set_functions`, opaque → `set_opaque_triangles`); `core/platform/function_table.rs` + `rt_platform/function_table.rs` + Fake impl + `metal2vulkan-runtime/src/function_table.rs` (`set_opaque_triangle`, `RESERVED_WORD`).

### 8.2 Messungen (Paket, exe 256.009.216 B)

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

Sichtbare Tabelle im Render-Schritt (`mtas_vftbind`): `RENDER_PIPELINE: OK`, `FRAGMENT_HANDLE: OK`, `FRAGMENT_VISIBLE_TABLE: OK`, `TABLE_RID: 170983424`, `COMMIT: COMPLETED`, `RESULT: PASS`.

### 8.3 Die zwei damals offenen Punkte

1. **Benutzerdefinierte Intersectoren (Box/Curve).** Das Vokabular ist nutzbar, die Bindung läuft, aber die Übersetzungsschicht behandelt Box/Curve als `Unsupported::not_implemented(Feature::IntersectionFunctionTable)`; akzeptiert wird nur, was „jeder Leser liest diese Tabelle im intersect-Aufruf" erfüllt. Ausdrückbar ist die Metal-Hälfte „Dreieckskandidaten werden unverändert übernommen".
2. **Render-Shader liest einen Slot sichtbarer Tabellen.** Erzeugung, Handle, Bindung, Einreichung bestehen, aber ein Fragment-Shader, der die Tabelle wirklich als Eingabe liest, wird von der Übersetzungsschicht abgelehnt: `RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }` / `metal2vulkan-runtime refused it (a render pipeline state with DrawInput { cause: Slot } is not built)`. Ohne Tabellenargument ist `RENDER_PIPELINE: OK`.

*（Nachtrag 2026-12-14: dieser Punkt ist **behoben**, siehe 8.15 — der Runtime akzeptiert beim Aufbau der Render-Eingaben nicht mehr nur `BufferKind::Buffer`. Der obige Text bleibt als Historie.）*

## 8.4–8.16 (fortgesetzt)

**8.4 AIR-Frontend für benutzerdefinierte Intersectoren (12-12, `71a19d3`).** Vorher blieb MSL mit Intersectionsfunktion schon im AIR-Decoder hängen (`InvalidInput(InputError { kind: Abi(UnknownKey), at: Metadata { entry: Some("air.intersection") …`). Heute wird `air.intersection` als `Named::Intersection` erkannt, je Eintrag Funktion, Kandidatentyp (über `air.bounding_box` / `air.triangle` / `air.curve`) und Argumentzahl gelesen und in `AirAbi::intersection_functions` registriert. Messung: `box_isect.air → DECODE OK: … isect=1, func=Some("box_isect") kind=BoundingBox params=5`; `params=5` entspricht exakt `origin / direction / min_distance / max_distance / primitive_id`. Das heißt „dekodiert und registriert", **nicht „trifft"**: die Laufzeit-Dispatch ist noch nicht geschrieben, das Verhalten bleibt wie 8.3. Nötig sind: AABB-Kandidat in `traverse()` behandeln und `OpRayQueryGenerateIntersectionKHR(t)` ausgeben; den Intersect-Aufruf in der canon-Schicht synthetisieren (`link.rs` hat `Candidate { word, def }` und `LinkedName.handle` vorbereitet, es fehlt die Block-/Aufruf-/Rückgabewert-Erzeugung); Buffer-Pfad der Intersectionsfunktion.

**8.5 Signatur decoding (`6ebc59b`).** `abi::IntersectionFunction::layout()` liefert aus Art und Argumentzahl `Vec<IntersectionParam>` und `IntersectionResult { accept, distance }`; Triangle/Curve und alles unter fünf Argumenten → `None` (weiter abgelehnt). Richtigstellung: der SPIR-V-Builder **kann** eine zweite Funktion kompilieren (`kept_routine` `module.rs:984`, `param` `function.rs:339`, `call` `memory.rs:191`); offen ist, den Intersect-Body selbst als zweite Funktion zu kompilieren — `emit_module` nimmt nur den Einstiegspunkt, `EmitCx::for_new_function` ist ein Wrapper derselben Body, und `Entry` kanonisiert genau eine Funktion.

**8.6 Signatur wirklich aus AIR lesen und `Stage::Intersection` durchlassen (12-12).** Die fünf Argument-IDs und Ergebnisfelder stehen in den Kindern des `!air.intersection`-Knotens (Ergebnisse zuerst, dann `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id` mit `air.arg_type_name`, `air.arg_unused`), **nicht** in den Funktionsargument-Attributen (gemessen `attrs=[]`). `intersection_signature()` liest sie, `layout()` gibt nur `Some` zurück, wenn die fünf IDs genau Apples fünf in richtiger Reihenfolge sind; Umsortierung, fehlende ID, fehlender Tag → `None`. Messung `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, drei neue Unit-Tests. `Stage::Intersection` ist jetzt im ABI an zwei Stellen (`stage_bit` → 0, `max_total_threads` → `None`) und in `metal2vulkan` an fünf Stellen durchgelassen; `EXIT=0`, 617 passed / 1 failed (fehlende validation-fixtures, alt).

**8.7 Dispatch-Grundlage: die Intersectionsfunktion wird „zweite kompilierbare Funktion desselben Moduls".** canon: `Entry::function_entry(func, ep)` liefert eine Sicht auf dieselbe Modul-Menge mit eigener `cfg`/`dom` für `func` (die Invariante „Modul hat genau eine Definitionsfunktion" bleibt für `Entry`-Aufbau, nicht für Sichten). select: `Plan.intersector: Option<Intersector>` mit rekursivem `select` (die Sicht setzt `intersector = None`, also kein Selbstlauf). emit: `emit_intersection_function()` deklariert und kompiliert die zweite Body vor der Einstiegsfunktion, `FuncId` landet in `EmitCx::intersector`. `EXIT=0`, 617 passed / 1 failed; Laufzeitverhalten unverändert (weiter `refuse(Feature::IntersectionFunctionTable)`). Offen: Signatur der Intersectionsfunktion als Wertargumente ausgeben; Aufruf im AABB-Zweig (`PrimitiveIndexKHR(query, Candidate)` als `primitive_id`, `origin/direction/tmin/tmax` der Query, bei `accept` `GenerateIntersection(distance)`); die Ablehnung in `mod.rs:1265` freigeben. Geklärt: die Primitive-ID eines AABB-Kandidaten ist zulässig (`OpRayQueryGetIntersectionPrimitiveIndexKHR` verlangt nur `ProceedKHR` = true, keinen Triangle-Typ).

**8.8 Alle drei erledigt (12-12).** Echte Signatur mit fünf `OpFunctionParameter` und `{ bool accept, float distance }`; Aufruf im AABB-Zweig mit `composite_extract`; Ablehnung entfernt. Zusätzlich ein **Aufruf-Gate**: `Intersector.word` (Tabelleneintrags-Vokabular) und `EmitCx::intersector_word`; der AABB-Zweig liest `InstanceShaderBindingTableRecordOffset` des Kandidaten und ruft nur bei Gleichheit — leere/ungebundene Tabelle, leerer Eintrag, Opaque-Reservierung (1) oder fremdes Wort rufen nicht. Neue SPIR-V-Seite: `OpRayQueryGenerateIntersectionKHR` (4475), `builder::ops::ray::ray_query_generate`. Prüfung: `mtv-check.sh` Exit 0; 617 passed / 1 failed (alte fixtures); `engine_intersector` drei Tests mangels profiles explizit übersprungen und **nicht als Beleg verwendet**. Es fehlt der echte Laufzeit-Probebild (Gast kompiliert `[[intersection(bounding_box)]]`, bindet den Handle in Slot 0, wirft einen Strahl auf eine reine AABB-Struktur). Bis der Probebild besteht, gilt der Punkt nicht als „bestanden".

**8.9 Erster Punkt geschlossen: Box-Intersector trifft echte AABB-Primitive (12-13).** Die alte Aussage „AABBs passen nicht in die BVH" wird zurückgezogen: mit aktivierter Validierungsschicht fehlte `VK_KHR_deferred_host_operations` (VUID 01387); danach werden AABB-Strukturen gebaut und durchlaufen (`OUT_CANDIDATE_TYPE=1.0`). Zwei Ursachen im Kandidatenpfad: für AABB-Kandidaten wurde `OpRayQueryConfirmIntersectionKHR` benutzt (nur für Dreiecke zulässig; AABB braucht `GenerateIntersection(distance)`), `traverse()` verzweigt jetzt nach Kandidatentyp; und Geometry war `OPAQUE`, sodass Box-Treffer den Shader nie erreichten — jetzt nicht-opaque, Treffer gehen an den Intersector, `SkipAABBs` folgt `geometry_cull`. Mischen von Box und Dreieck in einer BLAS ist nach `VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` unzulässig.

Messung (exe 256.324.608 B, Bundle 2.491.488 B, ohne `REIMS_AABB_*`): `-DSIDED=1` → `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`; `-DSIDED=0` → `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`, `RESULT: PASS`; Regression `tri.m` → `D=2.0000 prim=0.0 kind=1.0 geom=0.0`. Die Distanz `1.000000` ist die im Intersector geschriebene Konstante (Boxfläche läge bei 2.0/3.0), kann also nur aus dem Rückgabewert des Intersectors kommen; `OUT_CANDIDATE_TYPE=2.0` ist Metal `bounding_box`. Offen: Signaturmodell für Triangle/Curve, Buffer-Pfad, `supportsRaytracingFromRender`, Objektebene — vier Punkte.

**8.10 Zweiter Punkt geschlossen: Buffer-Pfad des Intersectors (12-13).** Kette: Gast `setBuffer:offset:atIndex:` → `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (Nr. 578; 772 wird vom Kext-Gate abgelehnt, Nummern 513..751 nötig) → Kext → Host `function_table_set_buffer` → synthetischer Slot 30 (`INTERSECTOR_ARGUMENT_SLOT_BASE`, abwärts, muss `< BUFFER_SLOTS = 31` sein) → Bindung beim Dispatch → Shader liest `scale[0]`. Drei echte Blockaden: Push-Platzierung (Intersector-Plan läuft über `Stage::Intersection`, `push::window` liefert `(0,0)` → Rekursion in die eigene Argumentblockadresse; gemergte Platzierung plus `ArgumentTableAddress`-Filter), Runtime lehnt `Stage::Intersection`-Platzierung ab (`pipeline.rs` KernelInput; jetzt Placement und `SlotRef{stage:Intersection}` akzeptiert), Tabellenobjekt speichert den Argumentbuffer nicht (`argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>`, Bindung in beiden `SetVisibleFunctionTable`-Armen).

Messung (`boxbuf.m`, exe 257.727.488 B): `OUT_DISTANCE: 3.000000` (Konstante aus der gebundenen Tabelle, Boxfläche 1.0/2.0), `OUT_PRIMITIVE_ID: 0.0`, `OUT_TYPE: 2.0`, `OUT_ENCODER_SCALE: 7.0`, `INTERSECTOR_BUFFER_READ: OK`, `RESULT: PASS`. Grenze: nur Index 0 (`checked_sub` überspringt >0), und `[[buffer(30)]]` im Shader kollidiert unentdeckt.

**8.11 Dritter Punkt geschlossen: Dreiecks-Intersector (12-13).** Offizielle Signatur: `bool f(uint primitive_id, uint geometry_id, float2 barycentric, device X *bufs)` mit `bool`-Rückgabe, **ohne Distanz** (die hat die Query); `geometry_id` ist optional (gemessen `params=3, roles=[PrimitiveId, Barycentric]`); `opaque=YES` überspringt den Intersector (Apple-Doku, WWDC20 10012, WWDC21 10149). ABI: `IntersectionParam::GeometryId` und `Barycentric`; Triangle-`layout()` verlangt eine strikt steigende **Teilfolge** von `[PrimitiveId, GeometryId, Barycentric]`, `params >= len`, `accept=true && distance=false` → sonst `None`. Der erste Ansatz „strikter Präfix" scheiterte am echten Gerät (`layout=false`, `INTERSECTOR_RAN: FAIL`, `OUT_ISECT_COUNT: 0`, aber `TRIANGLE_HIT: OK`); Diagnose `RT isect plan:` zeigte die echten Rollen, die Teilfolge rettete es. Emission generisch über `i.ep.params`; `traverse` verzweigt nach Art und ruft nur bei Dreieckskandidaten mit `PrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics`. Zwei weitere Mauern: `select_param` behandelte `ParamRole::IntersectionArgument` nicht (`Invariant: an acceleration structure without its role`), und `triangles()` war `OPAQUE` (`OUT_ISECT_COUNT: 0.0`) — jetzt nicht-opaque.

Messung (`triisect.m`, exe 257.674.240 B, Bundle 2.491.536 B): `OUT_DISTANCE: 2.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_TYPE: 1.0`, `OUT_BARY_X/Y: 0.250000`, `OUT_ISECT_COUNT: 2.0`, `OUT_REJECT_DISTANCE: 0.000000`, `REJECT_TYPE: 0.0`; alle sieben Assertions OK, `RESULT: PASS`. Host-Log: `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `chosen=true` → `RT isect: merged=Some(f4)` → `emitted` → `RT traverse: call=true table=true`. Offen: `IntersectionKind::Curve`, `supportsRaytracingFromRender`, Objektebene.

**8.12 Vierter Punkt geschlossen: Strahlen in der Render-Pipeline (12-13).** Fragment-Probebild `fragrt.m` (Vollbild-Dreieck, 1×1 Pixel, `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` wirft einen Strahl und schreibt die Distanz): schon mit dem **alten exe mit Flag 0** bestanden (`PIXEL: R=1 G=255 B=0 A=255`, `FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED OK`) — die Kette war nie blockiert, nur die Antwort. Dann Antwort geändert: `answers.rs` `supports_raytracing_from_render = Some(facts.raytracing)` mit Unit-Test, `device_info.rs::lane()` nimmt es aus der Zwangsliste. Messung (exe 257.691.648 B): `SUPPORTS_RAYTRACING_FROM_RENDER: 1`, `PIXEL R=1 G=255`, `RESULT: PASS`. Nebenbei eine echte Regression behoben: der Aufrufpunkt in `traverse` hängte **immer** den Argument-Slot-Fat-Pointer an, sodass der Fünf-Argument-Box-Intersector nicht mehr kompilierte (`Internal(Build)`); jetzt über `EmitCx::intersector_own`. Alle vier Proben (boxone beide Varianten, boxbuf, triisect, fragrt) bestehen. Offen: Objektebene, vier Flags bleiben geschlossen, kein Fragment-Intersector-Probebild.

**8.13 Fünfter Punkt geschlossen: Curve-Primitive und Curve-Intersector (12-13).** Zwei unabhängige Lücken: Geometrie und Intersector. Signatur: `accept_intersection` ohne Distanz, zusätzlich `curve_parameter`; `intersection_type::curve` = **3**. Gast: SDK zu alt — Descriptor über `NSClassFromString` + KVC, Encoder erkennt Curves über `respondsToSelector:@selector(controlPointBuffer)`; neues Kommando `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7×u64 + 11×u32 + reserviert, 112 Bytes, sonst E0277 wegen Padding); `rgfxASTriangles` addiert `segmentCount * 256` (sonst nur 4096 B, sichtbar als `CURVE sizes=4198400`). Host: `rt_platform/curve.rs` (`SAMPLES=9`, `SIDES=6`, 96 Dreiecke pro Segment, Linear/Bezier(3,4)/CatmullRom(4)/B-Spline(3,4), Radius mit derselben Basisfunktion, Tangente numerisch, Orthogonal-Frame, Ausgabe als Triangle-Soup). Echter Fehler: erste Fassung gab 54 Vertices pro Ring aus, deklarierte aber 288 → nur die ersten 54 wurden benutzt (`OUT_HIT=0`); Triangle-Soup → `OUT_DIST=1.7500`. Intersector: `IntersectionParam::CurveParameter`, `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, `air.curve_parameter` erkannt; `curve_candidate()` rechnet `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8`; zwei Upstream-Stellen mit ausdrücklichem „Curves nicht unterstützt" (`mod.rs` `if t.curve_data { return Err(...) }` und `canon/intersector.rs::plan` Filter `BoundingBox | Triangle`, sonst `chosen=false`). Zwei echte Fehler: `committed()` gab für Curves immer Typ 3 aus, auch ohne Treffer (jetzt nur bei echtem Commit), und die Primitive-ID war die Vulkan-Dreiecksnummer (47) statt der Segmentnummer (jetzt 96-Division); zusätzlich wurde der Kandidat mit `true` (commit-Bedeutung) gelesen, sodass `curve_parameter` immer 0 war.

Messung (exe 257.728.512 B, Bundle 2.495.872 B). `curvebuild.m`: `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`; Host-Log `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m`: `OUT_DISTANCE 1.750000`, `OUT_PRIMITIVE_ID 0.0`, `OUT_TYPE 3.0`, `OUT_CURVE_PARAM 0.500000`, `OUT_REJECT_DISTANCE 0.0`, `OUT_REJECT_TYPE 0.0`, `OUT_ISECT_SEGMENT 0.0`, `OUT_ISECT_COUNT 3.0`, `OUT_ISECT_PARAM 0.500000`, acht Assertions OK, `RESULT: PASS`. Vollständige Regression mit demselben exe: alle sechs Proben PASS. Position: Distanzen und Segmente sind **Tessellierungsgenauigkeit** (9×6, lineare Rohre), keine analytisch exakten Werte; `type` = 3 gilt nur, weil der Gast je BLAS eine Curve-Geometrie aufstellt; `curveType=Flat`, Endkappen und Mehrgeometrie-Mapping sind offen.

**8.14 Sechster Punkt geschlossen: Objektebene der Tabellen (12-13).** Metal addiert Instanz- und Geometrie-Offset (Apple `intersectionFunctionTableOffset`); Vulkan liefert über `InstanceShaderBindingTableRecordOffset` nur die Instanzhälfte (für Ray Queries ohne funktionale Wirkung) — **die Geometriehälfte muss die Übersetzungsschicht addieren**. Host: `AccelerationStructure.table_offset` (`AtomicU32`), `build_triangles`/`build_aabbs` mit Geometrie-Offset, `build_instances` mit `tables: &[u32]` und `table = instance_offset + geometry_table`, Grenze `0x00ff_ffff`, sonst Ablehnung, `Packed24_8::new(table, flags)`; drei Trait-Schichten und Wire durchgereicht (Tri 80 B, Box 40→48 B, Curve 13→14 u32), `PendingBuild.table_offset`, `geometry_tables: Mutex<HashMap<u64,u32>>`. Gast: `intersectionFunctionTableOffset` in drei Encoder-Stellen, Curve über `respondsToSelector` geschützt.

Objektsemantik: der Dreiecks-Zweig in `traverse()` rief **immer** `fb.call`, während `intersector_bound()` (Zeile 476–505) existierte und **nirgends aufgerufen** wurde — also rief eine leere Tabelle trotzdem. Jetzt `reached = triangle && intersector_bound(...)`, und ohne Tabelle bleibt das alte Verhalten (kein Eintrag zum Prüfen).

Messung (`insttable.m`, Einzel-Dispatch je Trace): `RT inst record: instance=1 geometry=0 entry=1`, `instance=0 geometry=1 entry=1`, `instance=0 geometry=0 entry=0`; `A_INSTANCE_OFFSET: distance 2.000000 calls 1.0`, `B_GEOMETRY_OFFSET: 2.000000 calls 1.0`, `C_NO_OFFSET: -1.000000 calls 0.0`, `RESULT: PASS`. C zeigt: leerer Eintrag ruft nicht mehr und liefert keinen Kandidaten. Volle Regression bestehen.

**Zurückgezogene Fehleinschätzung (kein Ausweichen):** Die frühere Aussage „nur die erste Intersect-Stelle einer Invocation ruft den Intersector" ist **falsch**. Mit `k_two` / `k_miss_hit` gemessen: `MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0`, `TWO_SITES_SAME_TABLE: 0.0 / 2.0`, `TWO_SITES: first 2.00/0.0 second 2.00/2.0`, `TWO_SITES_SWAPPED` folgt der Bindungsreihenfolge. Spätere Stellen werden also nicht unterdrückt. Das echte Problem ist der Argument-Buffer-Slot: ein synthetischer Slot (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, `< BUFFER_SLOTS = 31`) pro Dispatch, mehrere gebundene Tabellen überschreiben sich — eine **Designgrenze des einzelnen synthetischen Slots**, nicht „wird nicht aufgerufen". Auflösung bräuchte „30 + k" mit Verzweigung nach Tabellen-ID, größeres `BUFFER_SLOTS` und Tabellen-ID im Gast-Setter.

**8.15 Zweiter Punkt geschlossen: sichtbare Tabellen im Render-Schritt lesen (12-13).** Ursache: `render.rs` akzeptierte nur `buffer.kind == BufferKind::Buffer`, sodass sichtbare und Intersect-Tabellen als „u32-Vokabular-Readonly-Buffer" herausfielen und die Pipeline mit `DrawInput { cause: Slot }` abgelehnt wurde. Fix: das `if` entfernen, alle drei `BufferKind` als Readonly-Buffer in den Descriptor. Probe `fragtable` (`visible_function_table<int(int)> ft [[buffer(0)]]`, `is_null_visible_function_table`): `RENDER_PIPELINE: OK`, `TABLE: OK`, `COMMIT: COMPLETED`, `PIXEL R=255 G=0 B=0`, `TABLE_READ: OK`. `insttable` im selben Lauf ohne Regression (`A` 2.0/1, `B` 2.0/1, `C` -1/0).

**8.16 Achter Punkt: mehrere Tabellen mit je eigenen Intersector-Argumenten in einem Dispatch (Architekturgrenze, 12-13).** Metal bindet Argumente an das Tabellenobjekt, sodass der Aufrufzeitpunkt entscheidet, welche Daten gelesen werden. Diese Schicht kann diese Hälfte nicht. Sieben Versuche: (1) Slot beidseitig ziehen → `calls 0`; (2) Host bindet 29 → `DEVICE_LOST at vkQueueSubmit2`; (3) Instrumentierung → `table_slot=Some(3) slot=27`, aber kein `RT table bind`; (4) Offset auf 16 Bytes → A/B `calls` 1→0, C 0; (5) Packing-Buffer (Host-Scratch, 4096er-Schritt) → `calls 0`, weil der Intersector in den Host-Scratch schreibt und die Gast-`ctl`-Rückschreibung nicht sieht; (6) acht synthetische Slots → Pipeline steht, aber `BLAS_BUILD_0/1 FAILED`, `device … was lost at vkWaitSemaphores`, weil `memory/plan.rs` nur **referenzierte** Argumente platziert; (7) Achtelement-Tabelle → Ablehnung an `cause: ArgumentTable`, `location: Function { func: "tri_isect", block: 0, inst: 0 }`, weil die Planungsschicht „Argument = 8-Elemente-Wurzel" verlangt und `lower/access/buffer_table.rs::table_operand` nur Elementzugriffe mit Index erlaubt.

Fazit: Das Modell „ein Argument ↔ ein Slot, nur referenzierte Argumente" mit `count != 1` → `AccessCause::BufferArray` ist die Grenze. Zwei saubere Langfristrichtungen: ① `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer`, würde aber alle Zeiger von „Slot+Offset" auf 64-Bit-Hostadressen umstellen, mit Wirkung auf Besuche, Atomics, Kopien, ICB-Replay und die sechs bestandenen Punkte); ② hostseitiger Merge-Bereich mit Copy-in/Copy-out-Synchronisation.
