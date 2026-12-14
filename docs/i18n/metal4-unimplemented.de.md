# Metal-4-Stubs: was wir tatsächlich gebaut haben, was noch leer ist und warum das so ist

<!-- de edition · 1:1 mit der chinesischen Hauptfassung · Gliederung, Tabellen und Messausgaben wortgleich erhalten -->

Dieses Dokument beantwortet drei Fragen: welche `MTL4`-Klassen im Gast-Bundle echte Implementierungen sind, welche Einstiegspunkte direkt abgelehnt werden, welche angenommen werden, ohne die Arbeit zu tun, und woran jeder einzelne hängt. Zusätzlich steht am Ende ein eigener Abschnitt zum Stand der Raytracing-Stubs, weil gerade dort in den letzten Tagen sehr viel passiert ist.

Alle Aussagen sind am Code belegt: `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, Zeilennummern nach diesem Overlay.

> **Geltungsbereich (wichtig)**: alles in diesem Dokument — Aussagen zum Implementierungsstand, Messausgaben, Leistungszahlen, Reproduktionsbefehle und Schlussfolgerungen — wurde **ausschließlich auf der einen selbst gebauten Konfiguration des Autors gemessen**: Windows-Host plus x86_64-macOS-Gast (QEMU + reims-vgpu), als GPU-Gegenstelle im Gast gemessen `AMD - GeForce RTX 5060 Ti`, mit den zu den genannten Daten gültigen Treiber- und Bundle-Versionen. **Auf anderen Rechnern, anderen GPUs, anderen Treiberversionen, anderen Host- oder Gastplattformen sind weder Funktion noch gleiche Ergebnisse zugesichert.** Nichts hier bürgt für fremde Umgebungen; maßgeblich sind die Messungen in der eigenen.

## 一、Die wirklich implementierten MTL4-Klassen: sechs klassische plus die beiden Compiler (Stand 2026-12-15)

Von den `MTL4`-Objekten, die Metal 4 verlangt, haben wir sechs implementiert. Alle laufen über dasselbe klassische Wire-Protokoll, es gibt also keinen eigenen Metal-4-Transport.

| Klasse | Implementiertes Protokoll | Was sie tatsächlich tut | Bekannte Grenze |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | reines Token: Allokation belegt keinen Speicher, `allocatedSize` ist 0, `reset` tut nichts | es gibt keinen Per-Allocator-Rückgewinnungspfad im Wire; der Speicher kommt real aus dem klassischen Command Buffer |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | holt sich bei jedem `beginCommandBuffer…` einen `MTLCommandBuffer` von der einzigen klassischen Queue des Devices; `renderCommandEncoderWithDescriptor:` und `computeCommandEncoder` erzeugen echte Encoder; `endCommandBuffer` bucht nur; beim Submit committet `rgfxSubmit` den klassischen Buffer; Debug-Gruppen werden durchgereicht | Metal 4 hat keine GPU-seitige Abhängigkeitsauflösung; die Aufzeichnungsreihenfolge ist die Einreichungsreihenfolge |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` gibt einzeln an `rgfxSubmit`; `signalEvent:value:` und `waitForEvent:value:` laufen über einen klassischen Buffer, der genau diese eine Operation trägt, sodass sie in der Kodierungsreihenfolge bleiben | kein Drawable, kein sparses Mapping |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | merkt sich pro Slot vier Namen: GPU-Adresse des Buffers, Ressourcen-ID des Buffers, Textur-ID, Sampler-ID | `setAddress:attributeStride:atIndex:` legt auch den Stride ab (`_bufferStrides`, der Render-Encoder sendet wirklich `setVertexBuffer:offset:attributeStride:atIndex:`); die Tabelle selbst bindet nichts, die Bindung passiert in `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | Pipeline setzen, `setArgumentTable:` mit Auflösung und Bindung pro Slot, Threadgroup-Speicher, `dispatchThreadgroups:…`, `dispatchThreads:…` (rechnet Threads in Gruppen um), indirekter Dispatch über GPU-Adresse (erst Buffer plus Offset auflösen), `endEncoding` | `setImageblockWidth:height:` ist ein leerer Aufruf; `dispatchThreadsWithIndirectBuffer:…` kodiert nicht |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | kopiert einen `MTL4RenderPassDescriptor` komplett in einen klassischen Pass (Attachments, Clear-Werte, load/store, Größe, `visibilityResultBuffer`), zerlegt `setArgumentTable:atStages:` in Vertex-, Fragment- und Tile-Stufe und ruft je Slot die klassischen Setter, `endEncoding` schließt ab | alle übrigen Selektoren gehen per `forwardingTargetForSelector:` an den klassischen Encoder; was nicht weitergeleitet wird, hat keine eigene Implementierung |

Ein Punkt, der häufig falsch gelesen wird: Der Kommentar am Dateikopf (etwa Zeilen 471–485) sagt noch, die Metal-4-Encoder seien „hier noch nicht vorhanden", und `renderCommandEncoderWithDescriptor:` sowie `computeCommandEncoder` gäben weiter nil zurück. **Dieser Kommentar ist älter und inzwischen überholt.** Beide Einstiegspunkte liefern heute echte Encoder.

Zwei private Selektoren sind ebenfalls verdrahtet: `newCommandQueue4` liefert eine gewöhnliche `MTL4CommandQueue`, `newDevicePoolAliasedCommandAllocator` einen gewöhnlichen Allokator. Letzterer belegt ohnehin keinen Speicher, damit ist „Aliasing" kein Aliasing mehr.

## 二、Einstiegspunkte, die direkt ablehnen: nil, Fehler oder eine unsupported-Logzeile

> **Prüfung vom 2026-12-14 (Gast `~/r/guest/bundle/src`, 223 Dateien, Stand 12-14)**: Die acht Punkte dieses Abschnitts sind keine Ablehnungen mehr. In der Wire-Paket-Fassung existieren Implementierungsklassen und -körper; unten steht je Punkt „**in 12-14 implementiert**" mit Datei und Zeile. Das `overlay/guest/bundle/src` im Repository ist der Schnappschuss mit 18 Dateien vom 12-08 und bleibt bei der Ablehnungsfassung. Genau das war die Ursache dafür, dass dieser Abschnitt vorher falsch war, und es ist keine Regression der Implementierung. „Implementiert" heißt bei den Zählerklassen: Objekt und Speicher existieren wirklich, die Beispielwerte werden aber mit `MTLCounterErrorValue` (0xFF…) oder 0 gefüllt. Der Einstiegspunkt gibt also nicht nil zurück, die Werte sind aber auch keine echten GPU-Zähler. Diese beiden Dinge muss man getrennt aussprechen.

### Compiler und Pipeline-Daten

| Einstiegspunkt | Rückgabe | Fehlerdomäne/-code | Grund |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **in 12-14 implementiert**: `RgfxMTL4Compiler` (nicht nil) | keiner (kein Fehler) | Früher stand hier „keine Implementierungsklasse und kein Kompilierbefehl im Wire"; das folgte dem 12-08-Schnappschuss. Das Wire-`Unsupported.mm:262` liefert `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`, `RgfxMTL4Compiler.mm` (`@implementation` Zeile 1589) reicht den `MTL4LibraryDescriptor` an das klassische `newLibraryWithSource:options:error:` des Devices weiter, `RgfxMTL4CompilerTask` (Zeile 1904) übernimmt die completionHandler-Form. `pipelineDataSetSerializer` bleibt nil, weil es keine Datenmengen-Serialisierung im Wire gibt; die beiden `newDynamicLibrary:`-Varianten auf dem Compiler melden ausdrücklich „Dynamic libraries have no creator on this device" |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1 (`MTLDeviceErrorNotSupported`), „Device does not support Metal 4." | es gibt keinen Archiv-/Inversarchiv-Pfad, also wird jede URL (auch nil) abgelehnt |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | Log | für Pipeline-Mengenserialisierung gibt es kein entsprechendes Wire-Kommando |
| `newPipelineLibraryWithFilePath:error:` | nil | Log | das Pipeline-Library-Dateiformat ist Apples privat |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 → `MTLBinaryArchiveDomain` 2 „At least one option must be set."; options≠0 → unsupported | der Metal-4-Binary-Library-Einstiegspunkt lehnt weiter ab. **Die klassische `MTLBinaryArchive`-Kette lebt aber**: `newBinaryArchiveWithDescriptor:` erzeugt wirklich ein Objekt (`RgfxMetalDevice+Pipelines.mm:1218`), `RgfxBinaryArchive` hat vollständiges add (compute, render, tile und mesh Pipeline-Funktionen, function, library) und `serializeToURL:error:` (Prüfung des Elternverzeichnisses, Zusammenbau über `rgfxWriteArchiveFile`, atomares Schreiben über `RgfxWriteFileWhole`, `RgfxBinaryArchive.mm` ab Zeile 666 plus `RgfxBinaryArchiveFile.cpp`). Die frühere Aussage „Binary Library braucht Serialisierung der Kompilierausgabe, und die gibt es im Wire nicht" gilt nur noch für Metal 4 |

### Zähler und Zeitstempel

| Einstiegspunkt | Rückgabe | Grund |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **in 12-14 implementiert**: `RgfxCounterHeap`, nicht nil (nil nur bei descriptor nil oder `count==0`) | im Wire-Paket liegt `RgfxCounterHeap.mm`: treibereigener `count * 8B`-Shared-Buffer, Startwert 0 („niemand hat geschrieben" ist gleichbedeutend mit dem ungültigen Resolve-Wert 0), `resolveCounterRange:` und `invalidateCounterRange:` tun wirklich etwas. Die frühere Aussage „kein Metal-4-Counter-Heap-Kommando im Wire" meint das Fehlen eines GPU-seitigen Eintragsschreibbefehls, der Einstiegspunkt selbst lehnt nicht ab |
| `newCounterSampleBufferWithDescriptor:error:` | **in 12-14 implementiert**: `RgfxCounterSampleBuffer`, nicht nil | `RgfxMetalDevice+Resources.mm:640` erzeugt ein echtes Objekt, `RgfxCounterSampleBuffer.mm` bestimmt den Stride aus `counterSet.counters` (leere Menge zählt als 1), erzeugt einen Shared-`MTLBuffer` und füllt ihn mit `memset(0xFF)`; alle Samples lesen sich als `MTLCounterErrorValue`, also nicht als echte Zähler. Nur bei descriptor nil oder `sampleCount==0` kommt `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **echtes Resolve**: leitet an `resolveCounterRange:` weiter (Shared liefert Werte, Private oder Bereichsüberschreitung liefert nil) | die frühere „nil"-Angabe widerspricht dem Quellcode: `Resources.mm:663` gibt `return [buffer resolveCounterRange:range]` zurück |
| `writeTimestampIntoHeap:atIndex:` | **schreibt still und schreibt kein Log** | `Unsupported.mm:674` hat einen leeren Körper, der Kommentar sagt: diese Lane trägt keine Zeitstempelabfrage, der Eintrag bleibt 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **echt implementiert**: löst die GPU-Adresse der `MTL4BufferRange` über `RgfxAddressIndex` auf einen Buffer auf und sendet eine klassische Copy | die frühere „unsupported"-Angabe widerspricht dem Quellcode: `Unsupported.mm:682` ist eine echte Implementierung |

### Raytracing: Erzeugen, Binden, Bauen, Instanzen, Heap, kompakte Größe und Blit→Build im selben Buffer laufen alle

Diesen Punkt muss man aufteilen: Die Host-Seite war längst fertig, die Gast-Objektklasse, die Erzeugungs-Einstiegspunkte und der Build-Encoder sind implementiert und haben auf einem echten macOS-Gast getroffen (`HIT_DISTANCE: 1.000`). **Der Satz weiter oben in diesem Dokument, „der Build-Encoder gibt weiter nil zurück", ist veraltet**; maßgeblich sind dieser Abschnitt und der Abschnitt „Implementierungsstand" am Ende. Die zweite Messung vom 2026-12-12 hat außerdem die vier restlichen Punkte der vorigen Fassung (Instanz-Build, Erzeugen auf dem Heap, Erzeugen auf eigenem Buffer, Zurückschreiben der kompakten Größe) widerlegt: mit dem wirklich installierten Treiberpaket laufen alle vier durch, die Belege stehen in „Zweite Messung" weiter unten. Am selben Tag wurde außerdem die semantische Lücke „im selben Command Buffer erst per Blit Vertexe schreiben, dann bauen" geschlossen: `mtas_stream`, `stream2` und `stream3` gingen alle von `-1.000` auf `1.000`, `mtas_query` und `mtas_inst` regressierten nicht. Übrig bleibt genau eine echte Lücke: die Schnittstellentabelle, weil es auf der Host-Seite keine aufrufbare Funktionstabelle und kein SBT gibt.

**Der bereits implementierte Teil (alles von uns ergänzt, im Upstream nicht vorhanden):**

| Ebene | Was tatsächlich gemacht wurde | Wie geprüft |
| --- | --- | --- |
| Vulkan-Backend des Hosts | `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` neu angelegt (67.447 Bytes, 1.342 Zeilen): `make`, `build_triangles`, `build_instances`, `copy_to` (inklusive compact-Format), `sizes_for_triangles`, `gpu_address`, `destroy`, am Ende bis `VkAccelerationStructureKHR` | im Upstream-`rt_platform/` liegen nur 7 Dateien, `acceleration.rs` **fehlt** |
| Plattformobjekt | drei Lücken in `core/platform/device.rs` (`new_acceleration_structure`, build, copy); `rt_platform.rs`: `type AccelerationStructure = acceleration::Acceleration`, `pub mod acceleration` | im Upstream fehlen diese Member beider Dateien |
| Wire-Protokoll | **sechs Kommandos**: `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222), `_BUILD_BOXES` (0x223), `_BUILD_CURVES` (0x224) — `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687-1707` (die frühere Fassung nannte nur die ersten vier) | im Upstream-`wire.rs` steht `ACCELERATION_STRUCTURE` insgesamt einmal, null Kommandos |
| Host-Decoder | **sechs Zweige** in `crates/reims-vgpu/src/graphics/decode/mod.rs` (Zeilennummern am 2026-12-15 gegen den Overlay-Schnappschuss geprüft): CREATE (5494), BUILD (5513), COPY (5635), BUILD_INSTANCES (5653), BUILD_BOXES (5725), BUILD_CURVES (5787); die alten Nummern stammen aus der Zeit vor box und curve, Lebenszyklus über Objekt-ID (`ObjHandle::AccelerationStructure`) | im Upstream-Decoder existiert für diese Kommandos kein Zweig |
| Gast-Bindung | `setAccelerationStructure:atBufferIndex:` im Compute (op 8224) und die fünf Render-Stufen vertex/fragment/tile/object/mesh (op 4191) von **leerer Implementierung auf echte Kodierung** umgestellt (`computeSetAccelerationStructure` / `renderSetAccelerationStructure`) | im Upstream lautet die Stelle `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`, es geht kein einziges Byte hinaus |
| C-Header | `include/reims_graphics_wire.h` mit diesen sechs Ops (0x21f-0x224) und den Bindungs-Ops synchronisiert | im Upstream nicht vorhanden |

**Am 2026-12-12 ergänzt und im echten Gast bis zur Kompilierung gebracht:**

| Ebene | Was gemacht wurde | Datei |
| --- | --- | --- |
| Gast-Objektklasse `MTLAccelerationStructure` | `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>` neu; Fabrik `+accelerationStructureWithSize:type:device:serializer:`; `size` ist die Erzeugungsgröße, `gpuAddress` 0 (die Platzierung macht der Host, das Wire-create trägt keine Adresse), `allocatedSize` = size, `storageMode` und `resourceOptions` sind Private, `hazardTrackingMode` Tracked, `cpuCacheMode` DefaultCache; `dealloc` geht über `rgfxRetireThen:nullptr` denselben Rückgewinnungspfad wie andere Ressourcen | `RgfxAccelerationStructure.h` / `.mm` (neu) |
| Erzeugungs-Einstiegspunkte des Devices | vier echte Erzeugungen: `newAccelerationStructureWithSize:`, `…WithSize:resourceIndex:`, `…WithDescriptor:`, `…WithSize:withDescriptor:`; die drei hinteren entnehmen den bottom/top-Level-Typ dem `type` des Descriptors (fehlt er, ist bottom level = 1). Die beiden `…WithBuffer:offset:`-Varianten im Repository-Schnappschuss geben nil (damaliger Grund: create hat kein Buffer-Feld, ein Objekt „auf dem eigenen Buffer der App" zurückzugeben wäre eine Lüge). **Die Wire-Paket-Fassung hat beide implementiert, gemessen `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`** | `RgfxMetalDevice+AccelerationStructure.mm` (neu) |
| Wire-Kommando | `RgfxSerializer::createAccelerationStructure(size, ty)`: reserviert `obj_id`, füllt `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}` und postet `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f); bei `size==0` kommt ein leerer Wert zurück | `RgfxSerializer.hpp` / `.cpp` |
| Größenabfrage | `accelerationStructureSizesWithDescriptor:` schätzt aus der Dreieckszahl: Struktur 160 B pro Dreieck plus 4096 B Startseite, Scratch 224 B pro Dreieck, alles auf 4 KiB aufgerundet; `heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` rechnen genauso, Ausrichtung 4096. **Großzügige Schätzung**, damit der vom Host in dieser Größe allokierte `VK_BUFFER` garantiert reicht | `RgfxMetalDevice+Queries.mm` |
| Ableitungstabelle | in `RgfxMetalDevice+Unsupported.mm` sind die sechs Erzeugungsselektoren und `accelerationStructureSizesWithDescriptor:` aus der Ablehnung entfernt, nur `newIntersectionFunctionTableWithDescriptor:` bleibt (am 2026-12-15 im Live-Paket geprüft: dieser Eintrag sagt in Zeile 314 weiterhin `RGFX_UNSUPPORTED(kRayTracing); return nil;`, Tabellen müssen also am Pipeline-State erzeugt werden) | `RgfxMetalDevice+Unsupported.mm` |

**Kompiliernachweis (nicht nur Dateien geändert, sondern im Gast kompiliert):**

- Umgebung: `hhh@hhhdeiMac`, Darwin 25.6.0 / macOS 26.7.3, `xcrun clang++` nutzt `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`.
- `cd /tmp/R5/guest/bundle && make bundle` → Exit-Code 0, `grep -c "error:"` = 0, Ausgabe `build/reims-graphics.bundle` 2.350.536 Bytes.
- Die neuen Objektdateien sind wirklich drin: `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20.584 B), `RgfxMetalDevice+AccelerationStructure.o` (5.616 B).
- Symbole der Ausgabe: `nm -gU` zeigt `_OBJC_CLASS_$_RgfxAccelerationStructure`, `_OBJC_METACLASS_$_RgfxAccelerationStructure`, `__ZN14RgfxSerializer27createAccelerationStructureEyj`; `strings` zeigt den Klassennamen und die fünf `newAccelerationStructureWithSize…`-Selektoren.
- Der einzige Fehler der ersten Runde war, dass `RgfxAccelerationStructure.mm` `rgfxLogFirst` benutzte, ohne `RgfxLogOnce.hpp` zu inkludieren; nach Ergänzen des Includes: 0 Fehler.

**Laufzeitnachweis (echter Rechner, neuer Treiber im System-Ladepfad installiert):**

Das Testprogramm `mtas_create.m` (`MTLCreateSystemDefaultDevice()` → Struktur erzeugen → Größen abfragen → Encoder abfragen), das zweite Artefakt (2.355.288 Bytes, 00:48), installiert nach
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
(`/Library/GPUBundles/reims-graphics.bundle` zeigt dorthin) und dort ausgeführt:

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
Exit code = 0
```

Drei Schlüsse: Die Erzeugung setzt sich wirklich durch (die Gast-Logik gibt nur nil zurück, wenn der Host ablehnt oder der Status nicht OK ist; hier ist es `NON_NIL`, also ging CREATE durch das Wire bis zum Host und der Host antwortete OK). Für 1000 Dreiecke wurden 167.936 / 229.376 Bytes geschätzt, was zu 160 B und 224 B Schätzung plus 4-KiB-Seitenausrichtung passt. Zum Testzeitpunkt existierte der Encoder-Selektor, gab aber nil zurück (der folgende zweite Punkt beschreibt, wie daraus ein echtes Objekt wurde).

In dieser Runde gefundene und behobene Probleme (alle Teil der Implementierung):

1. Die Größenschätzung las nur `triangleCount` des Descriptors selbst und bekam bei einem `MTLPrimitiveAccelerationStructureDescriptor` (Geometrien liegen im `geometryDescriptors`-Array) 0 heraus, meldete für 1000 Dreiecke also nur 4096 Bytes — Unterallokation. Jetzt werden `geometryDescriptors` summiert und Instanz-Descriptors über `instanceCount` gezählt (eine Einheit pro Instanz geschätzt, großzügig).
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` hatten damals keine Implementierung im Treiber, ein App-Aufruf starb an `unrecognized selector`. Zuerst wurden beide Selektoren gefüllt (nil zurück), **dann als echter Encoder umgesetzt**: `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` Zeilen 1869–2118, 250 Zeilen), mit `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:`, `copyAccelerationStructure:toAccelerationStructure:`, zwei `refitAccelerationStructure:`-Überladungen (als vollständiger Neubau) und `copyAndCompactAccelerationStructure:toAccelerationStructure:` (als Copy), dazu `endEncoding`; auf dem echten Rechner `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`. **Diese beiden Selektoren sind jetzt nicht mehr nil, und das frühere „weiterhin RGFX_UNSUPPORTED" ist überholt.**

**Noch nicht gemacht:**

| Lücke | Stand | Blockade |
| --- | --- | --- |
| BUILD / COPY als Kommandofluss | der Gast nutzt weiterhin eine Sofortnachricht auf dem Steuerring (`RgfxSerializer.cpp` Zeile 1110 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`, in `wire.rs` gibt es kein `RGFX_OP_*ACCEL*`). **Am 2026-12-12 wurde hostseitig der verzögerte Flush eingebaut**, der Flush-Punkt liegt nach `finish_command_buffer` dieses Buffers, und die Vertexe werden aus der geräteseitigen Kopie gelesen; damit ging derselbe Buffer von Blit zu Build von `-1.000` auf `1.000` | semantisch gleichwertig, nur eine Einreichung mehr; für exakte Metal-Kodierungsreihenfolge braucht es eine Op-Familie im Protokoll, das ist ein Optimierungspunkt |
| Schnittstellentabelle | **am 2026-12-12 ergänzt**: Erzeugungs-Einstiegspunkte auf Pipeline-Ebene (1 Compute plus 5 Render, alle Stufen), Klasse `RgfxIntersectionFunctionTable`, Einträge für opake Dreiecke, Bindung in allen fünf Render-Stufen und im Compute-Encoder, Probe auf dem echten Rechner `RESULT: PASS` (siehe „八") | offen bleiben nur benutzerdefinierte Intersectoren (Box/Curve) und das Lesen der Tabelle in einem Render-Shader; beides liegt in der Übersetzungsschicht, Details in „八" |
| AS auf dem Heap erzeugen | im Schnappschuss lehnt `RgfxHeap.mm` an 5 Stellen ab (Zeilen 679/685/692/699/707); **das Wire-Paket hat es implementiert**: `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | der Schnappschuss hinkt dem Wire-Paket hinterher; entweder die passenden Quellen des Pakets holen oder in den Schnappschuss die Heap-ID plus Offset von CREATE aufnehmen |
| Instanz-Build auf der Gast-Seite | im Schnappschuss liest der Methodenkörper nur `geometryDescriptors.firstObject`, verlangt einen `vertexBuffer` und kehrt bei einem Instance-Descriptor sofort zurück; **das Wire-Paket hat es implementiert**: `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | dasselbe „Schnappschuss hinter dem Binärpaket"; der im Overlay neu ergänzte Instanz-Zweig weicht von der Paket-Implementierung ab und ist ungeprüfter Versuchscode |
| AS auf dem eigenen Buffer der App | die beiden Varianten im Schnappschuss geben nil (`RgfxMetalDevice+AccelerationStructure.mm` Zeilen 73/79); **das Wire-Paket hat es implementiert**: Selektor vorhanden, `NON_NIL`, nach dem Build `HIT 1.000` | wie oben |
| Kompakte Größe zurückschreiben | die beiden Überladungen im Schnappschuss melden `RGFX_UNSUPPORTED`; **das Wire-Paket hat es implementiert**: `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | wie oben |

**Warum der Encoder jetzt läuft, die Semantik aber noch nicht streng ist:**

CREATE, BUILD, COPY und BUILD_INSTANCES werden auf dem Host als **Sofortnachricht über den Steuerring** behandelt (`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220, in `decode/mod.rs` Zeile 5513 sofort ausgeführt), während Blits und Compute in einem klassischen Command Buffer GPU-geordnete Operationen sind. Diese Verschiebung wurde am 2026-12-12 hostseitig geschlossen: Der Build wird beim Empfang zuerst zurückgestellt (`PendingBuild` / `deferred_builds`) und erst nach `finish_command_buffer` des nachfolgenden Command Buffers ausgeführt, wobei die Vertexe bevorzugt aus der geräteseitigen Kopie gelesen werden (die Gast-Abbildung wird von der GPU nicht zurückgeschrieben, nur CPU-geschriebene Anteile sind dort von Null verschieden). Ergebnis: `STREAM_HIT_DISTANCE` geht von `-1.000` auf `1.000`, `stream2` und `stream3` werden mit normal, `query` und `inst` regressieren nicht. Für exakte Metal-Kodierungsreihenfolge müsste BUILD eine echte Operation im Kommandofluss werden (Gast-`RgfxEncoder` appendiert, Host-`decode` bekommt einen Op-Zweig), aber das ist ein Optimierungspunkt und keine Lücke.

Stand in einer Zeile: **Erzeugen, Binden, Dreiecksbau, Strahlabfrage, Instanzbau, Erzeugen auf dem Heap, Erzeugen auf eigenem Buffer, Zurückschreiben der kompakten Größe und Blit→Build im selben Buffer laufen alle mit dem Wire-Treiberpaket; auf dem echten Rechner `HIT_DISTANCE: 1.000`, auch über eine TLAS hinweg. «Die einzige echte verbleibende Lücke ist die Schnittstellentabelle» ist mit der Prüfung vom 2026-12-15 **erledigt**: die Tabelle ist im Pipeline-State durchgängig (Einträge, fünf Render-Stufen und Compute-Encoder, Lesen des sichtbaren Tabellen-Slots im Render-Shader, alles PASS auf dem echten Rechner). Offen ist nur noch 8.16 (ein Dispatch, mehrere Tabellen mit je eigenen Intersector-Parametern) und der Device-Eintrag `newIntersectionFunctionTableWithDescriptor:`, der weiterhin nil liefert. Siehe Abschnitt 9.**

### Funktionszeiger und binäre Funktionen

- `functionHandleWithBinaryFunction:` → nil. Im Wire gibt es zwar das klassische Function-Handle-Kommando (0x236), aber das Objekt `MTL4BinaryFunction` fehlt selbst: Ohne Kompilierung und ohne Serialisierung lässt sich kein Handle diskutieren.

### Dynamische Bibliotheken: zwei echt implementiert, vier abgelehnt

Der frühere Entwurf sagte „alles nil, im Wire gibt es diese Ebene nicht". Das widerspricht dem Quellcode und wurde nach der Prüfung vom 2026-12-12 korrigiert:

| Einstiegspunkt | Tatsächlich | Beleg |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **echt implementiert**: verlangt `MTLLibrary.type == MTLLibraryTypeDynamic`, geht über `RgfxDynamicLibrary` plus `createDynamicLibrary`, und der Host muss OK zurückgeben, sonst kein Objekt; für nicht-dynamic kommt `MTLBinaryArchiveDomain` 5 (derselbe Text wie auf einem x86-Mac gemessen) | `RgfxMetalDevice+Pipelines.mm:680`; `RgfxSerializer.cpp:1530`; `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` in `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **echt implementiert**: liest die `.metallib`, meldet Fehler wie der x86-Mac (nil-URL, Lesefehler, fehlender AIR-Slice, Typ nicht dynamic) | dieselbe Datei ab Zeile 725 |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | weiterhin nil, `MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

Ob man sie benutzen kann, hängt auch am Host: Steht das Merkmal `RGFX_FEATURE_DYNAMIC_LIBRARIES` nicht, folgt `setCarriesDynamicLibraries(false)` und auch die ersten zwei melden unsupported (`RgfxMetalDevice.mm:1356`). Die korrekte Formulierung lautet also: „Protokoll und Gast-Seite sind vorhanden, der Host muss dieses Merkmal melden, damit es durchgeht."

### Argument-Layout-Objekte

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Die Argumente dieses Projekts werden hostseitig nach Descriptor-Layout verarbeitet (`RgfxArgumentEncoder`); Apples Layout-Objektmodell wird nie benutzt, ein Gast-seitiges Layout-Objekt hätte im Wire keinen Sinn.

### Ressourcen, sparse und Sonstiges

| Einstiegspunkt | Rückgabe | Grund |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (zwei Überladungen) | nil + `MTLTensorDomain` / `InternalError` | kein Tensor-Kommando im Wire, kein Backend auf dem Host |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | das Device legt keinen Sparse-Heap an, Placement-Sparse hat keinen Ort |
| `newSharedTextureWithHandle:withResourceIndex:` | **in 12-14 implementiert**: reicht an `newSharedTextureWithHandle:` weiter und gibt eine echte geteilte Textur zurück | die frühere Aussage „nil, der Aufrufer kann keine ID vergeben" widerspricht dem Quellcode: `RgfxMetalDevice+Resources.mm:354/378`, Kommentar: „ein geteiltes Handle trägt den Namen, den der erzeugende Prozess vergeben hat, die öffnende Seite behält ihn, und der Aufrufer erzwingt keinen resourceIndex" |
| `newTextureViewPoolWithDescriptor:error:` | **in 12-14 implementiert**: `RgfxTextureViewPool` (nicht nil) | die frühere Aussage „View-Pool gibt es im Wire nicht" widerspricht dem Quellcode: Einstieg `Unsupported.mm:299`, `@implementation` Zeile 1440; intern ein Slot-Array mit `resourceViewCount`, `setTextureView:atIndex:` erzeugt echte Views (`newTextureViewWithPixelFormat:` und so weiter), `rgfxStore:atIndex:` registriert den View im Namensverzeichnis für die Argumenttabellen-Auflösung und liefert `gpuResourceID` |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | kein entsprechendes Konzept im Wire |
| `newRenderPipelineStateWithTileDescriptor:…` (synchron und asynchron) | Fehler-Callback | kein Tile-Pipeline-Aufbau im Wire; Tile-Rendering geht im Render-Pass nur teilweise |
| `newLogStateWithDescriptor:error:` | Fehler `MTLLogStateErrorDomain` / `Invalid` | es gibt keinen Shader-Log-State, weder im Wire noch in der Host-Runtime |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | Metal-4-ML-Encoder: null `MACHINE_LEARNING`-Kommandos im Wire |
| `signalDrawable:` / `waitForDrawable:` der `MTL4Queue` | unsupported-Log | die Darstellung nutzt weiterhin klassische Drawables, die Metal-4-Queue hat keine Präsentationssemantik |
| `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` der `MTL4Queue` | unsupported-Log | für Sparse-Seitenmapping gibt es kein Wire-Kommando |

## 三、Angenommen, aber degradiert — und zwei Implementierungen, die ursprünglich fälschlich als No-op galten

Diese drei Punkte melden keinen Fehler, tun aber tatsächlich weniger, sodass Aufrufer leicht annehmen, alles sei übernommen:

| Einstiegspunkt | Tatsächlich |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **seit 12-14 geht der Stride nicht verloren**: zusammen mit der Adresse wird der Stride in `_bufferStrides` abgelegt, und der Render-Encoder sendet beim Verbrauchen des Slots wirklich `setVertexBuffer:offset:attributeStride:atIndex:` (`RgfxMetalDevice+Unsupported.mm:987–995` schreibt, `:1364` nutzt). Die frühere „Stride wird verworfen"-Aussage ist das 12-08-Verhalten |
| `renderCommandEncoderWithDescriptor:options:` | der Encoder wird wirklich erzeugt und an die Variante ohne `options` weitergeleitet, die `options` werden verworfen: das parallele/unterbrechbare Aufteilen von Metal 4 gibt es im klassischen Wire nicht (`Unsupported.mm:550`) |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`, add/remove Residency der `MTL4Queue` | die Gast-Seite **verfolgt das wirklich**: die Klasse `RgfxResidencySet` ist implementiert (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1` (`RgfxResidencySet.h:62`), ein NSCountedSet zählt Nutzungen, die Allokationen werden in Einreichungsreihenfolge festgehalten, und beim Submit werden die IOSurfaces benannt; dass kein Residency-Kommando über das Wire geht, liegt daran, dass der Host diese Allokation von der Erzeugung bis zur Freigabe ohnehin resident hält, die Semantik also bereits erfüllt ist |

**Implementierungen, die der Entwurf falsch beurteilt und die wir korrigiert haben (kein No-op):**

- `setImageblockWidth:height:` verhält sich in den drei Klassen unterschiedlich (nach der Prüfung vom 12-14 neu geschrieben, vorher waren alle drei über einen Kamm geschoren): **`RgfxComputeCommandEncoder` kodiert wirklich** (`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → Host `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`, `rt_platform/compute.rs:363`); **`RgfxIndirectComputeCommand` auf der ICB kodiert ebenfalls wirklich** (`RgfxIndirectCommandBuffer.mm:1120`); **`RgfxMTL4ComputeEncoder` bleibt leer** (`RgfxMetalDevice+Unsupported.mm:1152` ist `(void)width; (void)height;`). Die Tabelle in Kapitel 1 sagt also „der MTL4-Encoder ist ein leerer Aufruf" — richtig, und der Entwurf, der das für falsch hielt, war selbst der Fehler.
- `pushDebugGroup:` / `popDebugGroup:` der `MTL4CommandBuffer`: gehen an den klassischen Buffer durch und funktionieren von Anfang an echt (der Entwurf hatte das schon so, es bleibt).

Wenn sich eine App unter Metal 4 eines Tages seltsam verhält, lohnt zuerst ein Blick in diese Tabelle: Vielleicht lief sie über einen „angenommen, aber degradiert"-Pfad.

## 四、Warum es nicht geht: fünf Wurzeln

1. **Im Wire fehlt das passende Paket.** Zähler, ML, Drawable, Tensor, Pipeline-Mengen, View-Pools — sucht man in `wire.rs` nach dem Kommandonamen, findet man keinen einzigen. Eine Op zu ergänzen ist keine Zeile Code, sondern gleichzeitige Arbeit an Gast-Encoder, Host-Decoder, Vulkan-Backend und jenem C-Header.
2. **Auf der Host-Seite fehlt das Backend.** Selbst wenn das Paket gebaut ist, muss der Host etwas zum Ausführen haben: Tile-Pipelines, Sparse-Heaps und ML-Inferenz haben keine fertige Implementierung.
3. **Ein Teil der Metal-4-Semantik wächst auf Apples privaten Objekten.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, Layout-Objekte — ihr Verhalten ist im Apple-Treiber definiert; das Bundle kann nur ein Äquivalent bauen, und ein Äquivalent verlangt entweder neue Wire-Kommandos oder Kenntnis von Apples Binärformat.
4. **Struktureller Konflikt mit dem klassischen Wire-Protokoll.** Metal 4 heißt „Tabelle bindet, Threads planen, Queue reicht ein", das klassische Wire heißt „Slot bindet, Gruppen planen, eine Queue". Was sich angleichen lässt, ist angeglichen (Tabelle→Slot, Threads→Gruppe, commit→klassisches commit); was nicht geht (indirekte threads-per-grid, parallele Render-Encoder-Optionen), wird nicht kodiert und nicht als implementiert ausgegeben.
5. **Bei manchen fehlte nur das letzte Glied.** Raytracing gehört hierher, und am 2026-12-12 wurden zwei Glieder hintereinander geschlossen: Host-Vulkan-Backend (`rt_platform/acceleration.rs`, 67.447 Bytes), vier Wire-Kommandos, Host-Decoder, Gast-Bindung, Gast-Klasse `MTLAccelerationStructure` mit vier Erzeugungs-Einstiegspunkten **und dem Build-Encoder (`RgfxAccelerationStructureCommandEncoder`, echte BUILD/COPY-Ausgabe, auf dem echten Rechner `HIT_DISTANCE: 1.000`)**; Instanzbau, Erzeugen auf dem Heap und Zurückschreiben der kompakten Größe laufen mit dem Wire-Paket ebenfalls durch. Die Schnittstellentabelle ist kein offenes Glied mehr: sie läuft im Pipeline-State, die Sonden melden PASS (siehe Abschnitt 8); offen sind nur 8.16 (ein Dispatch, mehrere Tabellen mit je eigenen Parametern) und die Device-Erzeugung, die nil liefert. Dazu bleibt der Optimierungspunkt, BUILD von der Sofortnachricht auf dem Steuerring zu einer Operation im Kommandofluss zu machen.

## 五、Was jeweils fehlt, um weiterzukommen

| Fähigkeit, die ergänzt werden soll | Wo man ansetzen muss | Schwierigkeit |
| --- | --- | --- |
| Metal-4-Raytracing | der Build-Encoder ist jetzt nutzbar, und mit dem Wire-Paket laufen Instanzbau, Erzeugen auf dem Heap, Erzeugen auf eigenem Buffer und Zurückschreiben der kompakten Größe durch. Es bleiben zwei Dinge: ① BUILD/COPY von der Sofortnachricht auf dem Steuerring zu Operationen im Kommandofluss machen (Gast-`RgfxEncoder` appendiert, Host-`decode` bekommt einen Op-Zweig); ② die Schnittstellentabelle (auf der Host-Seite muss zuerst eine aufrufbare Tabelle und ein SBT-Mapping existieren) | Zeitpunkt: Ein Blit, der im selben Buffer Vertexe füllt, muss vor dem Build laufen, also braucht es am Ende doch den Kommandofluss (heute gleichwertig über den verzögerten Host-Flush). Die Schnittstellentabelle setzt die Kette binary function / function handle voraus |
| Metal-4-Compiler / Pipeline-Mengen | neue Ops: Pipeline-Descriptor → Binärformat, und Serialisierung der Menge | auf der Host-Seite eine zweite Kompilierkette, die mit der klassischen Pipeline-Kompilierung zusammengelegt oder parallel geführt werden muss |
| Zähler / Zeitstempel (`MTL4CounterHeap`) | eine GPU-Zeitstempelabfrage-Op plus `vkCmdWriteTimestamp` auf dem Host | Umrechnung der Zeitdomäne, Layout des Resolve-Buffers |
| ML-Encoder | eine Familie neuer Ops und ein Backend | derzeit völlig leer, keine wiederverwendbare Grundlage |
| sparse / placement sparse | Sparse-Heap auf dem Host plus Seitenmapping-Kommandos | das Videomemory-Modell des QEMU-Devices muss „nicht gemappte Seiten" ausdrücken können |
| Drawable der Metal-4-Queue | eine Op für Präsentationssemantik | muss mit dem klassischen Drawable-Pfad vereinheitlicht werden, sonst gibt es zwei Zeitgeber |

## 六、Wie man das selbst prüft

```sh
# ob diese Klassen wirklich in der Datei stehen
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# ob diese Einstiegspunkte ablehnen
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# welche Arten von Kommandos es im Wire gibt
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# Raytracing: ob Gast-Objektklasse und Erzeugungs-Einstiegspunkte existieren (existieren sie, ist es implementiert)
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# Raytracing: ob der Build-Encoder ein echtes Objekt ist (und keine Ablehnung)
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# Raytracing: wo noch wirklich abgelehnt wird (das sind die Lücken)
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

Findet man nichts, dann fehlt diese Fähigkeit wirklich im Wire; findet man einen Treffer und wird trotzdem abgelehnt, ist sie „noch nicht verdrahtet", und die Tabelle in Kapitel 5 sagt, welche Ebene fehlt.

## Implementierungsstand der Raytracing-Stubs (Stand 2026-12-12)

Alle folgenden Schlüsse stammen aus echten Läufen in einem macOS-Gast auf diesem Rechner, nicht aus Rückschlüssen über erfolgreiche Kompilierung.

### Elemente, die implementiert sind und Laufzeitbelege haben

| Element | Stand | Beleg |
|---|---|---|
| vier Erzeugungs-Einstiegspunkte wie `newAccelerationStructureWithSize:` | echte Objekte | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | echter Encoder (vorher nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | sendet wirklich `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` (Completed) |
| Herkunft der Vertexe im Host `build_triangles` | auf direktes Schreiben der CPU-Bytes umgestellt, weil der Gast-Shared-Buffer kein Gegenstück in Vulkan hat | `HIT_DISTANCE: 1.000` |
| Strahlabfrage `acceleration_structure<>` im Compute-Kernel | echter Treffer | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | sendet eine echte COPY-Nachricht (Wire `0x221`) | bestanden |
| `refit` / `copyAndCompact` | auf vollständigen Neubau / Copy umgestellt | semantisch gleichwertig, nicht optimal |

Trefferprüfung: Strahlenursprung (0.2,0.2,1.0), Richtung (0,0,-1), Dreieck (0,0,0)-(1,0,0)-(0,1,0), also beträgt die geometrische Distanz exakt 1.0, gemessen `1.000`.

### Nicht implementierte Elemente und ihre Gründe

| Element | Grund |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **am 2026-12-12 ergänzt**: nutzt das Vokabular der sichtbaren Tabellen (`_pad` von `FUNCTION_TABLE_CREATE` ist 1 als Art), opake Dreiecks-Einträge nutzen ein Reservierungswort, die Bindung verwendet `FUNCTION_TABLE_SET` wieder. Der Device-Einstiegspunkt bleibt nil (ohne Pipeline-Status lassen sich keine Handles füllen), die sechs Einstiegspunkte auf Pipeline-Ebene laufen alle durch |
| ~~Blit im selben Command Buffer, dann Build~~ | **am 2026-12-12 behoben**: Der Build wird bis nach dem Submit des Buffers verzögert, die Vertexe kommen aus der geräteseitigen Kopie, `mtas_stream` / `stream2` / `stream3` liefern alle `1.000`. Siehe den Abschnitt weiter unten |

### Zweite Messung vom 2026-12-12: vier „Lücken" sind in Wahrheit implementiert

Die vorige Fassung führte Heap-Erzeugung, Erzeugung auf eigenem Buffer, Instanzbau und Zurückschreiben der kompakten Größe als Lücken — ein Schluss, der nur aus dem Quell-Schnappschuss gezogen wurde. Mit dem im Wire wirklich installierten Treiberpaket (2.477.744 B, `Contents/MacOS/reims-graphics`) im Gast erneut ausgeführt, laufen alle vier Punkte durch:

| Element | Gemessene Ausgabe | Schluss |
|---|---|---|
| Instanz-(Top-Level-)Build und Durchlauf | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | echt implementiert: Die TLAS entsteht, und ein Strahl trifft mit `intersector<triangle_data, instancing>` das Dreieck innerhalb der Instanz, die Distanz ist exakt 1.0 |
| Erzeugen auf dem eigenen Buffer der App (`newAccelerationStructureWithBuffer:offset:`) | Selektor vorhanden; `NON_NIL` zurück; Build `OVER_BUFFER_BUILD_STATUS: 4`; `OVER_BUFFER_HIT: 1.000` | echt implementiert: Die Struktur liegt wirklich auf dem App-Buffer, Build und Treffer funktionieren |
| Zurückschreiben der kompakten Größe (`writeCompactedAccelerationStructureSize:toBuffer:offset:`) | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | echt implementiert: Nach der Erzeugung wird die Größe in den Ziel-Buffer geschrieben, der Wert ist die Seitenzahl, die die Struktur belegt |
| Erzeugen auf dem Heap (`MTLHeap newAccelerationStructureWithDescriptor:`) | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | echt implementiert: Der Heap meldet die Größe, man bekommt die Struktur aus dem Heap, und der Build läuft |

Reproduktionskommandos (im Gast, Testquellen in Klammern):

```sh
# Instanzen: mtas_inst.m (BLAS-Dreieck + TLAS mit einer Instanz + Instanzdurchlauf)
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# eigener Buffer / kompakte Größe: mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# eigener Buffer, Build und Treffer: mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# Heap: mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### Die ursprüngliche Lücke: Blit und dann Build im selben Buffer (am 2026-12-12 behoben)

Die ursprüngliche Beurteilung lautete, der Build sei eine Sofortnachricht auf dem Steuerring, also sei die Reihenfolge von Blit und anschließendem Build im selben Command Buffer nicht vertrauenswürdig. Messungen bestätigten die Reihenfolge als Grundursache und **nicht** die Herkunft der Vertex-Bytes: Das Host-A/B (`REIMS_BUILD_NO_CPU_BYTES`, bei dem der Build die Gast-CPU-Abbildung überhaupt nicht anfasst) ergab denselben Schluss, und die Dreiecksregression brach auch nicht.

Die echte Kette bestand aus zwei gleichzeitig falschen Dingen:

- **Der Ausführungszeitpunkt liegt zu früh**: BUILD ist eine Steuerring-Nachricht, der Host übergibt beim Empfang sofort einen Einmal-Command-Buffer und wartet auf den Fence, aber der Blit, der die Vertexe schreibt, steckt noch im Gast-Command-Buffer und wird erst beim `commit` eingereicht. Der Build läuft also immer vor dem Blit und die Struktur enthält nichts.
- **Die Vertexe werden an der falschen Stelle gelesen**: Die CPU-Abbildung des Gast-Buffers wird **von der GPU nie zurückgeschrieben**, deshalb enthält die Abbildung, egal wie spät der Build läuft, die ursprünglichen Nullbytes des Buffers; nur die geräteseitige Kopie ist korrekt, wenn sie spät genug ist.

Die Korrektur (`graphics.rs` plus `decode/mod.rs` plus `rt_platform/acceleration.rs`):

1. Der Flush-Punkt des verzögerten Builds wandert von „vor dem Start des nächsten Command Buffers" auf „nach `finish_command_buffer` dieses Buffers" (also nachdem der Buffer in die Queue eingereicht wurde). Damit liest die Copy des Builds die Bytes, die der Blit des vorigen Buffers geschrieben hat.
2. Die Build-Eingabe nutzt bevorzugt die geräteseitige Kopie und schreibt nur dann CPU-Bytes direkt, wenn in der Gast-Abbildung wirklich Daten stehen (von der CPU direkt gefüllt, nicht alle Null). So stimmen beide Wege — „CPU füllt Vertexe" und „GPU füllt per Blit" — und der Instanzpfad regressiert nicht.
3. Die `dst_access_mask` der Barriere nach der Copy bekommt `SHADER_READ` dazu (die Spec verlangt, dass der Build-Eingabebuffer mit `ACCELERATION_STRUCTURE_BUILD` plus `SHADER_READ` synchronisiert wird), und der CPU-Direktschreibpfad bekommt eine `HOST → ACCELERATION_STRUCTURE_BUILD`-Barriere mit `HOST_WRITE`.

Messung auf dem echten Rechner nach der Korrektur (derselbe exe, 2026-12-12):

| Probe | vor der Korrektur | nach der Korrektur |
| --- | --- | --- |
| `mtas_stream` (Blit→Build im selben Buffer) | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` (Blit separat eingereicht, dann Build) | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` (ein zusätzlicher leerer Buffer) | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` (CPU-Vertexe plus verzögerter Build) | `1.000` | `1.000` |
| `mtas_stream5` (CPU-Vertexe plus Blit eines irrelevanten Buffers) | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | keine Regression |

Das Host-Log passt dazu: vor der Korrektur `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]` (alles Null), nach der Korrektur `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]` (genau jenes Dreieck).

Die verbleibende relevante Lücke ist allein die Schnittstellentabelle. Der Build ist weiterhin über einen verzögerten Flush implementiert und keine Operation im Gast-Kommandofluss; semantisch ist das gleichwertig, kostet aber eine zusätzliche Einreichung, und wenn BUILD künftig in den Kommandofluss wandert, lässt sich diese Verzögerungslogik an zwei Stellen löschen.

### Achtung: Der Quell-Schnappschuss hinkt dem Binärpaket hinterher

Die Gast-Quellen unter `overlay/guest` im Repository sind der 12-08-Schnappschuss, deshalb fehlen Instanz-Zweig, Heap, eigener Buffer und kompakte Größe dort wirklich (genau deshalb hat die vorige Fassung sie als Lücken notiert). Baut man aus diesem Schnappschuss das Treiberpaket neu (`make -j6 bundle`), regressieren die Messungen sogar: `HIT_DISTANCE: -1.000`, auch Dreiecke werden nicht getroffen; installiert man das ursprüngliche Paket wieder, ist es sofort wieder `1.000`. Daraus folgt:

- Fähigkeiten werden am **Binärpaket** gemessen, und das Dokument schreibt die Messungen so, wie sie sind;
- der im Schnappschuss neu ergänzte Instanz-Zweig (`RgfxSerializer::buildAccelerationStructureInstances` plus Encoder-Zweig) ist **ungeprüfter Versuchscode** und weicht von der Paket-Implementierung ab, er zählt nicht als geprüfte Fähigkeit;
- diese Unstimmigkeit lässt sich nur beseitigen, indem man die passenden Gast-Quellen des Pakets findet und ins Overlay übernimmt, und nicht, indem man auf dem alten Schnappschuss weiter patcht.

## 七、Stub-Audit (2026-12-12): jeden Stub gegen „läuft er wirklich?" stellen

Methode: alle `RGFX_UNSUPPORTED` / `return nil;` in `overlay/guest/bundle/src/*.mm` (etwa 270 Stellen) herausziehen, nach Ablehnungstext zu 48 Klassen bündeln und jede Klasse gegen die Kommandos in `wire.rs`, die Zweige in `decode/`, die Backend-Implementierung in `reims-vgpu-vulkan` und die echten Proben stellen. Es gibt nicht zwei, sondern vier Ausgänge:

| Klasse | Beispiel | Urteil |
| --- | --- | --- |
| ① wirklich nicht da | Tensor, Metal-4-Counter-Heap, ML-Encoder, sparse/placement sparse, GPU-seitige loop/conditional, Tile-Pipeline, Pipeline-Mengen, vier Varianten dynamischer Bibliotheken, depth bounds und color attachment mapping (im Wire nicht einmal eine Op) | im Wire wirklich null Kommandos, auf dem Host kein Backend. Der Stub ist richtig |
| ② läuft bereits, nur manche Gast-Einstiegspunkte lehnen noch ab | sichtbare Funktionstabellen: Host setzt `RGFX_FEATURE_FUNCTION_POINTERS` (auf dem echten Rechner `SUPPORTS_FNPTR: 1`), die drei Kommandos `FUNCTION_HANDLE_CREATE` (0x236) / `FUNCTION_TABLE_CREATE` (0x237) / `FUNCTION_TABLE_SET` (0x238) sowie Host `decode::function_table` und Vulkan `RtFunctionTable` existieren alle; auch `+tableOfPipeline:` (`RgfxFunctionTable.mm`) der Gast-Compute-Pipeline baut Tabellen | es ist nicht „fehlt im Host". **Die Setter der Render-Stufen lehnen inzwischen ebenfalls nicht mehr ab**: `RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` reichen alle fünf an `newVisibleFunctionTableWithDescriptor:stage:` (Zeile 1559) weiter und bauen die echte Tabelle für diese Pipeline und Stufe (in 8.1 festgeschrieben). Die Zeile „die Setter der Render-Stufen lehnen noch ab" ist ein 12-08-Stand |
| ③ Schnappschuss hinter dem Wire-Paket | Instanzbau, Erzeugen auf dem Heap, Erzeugen auf eigenem Buffer, Zurückschreiben der kompakten Größe, Schnittstellentabelle außer den übrigen AS-Einstiegspunkten | die Messungen mit dem Wire-Paket laufen alle durch („Zweite Messung"); der Repository-Schnappschuss hat noch Stubs |
| ④ bedingter Stub, keine Lücke | alle 10 Residency-Stellen unter `#if RgfxMakesResidencySets`, 27 `kNoMeshes`-Stellen als Wache „dieser Encoder hat keine Mesh-Pipeline", `function pointers, where the host makes none` entscheidet `supportsFunctionPointers` | Plattformzweig oder Vorprüfung, nicht als fehlende Implementierung melden und nicht nachbauen |

Beim Audit gefunden und bereits behobene **Scheinlücke**: Das Gast-`supportsRaytracing` antwortete weiterhin NO — der Host `rt_platform/answers.rs` nagelte `Some(false)` fest, obwohl die Beschleunigungsstrukturen längst durchgingen. Messung auf dem echten Rechner (vor der Korrektur):

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- Scheinlücke: Strukturen werden gebaut und getroffen, das Fähigkeitsbit sagt aber nein
DEVICE_INTERSECTION: NIL      <- Device-Einstiegspunkt weiterhin nil (Metal baut Tabellen im Pipeline-Status), Pipeline-Ebene läuft
```

Der Device-Einstiegspunkt `newIntersectionFunctionTableWithDescriptor:` bleibt nil: Ohne Pipeline-Status lassen sich die Handles dieser Stufe nicht füllen, aus demselben Grund wie bei den sichtbaren Tabellen auf Device-Ebene. Die echten Tabellenerzeugungs-Einstiegspunkte sind die auf dem Pipeline-Status und liefen am 2026-12-12 alle durch, siehe „八" am Ende.

Die Korrektur betrifft zwei Stellen, und eine allein wirkt nicht:

1. `rt_platform/answers.rs`: `raytracing` in `Facts` aufnehmen, den Wert danach bestimmen, ob `VK_KHR_acceleration_structure` nach der Erzeugung des RT-Devices wirklich aktiv ist (nur wahr, wenn es in `device.extensions()` steht), und das festgenagelte `Some(false)` in `supports_raytracing` von `identity` auf diesen Wert umstellen, dazu einen Unit-Test.
2. `lane()` in `graphics/device_info.rs`: Dort wurde `supports_raytracing` (und `supportsRaytracingFromRender`, `primitiveMotionBlur` und so weiter) **erneut auf `Some(false)` gezwungen**, was ein konservativer Kompromiss der frühen Versuchsphase war. Genau deshalb wirkt die erste Stelle allein nicht — vor der Korrektur stehen im Host-Log zwei Zeilen, wahr und falsch:

```
REIMS_RT: acceleration_structure_enabled true        <- die Plattform rechnet richtig
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- das 13. Bit (supportsRaytracing) wird von lane() wieder auf 0 gesetzt
```

Nach dem Entfernen von `supports_raytracing` aus der Zwangsliste:

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- 13. Bit 1, 14. Bit (Funktionszeiger) 1
Gast-Probe: SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender` blieb damals auf false: Ob ein Fragment-Shader Strahlen wirft, war noch nicht gemessen, und mit einer Probe würde man es umdrehen (**inzwischen umgedreht: nach der Fragment-Probe `fragrt.m` PASS am 2026-12-13 auf `true` geändert, siehe 8.12**). Regression: `mtas_stream`, `mtas_query` und `mtas_inst` liefern nach der Korrektur weiterhin `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN`, keine Regression. Dieser Punkt ist wichtiger als das Füllen eines Stubs: Apps fragen meist zuerst `supportsRaytracing` und gehen bei NO direkt auf den Rasterpfad, sodass die dahinterliegende Raytracing-Implementierung gar nicht zum Zug kommt.

Auch bei den Funktionszeigern muss man klarstellen: Dass `newVisibleFunctionTableWithDescriptor:` auf dem **Device** nil liefert, folgt Metal selbst (dieser Einstiegspunkt ist dort abgekündigt, Tabellen baut die Pipeline) und ist keine Host-Lücke; was wirklich Tabellen baut, sind die Einstiegspunkte auf `MTLComputePipelineState`, und die sind implementiert.

Auf dem echten Rechner wurde auch die Schnittstellentabelle ergänzt (2026-12-12, siehe „八" am Ende): Erzeugungs-Einstiegspunkte auf Pipeline-Status-Ebene, das Vokabular, Einträge für opake Dreiecke und die Bindung in allen fünf Render-Stufen plus Compute-Encoder existieren, die Probe auf dem echten Rechner meldet `RESULT: PASS`. Was noch nicht geht, sind benutzerdefinierte Intersectoren für Box und Curve (`setFunction` kann nur das Vokabular füllen, das Dreiecke akzeptieren, und die Übersetzungsschicht behandelt Box-/Curve-Schnitt weiterhin als `not_implemented`) und das **Lesen** eines Slots sichtbarer Funktionstabellen in einem Render-Shader (die Übersetzungsschicht sieht `DrawInput { cause: Slot }`). Beide Grenzen stehen mit Messbelegen in „八".

## 八、Schnittstellentabelle und sichtbare Tabelle im Render: Messungen nach dem Ergänzen (2026-12-12)

In den vorigen Abschnitten wurde „Schnittstellentabelle" als die letzte echte Lücke geführt. Dieser Abschnitt ist der Stand nach dem Ergänzen. Das Ergebnis zuerst: **Objekt, Vokabular, Einträge für opake Dreiecke und die Bindung in allen fünf Render-Stufen plus im Compute-Encoder laufen durch, die Probe auf dem echten Rechner meldet PASS.** Auch die sichtbare Tabelle in der Render-Stufe lässt sich erzeugen, mit Handles füllen, binden und einreichen. Was weiterhin nicht geht, sind nur zwei Dinge, und beide liegen in der vendored Übersetzungsschicht, nicht in einem Gast-Stub: benutzerdefinierte Intersectoren (Box/Curve) und „ein Render-Shader liest einen Slot der sichtbaren Tabelle".

### 8.1 Was geändert wurde

Auf der Gast-Seite (Quellen des auf dem echten Rechner installierten Pakets, `~/r/guest/bundle/src`):

| Datei | Änderung |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | `RgfxIntersectionFunctionTable` neu (`MTLIntersectionFunctionTable`): `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` und die Range-Form; `gpuResourceID` / `allocatedSize` / `resourceOptions` werden aus der create-Antwort gefüllt. `setBuffer:offset:atIndex:` und `setBuffers:` schreiben nur einmal ins Log und senden nichts hinaus (auf dem Host gibt es keinen Pfad für Intersect-Argumente) |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable` (dasselbe `FUNCTION_TABLE_CREATE`, `_pad` ist 1 als Art), `setFunctionTableEntriesOpaque` (Eintrags-ID `0xFFFF…FFFF`, also „ID ohne Handle") |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:` von `RGFX_UNSUPPORTED("ray tracing")` auf echte Tabellenerzeugung (Stufe 0) |
| `RgfxRenderPipelineState.mm` | die fünf `newXxxIntersectionFunctionTableWithDescriptor:` und `newIntersectionFunctionTableWithDescriptor:stage:` von Device-Weiterleitung/nil auf Erzeugung für diese Pipeline und die jeweilige Stufe; die fünf `xxxFunctionHandleWithFunction:` von leer auf Weiterleitung an `functionHandleWithFunction:stage:`; die fünf `newVisibleFunctionTableFromXxxStageWithDescriptor:` von Device-Weiterleitung (das Device gibt immer nil) auf Weiterleitung an die Stufen-Variante dieser Pipeline |
| `RgfxCommandObjects.mm` | 2 Stellen im Compute-Encoder plus je 2 in den fünf Render-Stufen (einzeln und als Range) für `setIntersectionFunctionTable(s)` von leer auf echtes Senden von `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)`: Vokabular und Bindungsbedeutung von Intersect- und sichtbarer Tabelle sind vollständig identisch |

Auf der Host-Seite:

| Datei | Änderung |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX` neu, mit dem Kommentar, dass ein opaker Dreiecks-Eintrag kein Handle ist |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set` von „eine Nachricht, ein `set_functions`" auf Aufteilen in Läufe gleicher Art: Handle-Läufe gehen an `set_functions`, opake Läufe an `set_opaque_triangles`, Ranges laufen stückweise weiter |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | `set_opaque_triangles(range)` im Trait ergänzt, mit dem Hinweis „Reservierungswort, Dreieckskandidaten werden unverändert übernommen" |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | Implementierung: Liegt `range.location` über 32 Bit, wird es als `u32::MAX` gemeldet, und was außerhalb des Bereichs liegt, wird über die Ablehnung von rt gezählt (`RtRefusal`) |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | Fake-Implementierung: Einträge wandern von `set` in die `opaque`-Menge, außerhalb des Bereichs wird nichts gesetzt |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `set_opaque_triangle(index)` und `set_opaque_triangles(first, count)` an `VisibleFunctionTable` ergänzt, mit `FunctionHandle::RESERVED_WORD` (passend zum Vokabular-Layout in `bind/table.rs`) |

### 8.2 Probe auf dem echten Rechner (Paket, exe 256.009.216 Bytes)

Schnittstellentabelle (`mtas_itable`, ein Compute-Pipeline plus ein Render-Fragment-Stage, je 4 Einträge, opak und nil gefüllt, an Buffer 0 gebunden, Dreieck gezeichnet):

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

Sichtbare Tabelle in der Render-Stufe (`mtas_vftbind`: Handle über `functionHandleWithFunction:stage:` holen → sichtbare Fragment-Tabelle erzeugen → `setFunction:atIndex:` → an Buffer 0 binden → Dreieck zeichnen):

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 Die damals zwei offenen Punkte und ihre Belege (der zweite wurde in 8.15 behoben)

1. **Benutzerdefinierte Intersectoren (Box/Curve).** Das Vokabular der Tabelle ist nutzbar und die Bindung läuft, aber die Übersetzungsschicht behandelt Box-/Curve-Schnitt weiterhin als `Unsupported::not_implemented(Feature::IntersectionFunctionTable)` (`intersection_candidates` und `select_table` in `vendor/metal2vulkan/.../lower/raytracing/mod.rs`): akzeptiert wird nur die Form „jeder Leser liest in einem intersect-Aufruf ausschließlich diese Tabelle". Ausdrückbar ist derzeit die Metal-Hälfte „Dreieckskandidaten werden unverändert übernommen", benutzerdefinierte Box-/Curve-Intersectoren warten auf das Backend.
2. **Ein Render-Shader liest einen Slot der sichtbaren Tabelle.** Erzeugung, Handles, Bindung und Einreichung laufen alle durch (PASS im vorigen Abschnitt), aber ein Fragment-Shader, der die Tabelle wirklich als Eingabe liest, wird von der Übersetzungsschicht abgelehnt:

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

Im selben Lauf kommt `RENDER_PIPELINE: OK`, `COMMIT: COMPLETED`, wenn der Shader das Tabellenargument weglässt und nur die Bindung stehen lässt. Die Grenze ist klar: **Tabellenobjekt und Bindung in der Render-Stufe sind implementiert, das Lesen der Tabelle scheitert am Render-Eingabe-Slot der Übersetzungsschicht.**

*（Nachtrag 2026-12-14: Dieser Punkt ist **bereits behoben**, siehe 8.15 — die Runtime setzt Render-Eingaben nicht mehr nur für gewöhnliche Buffer mit `kind == BufferKind::Buffer`. Der Absatz oben und der Fehlertext bleiben als Historie stehen; man sollte daraus nicht schließen, dass „ein Render die Tabelle nicht lesen kann".）*

Intersect-Argumente (`setBuffer:offset:atIndex:`) erzeugen auf der Gast-Seite nur eine Logzeile und senden nichts: Auf dem Host gibt es keinen Pfad für Intersect-Argumente, und Senden würde abgelehnt. Das offen hinzuschreiben ist besser als zu tarnen.

### 8.4 AIR-Frontend für benutzerdefinierte Intersectoren (Abend des 2026-12-12, Commit `71a19d3`)

Vorher kam MSL mit Intersect-Funktionen nicht einmal durch den AIR: Der Decoder von `metal2vulkan-air` scheiterte in der ersten Metadatenstufe, und `air.intersection` stand nicht in der bekannten Schlüsselliste von `abi/module.rs`.

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

Jetzt geht es durch: `air.intersection` wird als `Named::Intersection` erkannt, pro Eintrag werden Funktion, Kandidatentyp (bestimmt über die Tags `air.bounding_box` / `air.triangle` / `air.curve`) und Argumentzahl gelesen und in `AirAbi::intersection_functions` abgelegt sowie über den Symbolnamen im Library-Funktionseintrag registriert (`EntrySource::Intersection` geht über `FunctionSource::Visible`). Gegen echte AIR geprüft:

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5` entspricht exakt `origin / direction / min_distance / max_distance / primitive_id`, also der WWDC20-Entfaltung, ohne zusätzlichen Bindungsbuffer. Intersect-Funktionen tragen außerdem einen Namen (beim Decodieren aus dem Symbol geholt). In `Entry` ist `intersector: Tabelleneintrags-Vokabular → Funktion` hinzugekommen, und die Dispatch-Implementierung nutzt es direkt. Beim Lowering ist keine eigene Tabelle nötig.

**Das ist der Stand „dekodiert und registriert", nicht „trifft".** Die Laufzeit-Dispatch ist noch keine Zeile geschrieben, das Verhalten ist genau wie in 8.3. Die Position des Dokuments bleibt unverändert. Um es wirklich laufen zu lassen, braucht es drei Dinge:

1. In `lower/raytracing/emit.rs` überspringt `traverse()` AABB-Kandidaten (Typ 1) derzeit noch. Stattdessen den Kandidatenkasten holen, den Intersector aufrufen, und wenn er annimmt, `OpRayQueryGenerateIntersectionKHR(t)` ausgeben.
2. Der Intersect-Aufruf muss in der canon-Schicht synthetisiert werden — `intersect()` ist ein Intrinsic, AIR hat keinen Tabelleneintrag-Indirektaufruf, und der „indirekten Aufruf umschreiben"-Weg von `devirt` ist leer. `link.rs` hat mit `Candidate { word, def }` und `LinkedName.handle` die „Tabelleneintrags-Vokabular → importierte Funktion"-Zuordnung vorbereitet; was fehlt, ist die Erzeugung von Block, Aufruf und Rückgabewertauswahl.
3. Intersect-Funktionen, die zusätzliche Buffer lesen (`setBuffer:offset:atIndex:`), sendet die Gast-Seite noch nicht hinaus, und auf dem Host gibt es keinen Pfad.

Das ist die exakte Form der heutigen Lücke: **nicht „das AIR-Frontend hat überhaupt keine Intersect-Funktionen", sondern „das Frontend ist da, die Dispatch fehlt"**. Auch die Herkunft des AIR gehört hierher: Im Gast gibt es keinen `metal`-Kommandozeilencompiler, und die Serialisierung über `MTLBinaryArchive` liefert nur eine leere Datei mit 102 B. Nutzbar ist das private SPI derselben Ebene, `-bitcodeData` (zwei Zeilen der Probe: Protokolldeklaration, dann `[(id<SPIProbe>)fn bitcodeData]`).

### 8.5 Signatur des Intersectors dekodiert, der Restbereich der Dispatch wird kleiner (spät am 2026-12-12, Commit `6ebc59b`)

Damit die Dispatch einen Intersector aufrufen kann, muss sie zuerst dessen Signatur kennen. Apples Bounding-Box-Signatur hat fünf feste Argumente in fester Reihenfolge, das Ergebnis ist eine Struktur mit `accept_intersection` und `distance`. Diese Angaben sind jetzt keine „so steht es in der Doku"-Notiz mehr, sondern Daten aus dem Code: `abi::IntersectionFunction::layout()` liefert aus Art und Argumentzahl einen `Vec<IntersectionParam>` (`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`) und ein `IntersectionResult { accept, distance }`; für Triangle, Curve und alles unter fünf Argumenten kommt einheitlich `None` (die werden weiterhin abgelehnt, mit falschen Argumenten darf man nicht aufrufen). Gegen den echten Rechner geprüft: `box_isect.air` liefert `params=5`, `layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`, drei Unit-Tests grün.

Nebenbei wird ein Satz der vorigen Fassung geraderückt: **Auf der SPIR-V-Seite gibt es den „zweite Funktion kompilieren"-Weg tatsächlich**, er fehlt nicht. `kept_routine(ret)` in `spirv/builder/module.rs:984` ist für Funktionen gedacht, die das Lowering einmal definiert und an mehreren Stellen aufruft (derzeit nutzen ihn texel-/sampling-Emulationen), `param(ty)` in `function.rs:339` hängt Argumente an, `call(func, args)` in `ops/memory.rs:191` kann `OpFunctionCall` ausgeben. „Im selben Modul eine Funktion mit fünf Argumenten und Rückgabe `{accept, distance}` anlegen und in `traverse` aufrufen" geht auf der Builder-Ebene also durch.

Was wirklich bleibt, ist ein einziger Punkt, und der Bereich ist kleiner als zuvor: **den AIR-Body des Intersectors selbst in diese Routine kompilieren**. Derzeit nimmt `emit_module` in `lower/emit.rs:1645` nur `e.module.func(e.func)` (den Body des Einstiegspunkts), `EmitCx::for_new_function` (`emit.rs:288`) ist „Wrapper-Funktion desselben Bodys, gleicher Entry, gleicher Plan" und kann nicht auf einen anderen AIR-Funktionskörper umschalten. Auch `Entry` (`canon/mod.rs:234`) baut für genau eine Einstiegsfunktion den ganzen Kanonisierungsapparat (`ep`, `cfg`, `dom`, `structs`…), für eine zweite gibt es ihn nicht. Der minimale Schnitt für die Dispatch-Implementierung ist daher: **canon muss auch für Nicht-Einstiegsfunktionen eine lowerbare Einheit liefern können**, das Lowering kompiliert sie über `kept_routine`, und zuletzt werden der AABB-Zweig in `traverse` und `GenerateIntersection` verbunden. Das bleibt eine Änderung an der Kernschicht und ist nicht in ein paar Zeilen erledigt, aber die Grenze ist klar und nicht mehr der Zustand „man weiß nicht, ob es geht".

### 8.6 Signatur wirklich aus dem AIR lesen und `Stage::Intersection` durchlassen (2026-12-12)

8.5 sagte „`layout()` liefert aus Art und Argumentzahl die fünf Argumente" und das war eine **Vermutung**: Die Zahl stimmt, die Art stimmt, die Reihenfolge war eine Annahme aus Apples Doku. Jetzt wird **wirklich gelesen**: Die fünf Argument-IDs und die Ergebnisfelder stehen in der Kindliste des `!air.intersection`-Knotens (die Ergebnisliste zuerst: `air.accept_intersection`, `air.distance`; danach die Argumentliste: `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id`, jeweils mit `air.arg_type_name`, `air.arg_name`, `air.arg_unused`). Diese Angaben stehen **nicht** in den Funktionsargument-Attributen — liest man zuerst die Attribute, bekommt man gemessen `attrs=[]`, und die Annahme der vorigen Fassung hatte keine Datengrundlage.

Die Korrektur: `intersection_signature()` in `abi/module.rs` folgt diesem Knoten und schreibt `params_roles` und `result` in die `IntersectionFunction`; `layout()` gibt nur dann `Some` zurück, wenn die ersten fünf IDs genau Apples fünf sind und die Reihenfolge stimmt; Umsortierung, fehlende ID, fehlender Tag ergeben einheitlich `None` (weiterhin ablehnen, damit nicht mit falschen Argumenten aufgerufen wird). Gemessen liefert `box_isect.air` `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, drei neue Unit-Tests (Umsortierung abgelehnt, fehlender Tag abgelehnt, vier Argumente abgelehnt) decken jeden Punkt ab.

Zugleich ist `Stage::Intersection` wirklich in die ABI gewandert: auf der `metal2vulkan-air`-Seite an zwei Stellen `stage_bit` (gehört zu keinem Stufenbit, gibt 0 zurück) und `max_total_threads` (`None`); auf der `metal2vulkan`-Seite an fünf Stellen (Reflexion abgelehnt, `Payload`-Slot abgelehnt, `library::FunctionStage::Intersection`, die Variante gab es schon mit TYPE 6, `memory::static_root::stage_of` gibt `Result` zurück und Aufrufer lehnen ab, `stage_io::plan` mit leerem Stufen-Basisblock). Kompilierung `EXIT=0`, insgesamt 617 passed / 1 failed (der einzige Fehler ist der alte Fall eines fehlenden `metal2vulkan-validation/.../engine`-Fixture-Verzeichnisses, unabhängig von dieser Änderung).

**Dieser Schritt ändert das Laufzeitverhalten nicht**: Intersect-Funktionen lehnen weiterhin einheitlich in `lower/raytracing/mod.rs:1265` ab (`Feature::IntersectionFunctionTable`), keine Zeile ist getarnt. Nur die Frage „woher kommen die Argumente, was ist das Ergebnis, ist es eine kompilierbare Einheit" wurde von Vermutung auf gemessene Daten gestellt.

### 8.7 Grundlage der Dispatch: der Intersector wird „zweite kompilierbare Funktion desselben Moduls" (2026-12-12)

Der eine Satz, den 8.5/8.6 stehen ließen, war „`emit_module` kompiliert nur einen Einstiegspunkt-Body". Gelöst mit drei Handgriffen:

1. **canon-Seite**: `Entry::function_entry(func, ep)` (nahe `canon/mod.rs:337`) liefert eine Sicht auf dieselbe Modul-Menge, mit denselben structs/samplers/facts, aber `func`/`dom` nur für den `func`-Body neu berechnet, als eigenständig lowerbare Einheit. Die alte Invariante „ein Modul hat genau eine Definitionsfunktion" wird **nicht angetastet** — sie gilt für den `Entry`-Aufbau, nicht für Sichten.
2. **select-Seite**: `Plan` bekommt `intersector: Option<Intersector>` (`intersector = def` plus Intersect-`EntryPoint` plus eigener `Plan`). `select()` lässt nach dem Einstiegsplan rekursiv `select` auf die Funktion laufen, auf die `e.intersector` zeigt, und legt den zweiten `Plan` in einer `Box` ab. Die Rekursion läuft nicht im Kreis: `function_entry` setzt `intersector` der Sicht auf `None`.
3. **emit-Seite**: `emit_module` strukturiert nach `declare()` und vor der Einstiegsfunktion über `emit_intersection_function()` den zweiten Body als SPIR-V-Funktion, ruft `finish()` auf und legt die `FuncId` in `EmitCx::intersector` ab. Der `traverse` der Einstiegsfunktion holt die aufgerufene Funktion später von dort. Der Aufgerufene wird zuerst kompiliert und der Aufrufer danach, damit die `UnfinishedFunction`-Beschränkung des Builders nicht greift; `declare()` sind Modul-Deklarationen (Typen, Globals, gemeinsame Routinen), beide Funktionen teilen sie und deklarieren nichts doppelt.

Stand: `mtv-check.sh` EXIT=0, alle air-Tests 617 passed / 1 failed (der einzige Fehler ist der alte Fall fehlender validation-Fixtures). **Das Laufzeitverhalten ist weiterhin in keiner Zeile geändert**: `lower/raytracing/mod.rs:1265` lehnt unverändert einheitlich ab, und der AABB-Zweig in `traverse` committet unverändert nicht, sodass auch nach dem Zusammenbau kein falsches „sieht aus, als ob es unterstützt wird" entsteht.

Drei Dinge bleiben, und die Grenzen sind konkret:

1. **Die Signatur des Intersectors ausgeben.** Die `OpFunctionParameter` des Einstiegspunkts sind derzeit nur Bindungen (Buffer/Texture/AS). Die fünf Argumente des Intersectors sind **Wertargumente** (`vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`) und die Rückgabe ist `{ bool accept, float distance }`. `ParamRole::IntersectionArgument(_)` ist im Lowering nur mit `LowerFamily::RayTracing` verbunden, „als Funktionsargument ausgeben" ist nicht implementiert und muss ergänzt werden.
2. **Der Aufruf aus dem Kandidaten.** Der AABB-Zweig in `traverse()` holt `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)` als `primitive_id`, ruft mit `origin/direction/tmin/tmax` der Query `EmitCx::intersector` auf und gibt, wenn `accept` wahr ist, `OpRayQueryGenerateIntersectionKHR(distance)` aus und geht auf `Proceed`.
3. **Die Ablehnung freigeben.** `refuse(Feature::IntersectionFunctionTable)` in `lower/raytracing/mod.rs:1265` auf „wenn `plan.intersector` existiert, durchlassen" umstellen.

Ein Prüfergebnis gehört dazu, um Umwege zu vermeiden: **Die Primitive-ID eines AABB-Kandidaten ist erhältlich.** Die Regel für `OpRayQueryGetIntersectionPrimitiveIndexKHR` aus `SPV_KHR_ray_query` ist eindeutig — undefiniert nur, wenn `ProceedKHR` nicht true zurückgibt —, und wie `GetIntersectionBarycentricsKHR` / `FrontFaceKHR` verlangt sie nicht zusätzlich, dass der Kandidatentyp Triangle ist. „Die `primitive_id` eines Bounding-Box-Intersectors aus `Candidate` holen" ist auf Vulkan-Seite also zulässig, dieser Weg ist möglich. Man muss nicht auf „in eine eigene Traversierung inline einbauen" umschwenken.

### 8.8 Alle drei Restpunkte erledigt: Signatur, Aufruf aus dem Kandidaten, Ablehnung entfernt (2026-12-12)

Die drei Punkte aus 8.7 wurden noch am selben Tag alle festgeschrieben. Einer nach dem anderen:

1. **Signaturausgabe** (`emit_intersection_function` in `lower/emit.rs`). Der Intersector wird nicht mit `mb.function(void)` ausgegeben, sondern mit echter Signatur: fünf `OpFunctionParameter` für `vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`, Rückgabe `OpTypeStruct` für `{ bool accept, float distance }`. Die Argumente werden in der AIR-Reihenfolge `Value::Arg(0..4)` in `EmitCx` gehalten, und der Funktionskörper liest diese fünf Werte. Eins zu eins zu den fünf Operanden der Aufrufstelle.
2. **Aufruf aus dem Kandidaten** (`traverse` in `lower/raytracing/emit.rs`). In der Schleife kommt nach dem Dreiecks-Commit ein Schritt dazu: Wenn der Kandidatentyp eine Bounding Box ist (`OpRayQueryGetIntersectionTypeKHR` == 1), wird `OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)` zur `primitive_id`, der Intersector mit `origin/direction/tmin/tmax` der Query aufgerufen, über `composite_extract` `accept` und `distance` geholt, und bei wahrem `accept` `OpRayQueryGenerateIntersectionKHR(distance)` ausgegeben, danach wie bisher `Proceed` für die nächste Runde.
3. **Ablehnung entfernt** (`lower/raytracing/mod.rs`). Der Wächter für Tabellenargumente geht von „wenn Intersect-Kandidaten, dann einheitlich ablehnen" auf „durchlassen, wenn der Plan eine aufzurufende Intersect-Funktion hat (`cx.entry.intersector.is_some()`), oder wenn es eine Nicht-Kandidaten-Tabelle gibt", und lehnt nur ab, wenn die Tabelle bleibt und keine aufrufbare Funktion da ist.

Dazu kommt ein **Aufruf-Gate**, das verhindert, „dass die Tabelle eine andere Funktion gebunden hat, aber der eigene Intersector aufgerufen wird": `Intersector` bekommt `word` (das `FunctionHandle`-Vokabular, mit dem der Tabelleneintrag ihn auswählt), `EmitCx::intersector_word` trägt es auf die Ausgabeseite. Der Bounding-Box-Zweig liest zuerst über den `InstanceShaderBindingTableRecordOffset` des Kandidaten das Tabelleneintrags-Vokabular und ruft **nur bei Gleichheit mit diesem `word`** auf. Leere Tabelle, nicht gebundene Tabelle, leerer Eintrag, das Reservierungswort für opake Dreiecke (1) und das Vokabular einer anderen Funktion rufen alle nicht auf, und der Kandidat folgt den Dreiecksregeln. So entscheidet der Tabelleninhalt zur Laufzeit, „ob aufgerufen wird", und nichts wird zur Kompilierzeit vorgetäuscht.

Neue SPIR-V-Fläche: `RayQueryInst::Generate { query, t }` (`OpRayQueryGenerateIntersectionKHR` = 4475), `builder::ops::ray::ray_query_generate`, Serialisierungswertliste und `Write::Pointer`-Zweig; in `spv.rs` fällt das `#[cfg(test)]` bei 4475 weg (und der zugehörige `Debug for Op`-Arm muss mit weg, sonst ist der Match im Nicht-Test-Build nicht erschöpfend).

**Prüfung auf diesem Rechner** (hier fehlen validation profiles, die Ebene „kompiliert wirklich einen Einstiegspunkt" wird also nicht erreicht, deshalb bis zur Strukturebene):

- `mtv-check.sh` EXIT=0 (`cargo check -p metal2vulkan -p metal2vulkan-air` sauber).
- alle air-Tests, 619 Stück: 617 passed / 1 failed / 1 ignored. Der einzige Fehler ist der alte Fall `container::tests::committed_air_fixtures_parse_and_link` wegen fehlender `metal2vulkan-validation/fixtures`, unabhängig von dieser Änderung.
- die drei `engine_intersector` in `metal2vulkan` laufen alle durch, aber ohne profiles werden sie **ausdrücklich übersprungen** und nicht als Beleg verwendet.

**Was an „wird wirklich aufgerufen" noch fehlt**: Ausgabeseite und Tabelleneintrags-Gate sind durch. Damit zur Laufzeit ein Vokabular zum Lesen da ist, muss „dieses `word` wirklich in der Tabelle stehen" — das Gast-`MTLIntersectionFunctionTable setFunction:atIndex:` läuft über `FUNCTION_TABLE_CREATE` der sichtbaren Tabelle plus `function_table_set`, und geschrieben wird das Vokabular des `FunctionHandle`. Der Host-`RtFunctionTable` umschließt `rt::VisibleFunctionTable`, und beide Ketten sind sich im Vokabular-Layout einig (`pipeline::table::FunctionHandle`). Der nächste Schritt ist daher eine Probe auf dem echten Rechner: Im Gast einen Kernel mit `[[intersection(bounding_box)]]` kompilieren, über `functionHandleWithFunction:` den Handle dieser Intersect-Funktion holen, mit `setFunction:atIndex:0` an die Intersect-Tabelle binden und mit `intersect()` einen Strahl auf eine reine Bounding-Box-Struktur werfen, dann prüfen, ob das Host-Log und der Rücklesewert wirklich `OpRayQueryGenerateIntersectionKHR` erreichen. Bis diese Probe besteht, wird dieser Punkt nicht als „bestanden" geschrieben.

### 8.9 Erster Punkt geschlossen: Box-Intersector trifft echte AABB-Primitive (2026-12-13)

Dieser Abschnitt behandelt eine Sache: **Ein benutzerdefinierter Intersector (Bounding Box) trifft das AABB-Primitiv selbst, und die bidirektionale Probe ist der Beleg. Es ist kein Ersatz über eine Dreieckshülle.**

**1) Die alte Aussage „AABBs lassen sich nicht in die BVH legen" wird zurückgezogen.** Mit aktivierter Validierungsschicht (`VK_LAYER_KHRONOS_validation`) kam das echte Problem heraus: `VK_KHR_acceleration_structure` war aktiv, aber das erforderliche `VK_KHR_deferred_host_operations` fehlte (VUID `01387`). Nach dem Ergänzen entstehen AABB-Strukturen und werden durchlaufen. Die Probe `OUT_CANDIDATE_TYPE=1.0` (SPIR-V-Kandidatenaufzählung AABB=1) heißt: **Der Box-Kandidat ist wirklich in der BVH und im Shader sichtbar.** Der blockierende Punkt war nicht der Aufbau, sondern die Kandidatenbehandlung im Shader.

**2) Die Grundursache sind zwei Stellen, beide im Kandidatenpfad.** Für AABB-Kandidaten wurde `OpRayQueryConfirmIntersectionKHR` aufgerufen (das ist nur für Dreieckskandidaten zulässig, ein AABB-Kandidat verlangt `OpRayQueryGenerateIntersectionKHR(distance)`). `traverse()` verzweigt jetzt nach Kandidatentyp: Box → `distance` des Intersectors erzeugt den Schnitt, Dreieck (die Hülle aus `REIMS_BOX_AS_HULLS`) → weiterhin confirm. Zusätzlich war der Geometrieslot `OPAQUE`, sodass opake Box-Treffer die Traversierung selbst abschlossen und der Shader den Kandidaten nie sah. Jetzt ist die Vorgabe nicht-opak, und Box-Treffer gehen an den Intersector; `SkipAABBs` folgt auch nicht mehr „fest auf 0", sondern `geometry_cull` und gibt wirklich aus.

**3) Warum Box und Dreieck nicht in dieselbe BLAS können.** `VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` verlangt, dass die `geometryType` aller Untergeometrien übereinstimmen, Mischen ist unzulässig (die Größenabfrage jenes Laufs war ein unzulässiger Wert und taugt nicht als Beleg). Auf der AABB-Route sind Boxen die einzige Geometrie.

**4) Die Standardroute, bidirektionale Probe (exe 256.324.608 Bytes, Gast-Bundle 2.491.488 Bytes, ohne `REIMS_AABB_*`-Schalter).** Im selben MSL wurde nur die `accept`-Konstante des Intersectors auf `true`/`false` umgesteckt:

- `-DSIDED=1`: `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`.
- `-DSIDED=0`: `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`, `RESULT: PASS`.
- Dreiecksregression (`tri.m`): `D=2.0000 prim=0.0 kind=1.0 geom=0.0`, `TRIANGLE_HIT: OK`.

**5) Warum diese zwei Läufe Selbstbeweis und nicht Beleg sind.** Die Trefferdistanz `1.000000` ist die im Intersector geschriebene Konstante `distance = 1.0` und nicht die geometrische Distanz der Boxoberfläche (die Box hat z∈[0,1], der Strahl startet bei z=-2, die Oberfläche müsste 2.0 oder 3.0 melden). Die Distanz kann nur aus dem Rückgabewert des Intersectors kommen, was heißt: Er wurde wirklich aus dem Kandidaten aufgerufen und seine Antwort wurde als Treffer eingereicht. `OUT_CANDIDATE_TYPE=2.0` ist Metals `intersection_type::bounding_box`, der eingereichte Schnittpunkt ist also eine Box und kein Dreieck. Auf der Ablehnungsseite genügt derselbe Baum, derselbe Strahl, dieselbe Tabelle mit umgesteckter Konstante, und der Treffer ist 0 — das Ergebnis wird vom `accept` des Intersectors bestimmt.

**6) Was noch fehlt (keine Tarnung).** Die Signaturmodellierung für Dreiecks-/Curve-Intersectoren (`abi::IntersectionFunction::layout()` liefert für Triangle/Curve weiterhin `None`), der Buffer-Pfad der Intersect-Funktion selbst (das Gast-`setBuffer:offset:atIndex:` loggt weiterhin nur), `supportsRaytracingFromRender` weiterhin `false`, die Objektebene der Tabellensemantik — vier Punkte offen. Die Hüllenroute bleibt als ausdrücklicher Rückfall (`REIMS_BOX_AS_HULLS`); auf dieser Route ist die `primitive_id` die Rückfaltung „Hüllendreiecksnummer → Boxnummer" über `/12`.

### 8.10 Zweiter Punkt geschlossen: eigener Buffer-Pfad der Intersect-Funktion (2026-12-13)

Eine Sache: **Ein Buffer, den `MTLIntersectionFunctionTable setBuffer:offset:atIndex:` im Gast an die Tabelle bindet, lässt sich im `[[buffer(0)]]` des Intersectors wirklich lesen, nicht nur loggen.**

**1) Die Kette.** Gast-`RgfxFunctionTable.mm::setBuffer:offset:atIndex:` → Kommando `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (Nr. 578. Die ursprüngliche Nummer 772 wird von der Eintrittsschranke des Kexts abgelehnt, sie muss im Bereich 513..751 liegen) → Kext-`rgfxSubmitAdmitted` → Host-`decode/function_table.rs::function_table_set_buffer` → das Tabellenobjekt merkt Buffer/Offset unter dem Index → der Übersetzer weist dem eigenen Buffer-Argument des Intersectors den synthetischen Slot 30 zu (`INTERSECTOR_ARGUMENT_SLOT_BASE`, von 30 abwärts, muss `< BUFFER_SLOTS=31` sein) → beim Dispatch wird der Argumentbuffer der Tabelle an Slot 30 gebunden → der Shader liest `scale[0]`.

**2) Die drei Stellen, die wirklich blockierten.** Die Platzierung im Push-Merge (der Speicherplan des Intersectors läuft über `Stage::Intersection`, und `push::window` gibt für diese Stufe `(0,0)` zurück, sodass alle Felder in den Argumentblock überlaufen: „die Argumentblockadresse lesen" liest dann zuerst die Argumentblockadresse, also rekursiv sich selbst. Behoben durch Zusammenlegen der Intersector- und Kernelfelder in eine Platzierung und Herausfiltern von `ArgumentTableAddress`). Die Runtime lehnt die Platzierung von `Stage::Intersection` ab (`metal2vulkan-runtime/src/pipeline.rs`, die KernelInput-Auflösung kennt nur den Kernel; jetzt werden `Stage::Intersection`-Platzierung und `SlotRef{stage:Intersection}` akzeptiert, `push_len`/`block_len` kommen weiter aus dem Kernel). Das Tabellenobjekt speichert den Argumentbuffer nicht (`argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>` plus Zugriffsfunktion in `rt_platform/function_table.rs` ergänzt, Bindung in den beiden `SetVisibleFunctionTable` / `SetVisibleFunctionTables`-Armen von `rt_platform/compute.rs` an synthetischem Slot 30).

**3) Beleg auf dem echten Rechner (`boxbuf.m`, exe 257.727.488 Bytes).**

```
OUT_DISTANCE: 3.000000      <- die Distanz, die der Intersector aus dem Tabellen-Buffer liest, ist 3.0
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               <- Metals bounding_box
OUT_ENCODER_SCALE: 7.0      <- der eigene User-Buffer des Encoders, keine Slot-Kollision
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE` ist die Konstante 3.0, die der Intersector aus dem an die Tabelle gebundenen Buffer liest (die geometrische Distanz der Boxfläche wäre 1.0/2.0), und `OUT_ENCODER_SCALE` ist gleichzeitig 7.0, was zeigt: „Tabellenbindungsslot" und „direkter Encoder-Bindungsslot" sind zwei unabhängige Wege.

**4) Bekannte Grenzen.** Der synthetische Slot ist derzeit nur Index 0 (die `checked_sub`-Schleife überspringt alles >0), und schreibt der Anwender `[[buffer(30)]]`, kollidiert das ohne Erkennung. Beides wird hier notiert und nicht verschwiegen.

### 8.11 Dritter Punkt geschlossen: Signaturmodellierung und echter Aufruf des Dreiecks-Intersectors (2026-12-13)

Eine Sache: **Eine Intersect-Funktion `[[intersection(triangle, triangle_data)]]` läuft auf dem echten Rechner durch die ganze Kette: Signaturmodellierung, Pipeline-Auswahl, Ausgabe und echter Aufruf aus jedem Dreieckskandidaten.**

**1) Zuerst die offizielle Position feststellen (die Anforderung des Anwenders lautete „erst recherchieren, dann schreiben").** Die Signatur des Dreiecks-Intersectors ist `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])`, Rückgabe `bool` (Annahme/Ablehnung), **ohne Distanzausgabe** — die Distanz trägt die Query selbst. Nur die Box hat `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`. `[[geometry_id]]` darf entfallen (gemessene AIR-Metadaten `params=3, roles=[PrimitiveId, Barycentric]`). Als Merkposten: Bei `opaque=YES` **überspringt Metal den Intersector** und behandelt den Treffer direkt (Originaltext der offiziellen Doku zu `MTLAccelerationStructureGeometryDescriptor.opaque`). Quellen: WWDC20 10012, WWDC21 10149, Apple-Doku zu `opaque` und `MTLAccelerationStructureGeometryDescriptor`.

**2) ABI-Modellierung (`metal2vulkan-air/src/abi`).** `IntersectionParam` bekommt `GeometryId` und `Barycentric`; `layout()` von `IntersectionFunction` verzweigt nach Art: BoundingBox behält die alte Logik; Triangle verlangt, dass die angegebenen Rollen eine **strikt steigende Teilfolge** von `[PrimitiveId, GeometryId, Barycentric]` sind (Überspringen von `geometry_id` erlaubt), `params >= stated.len()`, und das Ergebnis `accept=true` mit `distance=false`, sonst `None`. `abi/module.rs::intersection_signature` liest zusätzlich `air.geometry_id` und `air.barycentric_coord`. Unterwegs wurde ein echter Fehler gemacht: Die erste Fassung verlangte „strikten Präfix" und scheiterte auf dem echten Rechner mit `layout=false`; der Plan wählte den Intersector nicht, Dreieckskandidaten wurden über `table_accepts` direkt bestätigt — die Rückfallform (`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`, aber `TRIANGLE_HIT: OK`). Mit der Diagnose `RT isect plan:` waren die echten Rollen `[PrimitiveId, Barycentric]` sichtbar, und mit dem Teilfolgenmodell kam `layout=true`, `chosen=true`.

**3) Ausgabe und Aufruf.** `lower/emit.rs::emit_intersection_function` gibt die feste Form „5 Argumente plus ein Fat-Pointer" auf und läuft über `i.ep.params`: `IntersectionArgument` bestimmt den Typ aus der Rolle (Origin/Direction → `vec3<f32>`, Min/MaxDistance → `f32`, PrimitiveId/GeometryId → `u32`, Barycentric → `vec2<f32>`), `IntersectorArgument` zählt die eigenen Argumente (je `vec2<u32>` Fat-Pointer), der Rückgabetyp ist je nach `i.result.distance` `{bool,f32}` oder `bool`. `lower/raytracing/emit.rs::traverse` verzweigt nach Art: Ein Dreiecks-Intersector kommt nur aus einem Dreieckskandidaten, holt nacheinander `RayQueryGetIntersectionPrimitiveIndexKHR`, `GeometryIndex` und `Barycentrics` (`vec2<f32>`), baut die Argumente in `ids`-Reihenfolge, hängt den Fat-Pointer an und ruft auf; das zurückgegebene `bool` bestimmt den `confirm`. `Intersector` in `lower/select.rs` trägt `kind` / `result`, `EmitCx` reicht sie an Ausgabe- und Aufrufseite.

**4) Zwei letzte Mauern auf dem echten Rechner.** `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })`: `select_param` in `lower/raytracing/mod.rs` behandelte `ParamRole::IntersectionArgument` nicht (bei der Box-Probe wurden diese Argumente nie gelesen, deshalb fiel es nicht auf). Mit „die Query-Werte kommen von der Aufrufstelle, der Plan braucht keine Bindung" ging die Kompilierung durch. Nach der Kompilierung dann `OUT_ISECT_COUNT: 0.0`: Die Vulkan-Dreiecksgeometrie war `OPAQUE` fest, und opake Kandidaten schlossen die Traversierung selbst ab, statt in den Shader zu gehen. `rt_platform/acceleration.rs::triangles()` auf nicht-opak umgestellt (bei AABB war es schon so), auch die Probe auf `opaque = NO`.

**5) Belege auf dem echten Rechner (`triisect.m`, exe 257.674.240 Bytes, Gast-Bundle 2.491.536 Bytes).** Eine Dreiecks-BLAS mit einem Primitiv, `opaque=NO`; der Intersector hat zwei Argumente `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`, erhöht im Körper `ctl[2]++`, setzt `ctl[1]=prim` und gibt `bary.x >= ctl[0]` zurück; der Kernel setzt `ctl[0]=2.0` und verfolgt einmal, dann noch einmal.

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               <- Metals triangle
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        <- der Intersector wurde wirklich zweimal aufgerufen (zwei Verfolgungen)
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   <- bary.x >= 2.0 ist falsch, die Ablehnung wirkt
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED alle OK
RESULT: PASS (0 failures)
```

Das Host-Log entspricht der ganzen Kette: `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`. Die Zahl 2 und die Ablehnung 0 können nur aus der Ausführung des Intersectors selbst stammen.

**6) Was noch fehlt.** `IntersectionKind::Curve` ist noch nicht modelliert (`layout()` gibt `None`, es braucht Curve-Geometrie und `geometry_type`, und die Gast-Seite hat nicht einmal einen Curve-Geometrie-Descriptor); `supportsRaytracingFromRender` weiterhin `false`; die Objektebene der Tabellensemantik offen. Alle drei stehen in der Liste unten.

### 8.12 Vierter Punkt geschlossen: Strahlen in der Render-Pipeline (`supportsRaytracingFromRender` wird wirklich true) (2026-12-13)

Dieser Punkt bedeutet: **Ein Fragment-Shader wirft im Render-Pass selbst Strahlen und liest den Treffer**, und `supportsRaytracingFromRender` geht von 0 auf 1 — und zwar nicht, indem man das Flag öffnet und tarnend tut, sondern erst mit Probebeleg, dann mit geänderter Antwort.

**1) Erst die Fähigkeit beweisen, dann das Flag ändern.** Die Fragment-Probe `fragrt.m`: ein Fullscreen-Dreieck zeichnet 1×1 Pixel, die Fragmentfunktion `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` wirft mit `intersector<triangle_data>` einen Strahl von `(0.25,0.25,-2)` in `+z`-Richtung auf eine Dreiecks-BLAS, schreibt die Trefferdistanz ins Color-Attachment und liest sie per Blit zurück. **Auch mit dem alten exe, als das Flag noch 0 war**, war es schon bestanden:

```
PIXEL: R=1 G=255 B=0 A=255      <- G=255 ist der Dreieckstreffer, R=1 ist die 8-Bit-Rundung von Distanz 2/400
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED alle OK
RESULT: PASS (0 failures)
```

Die Kette — `setFragmentAccelerationStructure:atBufferIndex:` im Gast (`RgfxCommandObjects.mm:5796`) → Struktur im `[[buffer(0)]]` des Fragment-Shaders → Abfrage → Rücklesen des Treffers — lief also von Anfang an durch; blockiert war nur die Antwort.

**2) Die Antwort zu ändern betraf zwei Stellen, und beide lauten „die Plattform antwortet, wie sie es berechnet".** `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs`: `supports_raytracing_from_render` von `Some(false)` auf `Some(facts.raytracing)`, mit einem Unit-Test, der dieselbe Antwort wie `supports_raytracing` behauptet. `crates/reims-vgpu/src/graphics/device_info.rs::lane()`: `supports_raytracing_from_render` aus der Zwangs-off-Liste nehmen (der ursprüngliche Kommentar sagte, man könne es öffnen, wenn Fragment-Strahlen erkannt werden, und das ist jetzt erledigt). Die anderen vier Punkte (`primitive_motion_blur`, `function_pointers_from_render`, `render_dynamic_libraries`, `placement_sparse`) bleiben als Zwangs-`false` unangetastet.

**3) Beleg auf dem echten Rechner (`fragrt.m`, exe 257.691.648 Bytes, Gast-Bundle 2.491.536 Bytes).**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     <- von 0 auf 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4) Nebenbei eine echte Regression behoben.** Nach der Flag-Änderung kompilierte im ersten Regressionseintrag der Fünf-Argument-Box-Intersector (`[[intersection(bounding_box)]]` bekommt nur origin/direction/min/max/primitive_id und **deklariert keinen eigenen Buffer**) nicht mehr, `newComputePipelineState…` meldete `Internal(Build)`. Ursache: Die Aufrufstelle in `lower/raytracing/emit.rs::traverse` hängte **bedingungslos** den Fat-Pointer des Tabellen-Argument-Slots als sechstes Argument an (diese Signatur hat fünf). Die Korrektur: `CandidateCall` / `EmitCx` bekommen `intersector_own` (die Zahl der `ParamRole::IntersectorArgument` im Plan), die Aufrufstelle ergänzt genau so viele Fat-Pointer und bei 0 keinen; der Dreieckszweig ergänzt ebenfalls nach Zahl.

Nach der Korrektur die volle Regression über vier Proben (derselbe exe):

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 alle sieben Zusicherungen OK     RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                 RESULT PASS
```

**5) Was noch fehlt.** Die Objektebene der Tabellensemantik, und `function_pointers_from_render` sowie die drei weiteren bleiben geschlossen; auf der Render-Seite wurde nur „Fragment wirft Strahlen plus Dreiecksstruktur" erkannt, die Fragment-Intersect-Tabelle (Gast-Schnittstelle vorhanden, nicht ausgeführt) ist unentdeckt. `IntersectionKind::Curve` wurde in 8.13 ergänzt.

### 8.13 Fünfter Punkt geschlossen: Curve-Primitiv und Curve-Intersector (2026-12-13)

Metals 3.1-Curves haben zwei voneinander unabhängige Lücken: **Geometrie** (ein `MTLAccelerationStructureCurveGeometryDescriptor` als BLAS) und **Intersector** (`[[intersection(curve, curve_data)]]`). Beide müssen fertig sein, damit es wirklich durchläuft. Nur die Geometrie heißt: Eine Curve lässt sich nur mit dem Standard-Dreiecksintersector beschießen.

**1) Die offizielle Position genau lesen.** Descriptor-Felder: `controlPointBuffer(+Offset)`, `controlPointCount`, `controlPointFormat` (Float3=30, Float=28, Float4=31), `controlPointStride` (0 heißt kompakt), `radiusBuffer(+Offset)`, `radiusFormat`, `radiusStride` (0 heißt 4), `indexBuffer(+Offset)`, `indexType`, `segmentCount`, `segmentControlPointCount` (2/3/4), `curveType` (Round=0/Flat=1), `curveBasis` (BSpline=0/CatmullRom=1/Linear=2/Bezier=3), `curveEndCaps` (None=0/Disk=1/Sphere=2). Die Signatur des Curve-Intersectors hat nur `accept_intersection` (**keine distance**), in den Eingaben kommt `curve_parameter` (float, von Metal berechnet und übergeben) hinzu, und `intersection_type::curve` hat den Wert **3** (none 0 / triangle 1 / box 2).

**2) Gast-Seite: Das SDK ist zu alt, die Klasse kommt über den Namen.** In den Gast-Headern gibt es `MTLCurveBasis` und `MTLCurveGeometryDescriptor` null Treffer. Der Descriptor wird deshalb über `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` plus KVC gefüllt, und der Encoder erkennt Curve-Geometrie über `respondsToSelector:@selector(controlPointBuffer)`. Neu `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7×u64 + 11×u32 + explizites `reserved`, zusammen 112 Bytes. Ohne das erzwingt die 8-Byte-Ausrichtungspolsterung der letzten 44 Bytes einen E0277 in `IntoBytes`). In `RgfxMetalDevice+Queries.mm::rgfxASTriangles` kommt `segmentCount * 256` dazu — sonst bekommt ein Curve-Descriptor 0 Dreiecke und nur eine Seite mit 4096 Bytes, das Tessellieren des Hosts kommt nicht hinein (als Rückfallwert `CURVE sizes=4198400` sichtbar).

**3) Host-Seite: Die Curve wird zu einem röhrenförmigen Dreiecksnetz tesselliert.** `rt_platform/curve.rs` neu: `SAMPLES=9`, `SIDES=6`, 96 Dreiecke pro Segment, Gewichte für Linear/Bezier (3,4)/CatmullRom (4)/uniform BSpline (3,4), der Radius mit derselben Basisfunktion interpoliert, die Tangente numerisch differenziert und ein orthogonales Bezugssystem daraus, die Ausgabe als **Dreiecksfächer** (triangle soup, Vertexzahl = 3×Dreieckszahl). Hier ein echter Fehler: Die erste Fassung gab 54 Vertexe pro Ring aus, deklarierte aber 288 Vertexe (96×3), und eine Vulkan-Dreiecksgeometrie ohne Index deckt nur die ersten 54 ab, der Rest ist 0 — der Strahl lief ins Leere (`OUT_HIT=0`). Mit triangle soup: `OUT_DIST=1.7500`.

**4) Curve-Intersector: ABI-Modellierung, Aufruf aus dem Kandidaten und Öffnen von drei Ablehnungen im Upstream.** `abi/mod.rs`: `IntersectionParam::CurveParameter`; `layout()` mit `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, Regeln wie beim Dreieck (strikt steigende Teilfolge, Ergebnis `accept && !distance`); `abi/module.rs::intersection_signature` erkennt `air.curve_parameter`. `lower/emit.rs::emit_intersection_function`: `CurveParameter => f32t`. `lower/raytracing/emit.rs`: `curve_candidate()` rechnet den Kandidaten-Dreiecksindex in `(segment, t)` um — `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8`; der `traverse`-Curve-Zweig (ruft nur aus Dreieckskandidaten, übergibt seg/geom/t in Signaturreihenfolge, ergänzt den Fat-Pointer über `intersector_own`, und bei Annahme `ray_query_confirm`). Im Upstream sind **zwei Stellen mit ausdrücklichem „Curves werden nicht unterstützt"** — beide müssen zur Gegenimplementierung werden, sonst kompiliert nichts: die einheitliche Ablehnung `if t.curve_data { return Err(...) }` in `lower/raytracing/mod.rs` und der Filter `matches!(kind, BoundingBox | Triangle)` in `canon/intersector.rs::plan` (deshalb wurde der Curve-Intersector nicht gewählt, `chosen=false`). Ohne die Änderungen lauten die Fehler `curve tags refused` bzw. `Internal(Invariant)`.

**5) Zwei echte Fehler (beide nur durch die Probe zu finden).** `committed()` schrieb für Curve den Typ immer als Konstante 3, meldete also auch **ohne Treffer** `type=3`, was so aussieht, als fresse der Ablehnungspfad nicht — geändert auf „nur bei echtem Commit (nicht 0) den Typ 3, sonst 0". Die `PrimitiveId` von `committed()` gab die Vulkan-Dreiecksnummer (47) unverändert zurück, während ein Metal-Curve-Treffer die **Segmentnummer** (0) verlangt — für Curve also durch 96 teilen. Versteckter noch: Die Aufrufstelle las den Kandidaten mit `ray_query_get(..., true)` (Commit-Bedeutung), in der Kandidatenphase also 0, sodass `curve_parameter` des Intersectors immer 0 war. Der Dreieckszweig nutzt `false`, und wer das nachahmt, hat es korrigiert; nach der Korrektur bekam der Intersector als Segmentargument 0.5.

**6) Belege auf dem echten Rechner (exe 257.728.512 Bytes, Gast-Bundle 2.495.872 Bytes).** `curvebuild.m` (Geometrie): `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`, `CURVE_BUILD PASS`. Host-Log `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m` (Intersector): eine Linear-Curve (Kontrollpunkte `(0,0,0)-(1,0,0)`, Radius 0.25, uint16-Indizes), `intersector<curve_data>` von `(0.5,-2,0)` in `+y`; der Intersector `[[intersection(curve, curve_data)]]` bekommt `primitive_id`/`curve_parameter` plus eigenen `[[buffer(0)]]` und nimmt mit `tparam >= ctl[0]` an:

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   (im zweiten Lauf wurde die Schwelle auf 2.0 erhöht und korrekt abgelehnt)
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED alle OK        RESULT: PASS (0 failures)
```

Volle Regression mit demselben exe: `boxone -DSIDED=1` (1.0/2.0), `boxone -DSIDED=0` (0.0/0.0), `boxbuf` (3.0/7.0), `triisect` (D=2.0, prim=0, type=1, bary 0.25/0.25, count 2.0), `fragrt` (`FROM_RENDER 1`, PIXEL R=1 G=255), `curvebuild` (1.75/47) alle `RESULT: PASS`.

**7) Die Position klar sagen, nicht als Lösung ausgeben.** Distanzen und Segmentargumente sind **Tessellierungsgenauigkeit** (9 Samples × 6 Seiten, lineare Rohre) und nicht der analytisch exakte Wert einer Curve. Wer den Fehler verkleinern will, erhöht die Samples und zahlt mit Dreiecken. Die Annahme „`type` ist immer 3" beruht darauf, dass der Gast derzeit eine Curve-Geometrie pro BLAS aufstellt; Dreieck und Curve in derselben BLAS zu mischen ist nicht unterstützt. Nicht implementiert: `curveType=Flat` (einheitlich runde Rohre), `curveEndCaps != None`, die Geometrie-Ebenen-Semantik von Curve-Primitiven jenseits von `[[primitive_id]]` (bei mehreren Geometrien müsste die Zuordnung von Type/Segmentnummer über `geometry_id` verzweigen).

### 8.14 Sechster Punkt geschlossen: Objektebene der Tabellensemantik (zwei Hälften des Tabellenindex, leere Einträge rufen nicht) (2026-12-13)

Die Lücke des sechsten Punktes ist nicht „kann man den Intersector aufrufen", sondern **mit welchem Eintrag ruft man ihn auf**. Beide offiziellen Positionen gehören zusammen gelesen: **Metal** (Apple-Doku `intersectionFunctionTableOffset`) sagt, der Tabellenindex ist der Offset der Instanz plus der Offset der Geometrie, Originaltext „Metal adds this offset to the instance offset … The sum of these offsets provides an index"; **Vulkan** (GLSL `gl_RayQueryCandidateIntersection` / `SPIR-V`-Ray-Query `InstanceShaderBindingTableRecordOffset`) gibt der Ray Query nur die Instanzhälfte und sagt im Original „for ray queries this member has no functional effect, but is provided for completeness". **Die Geometriehälfte muss die Übersetzungsschicht selbst addieren.**

**1) Host-Seite: beide Hälften addieren und als Instanz-Record-Offset schreiben.** `rt_platform/acceleration.rs`: `AccelerationStructure` bekommt `table_offset: AtomicU32` mit `table_offset()` / `set_table_offset()`; `build_triangles` / `build_aabbs` nehmen den Geometrie-Offset als letztes Argument und merken ihn; `build_instances` bekommt `tables: &[u32]`, rechnet pro Instanz `table = instance_offset + geometry_table`, lehnt über `0x00ff_ffff` ab (passt nicht in 24 Bit) und schreibt `instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`. Drei durchgereichte Schichten in `rt_platform/device.rs` (`CurveBuild` mit `table_offset`, die drei Build-Trait-Methoden mit `_table_offset`, Instanzen mit `_tables`). Wire: Das `_pad` des Dreiecks-Records wird zu `intersection_table_offset` (weiterhin 80 Bytes), der Box-Record wächst von 40 auf 48 Bytes, der Curve-Record von 13 auf 14 u32; `decode/mod.rs` reicht an drei Stellen durch, `PendingBuild.table_offset` und ein gemeinsames `geometry_tables: Mutex<HashMap<u64,u32>>` (merkt den Geometrie-Offset unter der Gast-AS-Objekt-ID und holt ihn beim Instanzaufbau — das vermeidet „verzögerter Build noch nicht fertig, also 0 gelesen"). Gast: Die drei Kodierfunktionen in `RgfxSerializer.cpp/.hpp` nehmen den Parameter und schreiben ihn; die drei Stellen in `RgfxAccelerationStructureEncoder.mm` übergeben `intersectionFunctionTableOffset` (bei Curve über `respondsToSelector` geschützt, weil das alte SDK das Attribut nicht hat), und das Protokoll von `RgfxCurveGeometryDescriptor` bekommt den Attributbesitzer (ohne ihn geht `-Werror` nicht durch).

**2) Objektsemantik: Der Tabelleneintrag entscheidet über den Aufruf.** Lücke: Der Dreiecks-Intersector-Zweig in `lower/raytracing/emit.rs::traverse()` rief bei einem Dreieckskandidaten **bedingungslos** `fb.call`. Es gab die Prüffunktion `intersector_bound()` (Zeilen 476–505) dafür, „ob dieser Entry wirklich diesen Intersector hat", **geschrieben und im ganzen File null Aufrufstellen**. Folge: Auch wenn in Tabelleneintrag 0 nichts gesetzt war, wurde aufgerufen — etwas, das Metal nicht zulässt (ein nicht gesetzter Eintrag ignoriert diese Schnittstelle und reicht keinen Kandidaten ein). Korrektur: `reached = triangle && intersector_bound(fb, query, table, c.word)`; bei fehlender Tabelle (`table.is_none()`) bleibt das alte Verhalten „jeder Dreieckskandidat erreicht den Intersector" (ohne Tabelle gibt es keinen „Eintrag" zu prüfen). `intersector_bound` liest `InstanceShaderBindingTableRecordOffset` als Index, holt über `SIZE_WORD`/`FIRST_ENTRY_WORD` den Eintrag im Bereich, außerhalb des Bereichs 0, und vergleicht zuletzt mit dem `FunctionHandle`-Vokabular des Intersectors selbst (`NULL_WORD`/`RESERVED_WORD` stimmen offensichtlich nicht).

**3) Belege auf dem echten Rechner.** Die Probe `insttable.m` wurde auf **je einen Dispatch pro Struktur** umgebaut (`k_b` dreimal hintereinander, A/B/C je einmal), jede Verfolgung einzeln dispatcht, um Mehrfachstellen-Interferenz zu vermeiden:

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A zeigt, dass die Instanzenhälfte wirkt (entry=1 wird aufgerufen), B, dass nach der Host-Ergänzung auch die Geometriehälfte wirkt (entry=1 wird aufgerufen), und C, dass ein leerer Eintrag (entry=0, kein `setFunction`) **den Intersector nicht mehr aufruft** und auch keinen Kandidaten einreicht (distance -1, calls 0). Das ist derselbe Fall, in dem vor der Verdrahtung von `intersector_bound` real `distance 2.0 / calls 1.0` gemessen wurde, und es gibt einen Vorher-Nachher-Vergleich.

Volle Regression mit demselben exe (keine Regression): `boxone -DSIDED=1` (`INTERSECTOR_RAN` und `HIT_IS_BOUNDING_BOX`), `-DSIDED=0` (`INTERSECTOR_REFUSAL_HONOURED`), `boxbuf` (3.0/7.0 plus `INTERSECTOR_BUFFER_READ`), `triisect` (prim/bary/refusal fünf), `fragrt` (`PIXEL R=1 G=255`), `curveisect` (Argument/Segment/refusal fünf), `curvebuild` (`OUT_HIT=1.0 OUT_DIST=1.7500`) alle `RESULT: PASS`.

**4) Eine weitere Einschränkung, die in derselben Runde gefunden wurde (eine frühere Fehlbeurteilung wird zurückgezogen und offen notiert, kein Ausweichen).** Zuvor stand hier „innerhalb einer invocation ruft nur die erste intersect-Stelle wirklich den Intersector" — **das ist falsch und wird zurückgezogen.** Mit der Probe „jede Stelle hat ihre eigene Tabelle, ihren eigenen Zähler" (`k_two` / `k_miss_hit` in `insttable.m`) neu gemessen: Vor jeder Stelle steht ein eindeutiges 8-Argument-`OpRayQueryInitializeKHR` (alle drei `OpFunctionCall` in SPIR-V zeigen auf den Intersector). Die realen Daten:

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     (erst miss, dann hit: auch die spätere Stelle ruft)
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   (dieselbe Tabelle an zwei Slots: zwei Aufrufe)
TWO_SITES: first 2.00/0.0 second 2.00/2.0        (zwei Tabellen: zwei Aufrufe, im Zähler der zweiten Tabelle)
TWO_SITES_SWAPPED: folgt der Bindungsreihenfolge und landet in der neuen Endtabelle
```

Schluss: **Spätere Stellen werden nicht unterdrückt**, Mehrfachstellen-Aufrufe kommen vor. Das echte Problem ist der Argument-Buffer-Slot — pro Dispatch gibt es nur einen synthetischen Intersector-Argument-Slot (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, und `< BUFFER_SLOTS = 31`), und mehrere gleichzeitig gebundene Intersect-Tabellen überschreiben einander, sodass der Intersector die `[[buffer(n)]]` der letzten Tabelle bekommt. Das ist eine **Design-Einschränkung des einzelnen synthetischen Slots** und kein „wird nicht aufgerufen". Damit mehrere Tabellen pro Dispatch je eigene Argumente haben, müsste der synthetische Slot von „nur 30" auf „30 + k" wachsen, mit Verzweigung nach Tabellen-ID, einem größeren `BUFFER_SLOTS` und der Tabellen-ID im Gast-`setBuffer:offset:atIndex:` — das berührt Wire und Slot-Budget und ist ein eigenständiger Punkt, der in dieser Runde nicht leichtfertig geändert wurde.

### 8.15 Zweiter Punkt geschlossen: sichtbare Funktionstabellen in der Render-Stufe lesen (2026-12-13)

Der zweite Punkt aus 8.3, „ein Render-Shader liest einen Slot sichtbarer Tabellen", ist behoben. Ursache war, dass die Runtime beim Aufbau der Render-Eingaben Slots in drei Arten teilte und nur gewöhnliche Buffer annahm:

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

Sichtbare Funktionstabellen und Intersect-Tabellen sind in `pipeline::table` gleichermaßen „ein Readonly-Buffer aus u32-Vokabular", und diese Bedingung schob beide hinaus, sodass die ganze Render-Pipeline mit `DrawInput { cause: Slot }` abgelehnt wurde. Die Korrektur nimmt dieses `if` weg und legt alle drei `BufferKind` als Readonly-Buffer in den Descriptor (`metal2vulkan-runtime/src/render.rs`, eine Bedingung an einer Stelle).

Die Probe auf dem echten Rechner, `fragtable` (im Fragment `visible_function_table<int(int)> ft [[buffer(0)]]` deklariert, mit `is_null_visible_function_table(ft)` gelesen, eine leere 8-Einträge-Tabelle gebunden, ein Fullscreen-Dreieck in 4×4 RGBA8 gezeichnet):

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

Der Kernpunkt: `is_null_visible_function_table` gibt bei einer wirklich gebundenen Tabelle false zurück, und der Fragment-Code wählt den „nicht leer"-Zweig und schreibt Rot — das heißt „die Tabelle wurde gelesen". Vor der Änderung wurde dieselbe Probe an `RENDER_PIPELINE` abgelehnt.

Im selben Start wurde anschließend `insttable` ausgeführt, um zu prüfen, dass die Regression der sechs Punkte unbeeinflusst ist: `A_INSTANCE_OFFSET` 2.0/1 OK, `B_GEOMETRY_OFFSET` 2.0/1 OK, `C_NO_OFFSET` -1/0 OK. Offen bleiben die zwei Punkte „Argumente zweier Tabellen" (achter Punkt, separat).

Weiterhin fehlt ein Punkt: mehrere Tabellen mit je einer eigenen Sammlung von Intersector-Argumenten in einem Dispatch (Ende von 8.14). Das ist eine Architekturgrenze, siehe 8.16.

### 8.16 Achter Punkt: mehrere Tabellen mit je eigenen Intersector-Argumenten in einem Dispatch (Architekturgrenze, 2026-12-13)

Metals Semantik lautet: Argumente werden an das Objekt der Intersect-Tabelle gebunden, und der Zeitpunkt des Aufrufs entscheidet, welche Daten gelesen werden (siehe `setIntersectionFunctionTables(_:bufferRange:)` und `get_buffer` von WWDC22). Diese Schicht kann diese Hälfte nicht. Die Belegkette aus fünf Anläufen:

**Anlauf 1｜den Tabellen-Slot von beiden Seiten ziehen** (`emit` und Host gemeinsam `30 - table_slot`): kompiliert; auf dem echten Rechner A/B/C `calls 0` (Distanz weiterhin 2.0), stirbt nicht, `COMPLETED`.

**Anlauf 2｜nur der Host bindet an 29**: real `ERROR_DEVICE_LOST at vkQueueSubmit2`, `BLAS_BUILD_* FAILED … victim of GPU error/recovery`.

**Anlauf 3｜Instrumentierung**: Der Host schreibt `RT isectroot: table_slot=Some(3) slot=27`, aber `RT table bind` erscheint nie — Beleg dafür, dass „die Slotnummer in Layout/Plan wirklich existieren muss".

**Anlauf 4｜Offset-Unterscheidung**: Ändert man den Pointer-Offset der Aufrufstelle von 0 auf 16 Bytes, geht `calls` bei A/B von 1 auf 0, C ist ohnehin 0 — Beleg dafür, dass der Intersector den von der Aufrufstelle übergebenen base+offset benutzt (Offsets sind erlaubt), und nicht die feste Wurzelnummer.

**Anlauf 5｜Packing-Buffer**: Wurzelnummer bleibt 30, `Tabellen-Slot × 4096` als Offset, der Host kopiert die Argumente jeder Tabelle in einen hostseitigen Scratch-Buffer und bindet ihn gesammelt an 30. Kompiliert, real A/B/C alle `calls 0`. Ursache: Der Argumentbuffer ist Gast-Speicher, der Intersector schreibt aber in den hostseitigen Packing-Buffer und sieht die Rückschreibung der Gast-`ctl` nicht — ein Fehler in der Richtung.

**Anlauf 6｜acht synthetische Argument-Slots**: sieben `ParamBinding` für Intersector-Argumente in die ABI (falsche AIR-Argumentnummern), die Wurzel der Aufrufstelle `slot_root(slot_root(30 - table_slot))`, der Host bindet an `30 - (s+index)`. Die Pipeline steht (`COMPUTE_PIPELINE: OK`, `FUNCTION_HANDLE: OK`, `INTERSECTION_TABLE: OK`), aber `BLAS_BUILD_0/1` beide `FAILED`, Host `device … was lost at vkWaitSemaphores`. Ursache: `memory/plan.rs` legt Slots nur für Argumente an, die **wirklich referenziert** werden (`if !u.referenced { continue; }`). Falsche Argumentnummern werden nicht referenziert und passen nicht zur Funktionssignatur, also existiert der Slot nicht.

**Anlauf 7｜das Argument als Achtelement-Tabelle modellieren** (`selectable` in `provenance::BufferTable`, Lesen des ganzen Bereichs, die Planungsschicht legt den Slot über den Tabellenkopf an, die Aufrufstelle nimmt das Element über den Tabellen-Slot, der Host bindet über den Tabellen-Slot): kompiliert, Render-/Compute-Pipeline direkt abgelehnt, und das Host-Log zeigt die genaue Stelle:

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

Also den ersten Befehl der Intersect-Funktion. Ursache ist der Widerspruch derselben zwei Hälften: Die Planungsschicht verlangt „Argument = 8-Elemente-Wurzel", die Senkungsschicht (`lower/access/buffer_table.rs::table_operand`) erlaubt nur „Tabellenelementzugriff muss den Elementindex mitführen", und eine Intersect-Funktion ist üblicherweise eine Pointer-Referenzauflösung ohne Index.

**Schluss**: Das Modell dieser Übersetzungsschicht für `[[buffer(n)]]` ist „ein Argument ↔ ein Slot, Slots nur für referenzierte Argumente", und `count != 1` wird über `AccessCause::BufferArray` direkt abgelehnt. Um es wirklich durchzulassen, braucht es eine neue Pointer-Repräsentation, bei der „ein Argument auf mehrere Descriptoren abbildet und zur Laufzeit nach Nummer wählt", und beide Schichten — Planung und Senkung — müssen geändert werden: eine neue Fähigkeit, keine Reparatur. Das wird hier notiert, damit die sieben Anläufe nicht wiederholt werden. Zwei bekannte richtige Langfristrichtungen: ① `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer` löst die Referenz direkt auf, verlangt aber, alle Device-Pointer-Darstellungen von „Slot plus Offset" auf „64-Bit-Hostadresse" umzustellen, mit Wirkung auf Besuche, Atomics, Kopien, ICB-Replay und die sechs bestandenen Punkte); ② ein hostseitiger Merge-Bereich plus Copy-in/Copy-out-Synchronisation (dafür müssen ein gastseitig sichtbarer Merge-Buffer und die Lese-/Schreibmengen der Argumente neu identifiziert werden).

## 9. Abgleich Dokument gegen Quellcode, 2026-12-15: korrigierte Fehler

| Frühere Fassung | Quellcode tatsächlich | Nachprüfen mit |
| --- | --- | --- |
| „sechs wirklich implementierte Klassen" | sechs klassische plus die beiden Compiler aus 12-14; 8 `@implementation RgfxMTL4` im Live-Paket, weiterhin 6 im 12-08-Overlay | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| „vier Wire-Kommandos 0x21f-0x222" | **sechs**, dazu `_BUILD_BOXES` = 0x223 und `_BUILD_CURVES` = 0x224 | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs` (Zeilen 1687-1707) |
| „vier Decoder-Zweige 5445/5462/5521/5539" | **sechs** 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs` „67,447 Bytes / 1,342 Zeilen" | **105,071 Bytes / 2,041 Zeilen** im Overlay (Arbeitsbaum 105,710 / 2,054) | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| „einzige verbleibende Lücke ist die Schnittstellentabelle" | die Tabelle läuft im Pipeline-State; offen sind nur 8.16 und die Device-Erzeugung mit nil | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` (Zeile 314) |
| Einleitung zu Abschnitt 8: „nur zwei Dinge fehlen: box/curve-Intersector und der sichtbare Tabellen-Slot" | beides in 8.9 / 8.13 / 8.15 geschlossen und auf echter Hardware geprüft; die Einleitung ist hinfällig | Sondenausgaben in 8.9, 8.13, 8.15 |
| grep in Abschnitt 6 zielt auf `overlay/.../RgfxHeap.mm` | das Overlay hat 18 Dateien und **kein** `RgfxHeap.mm`, der Befehl läuft dort ins Leere | `ls overlay/guest/bundle/src | wc -l` (18); `ls ~/r/guest/bundle/src | wc -l` (221) |
