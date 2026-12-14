# Metal 4 stubs: which classes we really implement, which are still empty, and why

This document answers three questions: which `MTL4` classes in the guest bundle are really implemented, which entry points refuse outright, and which "accept but do nothing" — and what each one is actually blocked on. Every conclusion maps to code: `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` (line numbers refer to that overlay). English, Japanese, Korean, German, French and Spanish editions mirror this text one section for section; Chinese is the primary edition.

> **Scope of applicability (important)**: everything in this document — implementation-state judgements, probe output, performance numbers, reproduction commands and conclusions — was **measured only on the author's own single self-built configuration**: Windows host plus an x86_64 macOS guest (QEMU + reims-vgpu), the guest-side GPU peer reported as `AMD - GeForce RTX 5060 Ti`, with the driver and bundle versions current at the dates given in the text. **On any other machine, GPU, driver version, host or guest platform, neither working behaviour nor identical results are guaranteed.** Nothing here vouches for a third party's environment; your own measurements are what count.

## 1. The MTL4 classes we really implement: six classic objects + the two compiler ones (2026-12-15 review)

Of Metal 4's `MTL4` objects we first implemented these six; with the two compiler classes added in the 12-14 live package the count is **8** in `~/r/guest/bundle/src` (`grep -c '@implementation RgfxMTL4'`) and still **6** in the repo's 12-08 `overlay/`. All of them work on top of the same classic wire protocol:

| Class | Protocol implemented | What it really does | Known limits |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | Only a token: allocation takes no memory, `allocatedSize` returns 0, `reset` does nothing | The wire has no per-allocator memory to reclaim; memory actually comes from the classic command buffer |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | Each `beginCommandBuffer…` takes one `MTLCommandBuffer` from the device's single classic queue; `renderCommandEncoderWithDescriptor:` and `computeCommandEncoder` really build encoders; `endCommandBuffer` records accounting; on submit `rgfxSubmit` commits the classic buffer; debug groups pass through | No Metal 4 GPU-side dependency resolution — recording order is submit order |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` calls `rgfxSubmit` one by one; `signalEvent:value:` / `waitForEvent:value:` are implemented with a classic buffer holding only that one op, so they stay in coding order | No drawable, no sparse mapping |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | Records four kinds of names per slot: a buffer's GPU address, a buffer's resource ID, a texture ID, a sampler ID | `setAddress:attributeStride:atIndex:` **also keeps** the stride (`_bufferStrides`; the render encoder really sends `setVertexBuffer:offset:attributeStride:atIndex:`); the table itself creates no binding — binding happens in `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | Set pipeline, `setArgumentTable:` resolves slots and binds, threadgroup memory, `dispatchThreadgroups:…`, `dispatchThreads:…` (converts threads to groups, rounding up), indirect dispatch by GPU address (resolved back to buffer + offset first), `endEncoding` | `setImageblockWidth:height:` is a no-op; `dispatchThreadsWithIndirectBuffer:…` does not encode |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | Copies the whole `MTL4RenderPassDescriptor` into a classic pass (attachments, clear values, load/store, size, `visibilityResultBuffer` all included), `setArgumentTable:atStages:` splits into classic per-slot calls for vertex/fragment/tile, `endEncoding` finishes | Other selectors forward to the classic encoder via `forwardingTargetForSelector:`; whatever cannot be forwarded has no separate implementation |

One easy misreading: the comment block near the top of the file (around lines 471–485) says "the Metal 4 encoders are not here yet, `renderCommandEncoderWithDescriptor:` and `computeCommandEncoder` still return nil" — **that was written earlier and is out of date**. Both entry points now return real encoders.

Two more private selectors are wired: `newCommandQueue4` returns an ordinary `MTL4CommandQueue`, and `newDevicePoolAliasedCommandAllocator` returns an ordinary allocator (since that allocator takes no memory anyway, aliasing equals not aliasing).

## 2. Entry points that refuse outright: nil, with an error or an unsupported log

> **Review of 2026-12-14 (against the guest's live sources, `~/r/guest/bundle/src`, 223 files, newest 12-14)**: eight rows in this section are no longer "refusals" — the live package has the implementation classes and bodies, and each row below is marked "**implemented 12-14**" with file and line. The repo's `overlay/guest/bundle/src` is an 18-file snapshot from 12-08 that still shows the refusing versions — that is the root cause of this section's earlier errors, not a regression. The counter classes are "object and storage really exist, sample values are filled with `MTLCounterErrorValue` (0xFF…) / 0": the entry no longer returns nil, the numbers are still not real GPU counters, and the two statements must be kept apart.

### Compiler and pipeline data

| Entry | Returns | Error domain / code | Why |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **implemented 12-14**: `RgfxMTL4Compiler` (non-nil) | none (no longer an error) | The old text "there is no implementation class and no compile command on the wire" was written from the 12-08 snapshot. Live `Unsupported.mm:262` returns `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`; the `@implementation` in the same file (line 1589) forwards an `MTL4LibraryDescriptor` to the device's classic `newLibraryWithSource:options:error:`, and `RgfxMTL4CompilerTask` (line 1904) serves the completion-handler form; `pipelineDataSetSerializer` still returns nil (the wire truly has no data-set serialization), and `newDynamicLibrary:` on the compiler answers "Dynamic libraries have no creator on this device" |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1 (`MTLDeviceErrorNotSupported`), "Device does not support Metal 4." | No archive/unarchive path; every URL (including nil) is refused |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | log | No wire command for pipeline-collection serialization |
| `newPipelineLibraryWithFilePath:error:` | nil | log | The pipeline library file format is Apple-private |
| `newBinaryLibraryWithOptions:url:error:` | nil | `MTLBinaryArchiveDomain` 2 "At least one option must be set." when options=0; unsupported otherwise | The Metal 4 binary-library entry still refuses; **but the classic `MTLBinaryArchive` path is alive**: `newBinaryArchiveWithDescriptor:` really builds (`RgfxMetalDevice+Pipelines.mm:1218`), and `RgfxBinaryArchive` has full add methods (compute / render / tile / mesh pipeline functions, function, library) plus `serializeToURL:error:` (validates the parent directory, packs via `rgfxWriteArchiveFile`, writes atomically via `RgfxWriteFileWhole`; `RgfxBinaryArchive.mm:666` onward with `RgfxBinaryArchiveFile.cpp`). The old sentence "binary libraries need compiled-product serialization, which the wire does not have" holds only for Metal 4 |

### Counters and timestamps

| Entry | Returns | Why |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **implemented 12-14**: `RgfxCounterHeap`, non-nil (nil only when the descriptor is nil or `count==0`) | The live package ships `RgfxCounterHeap.mm`: a driver-owned `count * 8B` shared buffer whose entries start at 0 ("an entry nobody wrote equals an invalidated resolve value of 0"); both `resolveCounterRange:` and `invalidateCounterRange:` really work. The old "no Metal 4 counter heap command on the wire" meant no GPU-side command writes entries — the entry itself does not refuse |
| `newCounterSampleBufferWithDescriptor:error:` | **implemented 12-14**: `RgfxCounterSampleBuffer`, non-nil | `RgfxMetalDevice+Resources.mm:640` really builds the object; `RgfxCounterSampleBuffer.mm` computes the stride from `counterSet.counters` (an empty set counts as 1), creates a Shared `MTLBuffer`, then `memset(0xFF)` — every sample reads back as `MTLCounterErrorValue` (not a real count). Only a nil descriptor or `sampleCount==0` answers `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **real resolve**: forwards to `resolveCounterRange:` (numbers only for Shared, nil for Private or out-of-range) | The old "nil" contradicts the source: `Resources.mm:663` returns `[buffer resolveCounterRange:range]` |
| `writeTimestampIntoHeap:atIndex:` | **silently writes nothing**, and **logs nothing** | `Unsupported.mm:674` has an empty body; the comment states this lane carries no timestamp query and entries stay 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **really implemented**: resolves an `MTL4BufferRange` GPU address back to a buffer through `RgfxAddressIndex`, then issues a classic buffer copy | The old "logs unsupported" contradicts the source: `Unsupported.mm:682` is a real implementation |

### Ray tracing: creation, binding, builds, instances, heaps, compacted sizes and same-buffer blit→build all work

This area must be told in parts: the host side was finished long ago; the guest-side object class, creation entry points and build encoder are all implemented and have produced hits inside a real macOS guest (`HIT_DISTANCE: 1.000`). **The earlier half of this document said "the build encoder still returns nil" — that is out of date; this section and the "implementation reality" section at the end take precedence.** A second real-machine run on 2026-12-12 also overturned four more rows from the previous edition (instance builds, heap creation, AS over the app's own buffer, compacted-size write-back): rerun against the driver actually installed in the live package, all four pass, evidence in "second real-machine test" below. The same day also closed the "blit writes vertices first, then a build in the same command buffer cannot read them" semantic gap: `mtas_stream` / `stream2` / `stream3` all moved from `-1.000` to `1.000`, with `mtas_query` and `mtas_inst` not regressing. The only genuine gap left is the intersection function table (the host has no callable function table and SBT).

**What is implemented (all of it ours, not upstream):**

| Layer | What it does | How to verify |
| --- | --- | --- |
| Host Vulkan backend | New `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` (105,071 bytes, 2,041 lines): `make`, `build_triangles`, `build_instances`, `copy_to` (including the compact form), `sizes_for_triangles`, `gpu_address`, `destroy`, ending in `VkAccelerationStructureKHR` | Upstream `rt_platform/` has only 7 files and **no acceleration.rs** |
| Platform objects | Three openings in `core/platform/device.rs`: `new_acceleration_structure`, build, copy; `rt_platform.rs` gains `type AccelerationStructure = acceleration::Acceleration`, `pub mod acceleration` | Upstream has none of these members in either file |
| Wire protocol | **Six commands**: `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222), `_BUILD_BOXES` (0x223), `_BUILD_CURVES` (0x224) — `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687-1707` (the earlier edition listed only the first four) | In upstream `wire.rs` the token `ACCELERATION_STRUCTURE` appears once and the command count is zero |
| Host decoding | **Six branches** in `crates/reims-vgpu/src/graphics/decode/mod.rs` (line numbers re-checked 2026-12-15 against the overlay snapshot): CREATE (5494), BUILD (5513), COPY (5635), BUILD_INSTANCES (5653), BUILD_BOXES (5725), BUILD_CURVES (5787); the older numbers predate box and curve, with object-ID lifetime management (`ObjHandle::AccelerationStructure`) | Upstream decoder has **not one branch** for these commands |
| Guest binding | Compute `setAccelerationStructure:atBufferIndex:` (op 8224) and the render vertex/fragment/tile/object/mesh stages (op 4191) **changed from "empty" to real encoding** (`computeSetAccelerationStructure` / `renderSetAccelerationStructure`) | Upstream these are `if (as != nil) RGFX_UNSUPPORTED("ray tracing")` and send not a single byte |
| C header | `include/reims_graphics_wire.h` mirrors these six ops (0x21f-0x224) and the binding op | Upstream has none |

**Added on 2026-12-12 and compiled inside the real guest:**

| Layer | What it does | Files |
| --- | --- | --- |
| Guest `MTLAccelerationStructure` object class | New `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`; factory `+accelerationStructureWithSize:type:device:serializer:`; `size` reports the creation size, `gpuAddress` reports 0 (the host places storage itself and create carries no address), `allocatedSize` = size, `storageMode` / `resourceOptions` are Private, `hazardTrackingMode` is Tracked, `cpuCacheMode` is DefaultCache; `dealloc` goes through `rgfxRetireThen:nullptr`, the same retirement path as other resources | `RgfxAccelerationStructure.h` / `.mm` (new) |
| Device creation entries | Four real creations: `newAccelerationStructureWithSize:`, `…WithSize:resourceIndex:`, `…WithDescriptor:`, `…WithSize:withDescriptor:`; the last three take bottom/top level from the descriptor's `type` (defaulting to bottom level=1). The repo snapshot's two `…WithBuffer:offset:` variants return nil (the reasoning then: create has no buffer field, and returning an object "on top of the app's own buffer" would be a lie); **the live package implements both, measured `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`**, see "second real-machine test" | `RgfxMetalDevice+AccelerationStructure.mm` (new) |
| Wire command | `RgfxSerializer::createAccelerationStructure(size, ty)`: allocates `obj_id`, fills `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}`, posts `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f); `size==0` returns empty | `RgfxSerializer.hpp` / `.cpp` |
| Size queries | `accelerationStructureSizesWithDescriptor:` estimates from triangle count: 160 B per triangle for the structure plus a 4096 B starting page, 224 B per triangle of scratch, all rounded to 4 KiB; `heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` use the same method with 4096 alignment. **These are deliberately over-estimates** so the `VK_BUFFER` the host allocates at that size is always enough | `RgfxMetalDevice+Queries.mm` |
| Refusal table | `RgfxMetalDevice+Unsupported.mm` drops the refusals for six creation selectors and `accelerationStructureSizesWithDescriptor:`, leaving only `newIntersectionFunctionTableWithDescriptor:` (re-checked 2026-12-15 in the live package: that entry still says `RGFX_UNSUPPORTED(kRayTracing); return nil;` at line 314, so tables must be created on a pipeline state) | `RgfxMetalDevice+Unsupported.mm` |

**Compile verification (compiled inside the guest, not just edited on Windows):**

- Environment: `hhh@hhhdeiMac`, Darwin 25.6.0 / macOS 26.7.3, `xcrun clang++` using `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`.
- `cd /tmp/R5/guest/bundle && make bundle` → exit code 0, `grep -c "error:"` = 0, product `build/reims-graphics.bundle` 2,350,536 bytes.
- The new object files really went in: `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20,584 B), `RgfxMetalDevice+AccelerationStructure.o` (5,616 B).
- Product symbols: `nm -gU` shows `_OBJC_CLASS_$_RgfxAccelerationStructure`, `_OBJC_METACLASS_$_RgfxAccelerationStructure`, `__ZN14RgfxSerializer27createAccelerationStructureEyj`; `strings` contains the class name and five `newAccelerationStructureWithSize…` selectors.
- The only error in the first round was `RgfxAccelerationStructure.mm` using `rgfxLogFirst` without including `RgfxLogOnce.hpp`; after adding the include, zero errors.

**Runtime verification (real machine, after installing the new driver into the system load path):**

Test program `mtas_create.m` (`MTLCreateSystemDefaultDevice()` → create structure → ask sizes → ask encoder), second-round product (2,355,288 bytes, 00:48) installed to
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
(`/Library/GPUBundles/reims-graphics.bundle` points here), produced:

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
exit code=0
```

Three conclusions: creation really landed (the guest returns nil when the host refuses or the state is not OK, so `NON_NIL` means CREATE went over the wire and the host answered OK); 1000 triangles estimate to 167,936 / 229,376 bytes, consistent with the 160 B / 224 B estimates plus 4 KiB page alignment; at that time the encoder selector existed and returned nil (item 2 below explains how it later became a real object).

Problems this real-machine round exposed and fixed (all part of the implementation):

1. Size estimation originally read only the descriptor's own `triangleCount`, so an `MTLPrimitiveAccelerationStructureDescriptor` (geometry in the `geometryDescriptors` array) yielded 0 and 1000 triangles reported only 4096 bytes — an under-allocation. It now sums over `geometryDescriptors`, and instance descriptors count by `instanceCount` (one unit per instance, an over-estimate).
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` did not exist in the driver at all, so any app call crashed with `unrecognized selector`. Both selectors were added first (returning nil), **then turned into a real encoder**: `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` lines 1869–2118, 250 lines), implementing `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:`, `copyAccelerationStructure:toAccelerationStructure:`, both `refitAccelerationStructure:` overloads (as a full build), `copyAndCompactAccelerationStructure:toAccelerationStructure:` (as a copy) and `endEncoding`; the real machine produced `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`. **These two selectors no longer return nil; the old "still RGFX_UNSUPPORTED" sentence is history.**

**What is still missing:**

| Gap | Status | Where it is stuck |
| --- | --- | --- |
| Moving BUILD / COPY into the command stream | The guest still uses control-ring immediate messages (`RgfxSerializer.cpp` line 1110 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`, and `wire.rs` has no `RGFX_OP_*ACCEL*` at all). **2026-12-12 closed the semantics with a host-side deferred flush**: the flush point moved after that buffer's `finish_command_buffer`, vertices read the device-side copy, and same-buffer blit→build went from `-1.000` to `1.000` | Semantics are equivalent, at the cost of one extra submit; full alignment with Metal's encoding order still needs a protocol-level op family, an optimisation item |
| Intersection function table | **Added 2026-12-12**: pipeline-state creation entries (1 compute + 5 render stages), the `RgfxIntersectionFunctionTable` class, the opaque-triangle entry, and bindings for five render stages and the compute encoder are all implemented; real-machine probe `RESULT: PASS` (see "8") | Only the two translation-layer items remain — custom intersectors (box/curve) and the render-shader visible-table slot — see the measurements in "8" |
| AS creation on a heap | The snapshot has five refusals in `RgfxHeap.mm` (lines 679/685/692/699/707); **the live package implements it**: `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | The snapshot lags the live package; either recover the live package's sources or add heap id + offset to CREATE |
| Guest-side instanced builds | The snapshot body takes only `geometryDescriptors.firstObject` and demands a `vertexBuffer`; instance descriptors `return` immediately. **The live package implements it**: `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | Same "snapshot lags the binary"; the instance branch newly added in the overlay differs from the live implementation and is unverified experimental code |
| AS over the app's own buffer | Both snapshot variants return nil (`RgfxMetalDevice+AccelerationStructure.mm` lines 73/79); **the live package implements them**: selectors present, `NON_NIL`, `HIT 1.000` after a build | Same |
| Compacted-size write-back | Both snapshot overloads are `RGFX_UNSUPPORTED`; **the live package implements them**: `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | Same |

**Why the encoder works today but its semantics are not yet strict:**

The host handles CREATE / BUILD / COPY / BUILD_INSTANCES as **immediate messages on the control ring** (`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220, executed on receipt at `decode/mod.rs` line 5513), while blit / compute ops inside a classic command buffer run in GPU order. On 2026-12-12 the host closed that mismatch: a build is parked on receipt (`PendingBuild` / `deferred_builds`) and flushed only after the command buffer that follows it reaches `finish_command_buffer`, with vertices preferring the device-side copy (guest mappings are not written back once the GPU has written them; only CPU-filled data is non-zero). Same-buffer blit→build `STREAM_HIT_DISTANCE` therefore moved from `-1.000` to `1.000`, `stream2` / `stream3` turned positive too, and `query` / `inst` did not regress. Strict alignment with Metal's encoding order still requires making BUILD a command-stream op (guest `RgfxEncoder` append → host `decode` op branch), but that is now an optimisation rather than a gap.

In one sentence: **creation, binding, triangle builds, ray queries, instance builds, heap creation, AS over the app's own buffer, compacted-size write-back and same-buffer blit→build all work in the live driver package, with real-machine `HIT_DISTANCE: 1.000` (including instance hits through a TLAS); the only genuine gap left is the intersection function table.**

### Function pointers and binary functions

- `functionHandleWithBinaryFunction:` → nil. The wire's classic function-handle command (0x236) exists; what is missing is the `MTL4BinaryFunction` object itself: no compilation, no serialization, so a handle has nothing to refer to.

### Dynamic libraries: two real implementations, four refusals

This section was originally written as "all nil, the wire has no such layer"; it contradicted the source and was corrected on 2026-12-12:

| Entry | Reality | Evidence |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **Real**: requires `MTLLibrary.type == MTLLibraryTypeDynamic`, goes through `RgfxDynamicLibrary` + `createDynamicLibrary`, returns the object only after the host answers OK; a non-dynamic library answers `MTLBinaryArchiveDomain` 5 (the same sentence measured on an x86 Mac) | `RgfxMetalDevice+Pipelines.mm:680`; `RgfxSerializer.cpp:1530`; `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` in `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **Real**: reads the `.metallib` in the file and reports errors the way an x86 Mac does (nil URL, unreadable file, missing AIR slice, wrong type) | Same file from line 725 |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | Still nil, `MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

Whether they are usable also depends on the host: when the capability bit `RGFX_FEATURE_DYNAMIC_LIBRARIES` is unset, `setCarriesDynamicLibraries(false)` makes the first two answer unsupported as well (`RgfxMetalDevice.mm:1356`). The accurate statement is "protocol and guest side both exist; it works once the host reports that capability".

### Argument layout objects

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Our arguments are built by the host from descriptor layouts (`RgfxArgumentEncoder`) and never use Apple's layout-object model, so a layout object on the guest side has no semantics to reach the wire.

### Resources, sparse and others

| Entry | Returns | Why |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (both overloads) | nil + `MTLTensorDomain` / `InternalError` | No tensor command on the wire and no host backend |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | The device builds no sparse heaps, so placement sparse has nowhere to land |
| `newSharedTextureWithHandle:withResourceIndex:` | **Implemented 12-14**: forwards to `newSharedTextureWithHandle:` and returns a real shared texture | The old "nil, the device chooses resource IDs" contradicts the source: `RgfxMetalDevice+Resources.mm:354/378`, whose comment says "the shared handle is named by the id the producing process gave it; the opener keeps that id and the caller's resourceIndex is not forced on it" |
| `newTextureViewPoolWithDescriptor:error:` | **Implemented 12-14**: `RgfxTextureViewPool` (non-nil) | The old "view pools do not exist on the wire" contradicts the source: entry at `Unsupported.mm:299`, `@implementation` at line 1440; inside is an array of `resourceViewCount` slots, `setTextureView:atIndex:` really creates views (`newTextureViewWithPixelFormat:` and friends), and `rgfxStore:atIndex:` registers the view in the name table argument tables resolve through and returns `gpuResourceID` |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | No corresponding concept on the wire |
| `newRenderPipelineStateWithTileDescriptor:…` (sync and async) | with an error callback | No tile-pipeline creation on the wire; tile rendering is only partly available through render passes |
| `newLogStateWithDescriptor:error:` | error `MTLLogStateErrorDomain` / `Invalid` | Shader log state exists neither on the wire nor in the host runtime |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | Metal 4's ML encoder: zero `MACHINE_LEARNING` commands on the wire |
| `MTL4Queue`'s `signalDrawable:` / `waitForDrawable:` | logs unsupported | Presentation still goes through the classic drawable; the Metal 4 queue has no present semantics |
| `MTL4Queue`'s `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | logs unsupported | No wire commands for sparse page mapping |

## 3. Accepted but degraded, and two implementations once mislabelled as no-ops

These rows do not error, but they really do less than asked; callers easily assume full effect:

| Entry | Reality |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **No longer drops the stride as of 12-14**: it records both the address and the stride in the `_bufferStrides` dictionary, and the render encoder really sends `setVertexBuffer:offset:attributeStride:atIndex:` when consuming the slot (`RgfxMetalDevice+Unsupported.mm:987–995` records, `:1364` uses). The old "stride is dropped" was 12-08 snapshot behaviour |
| `renderCommandEncoderWithDescriptor:options:` | The encoder is really built (forwarded to the no-options variant); options are dropped: Metal 4's parallel/suspend split has no equivalent on the classic wire (`Unsupported.mm:550`) |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`, and `MTL4Queue` add/remove residency | The guest side **really tracks**: `RgfxResidencySet` is implemented (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1` (`RgfxResidencySet.h:62`), use counts recorded with NSCountedSet, allocations in commit order, IOSurfaces named at commit; the wire sends no residency command because the host keeps those allocations resident from creation to release anyway, so the semantics already hold |

**Two implementations the earlier draft got wrong (they are not no-ops):**

- `setImageblockWidth:height:` behaves differently in three classes (rewritten after the 12-14 review; the earlier paragraph conflated all three): **the classic `RgfxComputeCommandEncoder` really encodes** (`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → host `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`, `rt_platform/compute.rs:363`); **the ICB's `RgfxIndirectComputeCommand` also really encodes** (`RgfxIndirectCommandBuffer.mm:1120`); **`RgfxMTL4ComputeEncoder` is still empty** (`RgfxMetalDevice+Unsupported.mm:1152` is `(void)width; (void)height;`). So the first section's "MTL4 encoder is a no-op" was right, and it was the earlier draft that judged it wrong.
- `MTL4CommandBuffer`'s `pushDebugGroup:` / `popDebugGroup`: forwarded to the classic buffer and really effective (the earlier draft said so too; kept).

If some app behaves oddly under Metal 4, check this table first: it may be taking the "accepted but degraded" path.

## 4. Why these cannot be done: five root causes

1. **No corresponding package on the wire.** Counters, ML, drawable, tensor, pipeline collections, view pools — search `wire.rs` for the command names and none appears. (The view-pool object itself is now implemented; only its wire command is missing.) Adding an op is not one line of code: guest encoder, host decoder, Vulkan backend and the C header must all change together.
2. **No corresponding host backend.** Even with the package built, the host needs something to execute it: tile pipelines, sparse heaps and ML inference have no existing implementation.
3. **Some Metal 4 semantics live on Apple's private objects.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, layout objects — their behaviour is defined inside Apple's driver and the bundle can only build equivalents; an equivalent either needs a new wire command or cannot know Apple's binary format at all.
4. **Structural conflict with the classic wire protocol.** Metal 4 is "bind by table, schedule by thread, submit by queue"; the classic wire is "bind per slot, schedule per group, one queue". What maps, we mapped (table→per-slot, threads→groups, commit→classic commit); what does not (indirect threads-per-grid, parallel render encoder options) can only be left unencoded rather than faked.
5. **Some are one link short.** Ray tracing is that class, and 2026-12-12 advanced it by two links: host Vulkan backend (`rt_platform/acceleration.rs`, 105,071 bytes), six wire commands, host decoding, guest binding, the guest `MTLAccelerationStructure` object class with four creation entries, **and the build encoder (`RgfxAccelerationStructureCommandEncoder`, really sending BUILD/COPY, real-machine `HIT_DISTANCE: 1.000`)**; even instance builds, heap creation and compacted-size write-back pass in the live package (see "second real-machine test" below). The link that was still listed as missing, the intersection function table, was closed in pipeline state (entries, five render stages plus the compute encoder, and the render shader reading a visible-table slot all pass on the real machine); what is still open is only 8.16 — one dispatch with several tables each carrying its own intersector parameters — plus the device-level `newIntersectionFunctionTableWithDescriptor:` that still returns nil. **The earlier wording \u201cthe intersection table is the only thing left\u201d is void as of the 2026-12-15 review; see section 9.**

## 5. What each remaining capability would still need

| Capability to add | Where to touch | Difficulty |
| --- | --- | --- |
| Metal 4 ray tracing | The build encoder already works, and instance builds, heap creation, AS over the app's own buffer and compacted-size write-back all pass in the live package. Two things remain: (1) move BUILD / COPY from control-ring immediate messages to command-stream ops (guest `RgfxEncoder` append, host `decode` op branch); (2) the intersection function table (the host needs a callable table plus SBT mapping first) | Ordering: a blit that fills vertices in the same buffer must run before the build, so it ultimately has to be a command-stream op rather than execute-on-receipt (today the host's deferred flush makes it equivalent); the intersection table waits for the binary-function / function-handle chain |
| Metal 4 compiler / pipeline collections | New ops: pipeline descriptor → binary; plus collection serialization | Equivalent to opening a second compile path on the host, to be merged with or set beside the classic pipeline compilation |
| Counters / timestamps (`MTL4CounterHeap`) | A new GPU timestamp query op plus a host `vkCmdWriteTimestamp` path | Time-domain conversion, resolve buffer layout |
| ML encoder | A whole family of new ops and a backend | Complete blank today, nothing to reuse |
| Sparse / placement sparse | Host sparse heap plus page-mapping commands | The QEMU device's memory model must express "unmapped pages" |
| Metal 4 queue drawable | Present-semantics ops | Must unify with the classic drawable present path, or there will be two timings |

## 6. How to check it yourself

```sh
# these classes really exist in the file
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# these entries refuse
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# does the wire really carry a class of commands
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# ray tracing: are the guest object class and creation entries there (there = implemented)
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# ray tracing: the build encoder is a real object (not a refusal)
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# ray tracing: which points still refuse (those are the gaps)
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

If a search finds nothing, that capability truly does not exist on the wire; if it is found but still refused, it is "not finished yet" — the table in section 5 tells you which layer is missing.

## Ray-tracing stub implementation reality (updated 2026-12-12)

All conclusions below come from real-machine runs inside this machine's macOS guest, not from inference after a successful compile.

### Implemented, with runtime evidence

| Item | Status | Evidence |
|---|---|---|
| Four creation entries including `newAccelerationStructureWithSize:` | Real objects | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | A real encoder object (previously nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | Really posts `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` (Completed) |
| Host `build_triangles` vertex source | The guest's Shared buffer has no matching Vulkan buffer, so CPU bytes are written directly | `HIT_DISTANCE: 1.000` |
| Compute kernel querying through `acceleration_structure<>` | Real hit | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | Really posts the COPY message (wire `0x221`) | Works |
| `refit` / `copyAndCompact` | Implemented as a full build / as a copy | Semantically equivalent, not optimal |

Hit criterion: ray origin=(0.2,0.2,1.0), direction (0,0,-1), triangle (0,0,0)-(1,0,0)-(0,1,0), geometric distance exactly 1.0; measured `1.000`.

### Not implemented, and why

| Item | Reason |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **Added 2026-12-12**: it borrows the visible-table vocabulary (`FUNCTION_TABLE_CREATE`'s `_pad` set to 1 as a kind), opaque-triangle entries write a reserved word, bindings reuse `FUNCTION_TABLE_SET`. The device-level entry still returns nil (no pipeline state, so no handles to fill), while all six pipeline-level entries pass |
| ~~"blit writes vertices first, then build, in the same command buffer"~~ | **Fixed 2026-12-12**: the build is deferred until after that buffer submits and vertices read the device-side copy; `mtas_stream` / `stream2` / `stream3` all read `1.000`. See the next section |

### Second real-machine test, 2026-12-12: four "gaps" are actually implemented

The previous edition listed heap creation, AS over the app's own buffer, instance builds and compacted-size write-back as gaps, based on the source snapshot. Rerunning against the driver package actually installed (2,477,744 B, `Contents/MacOS/reims-graphics`) inside the guest, all four pass:

| Item | Measured output | Conclusion |
|---|---|---|
| Instance (top-level) build and traversal | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | Real: the TLAS builds, a ray through `intersector<triangle_data, instancing>` hits the triangle inside the instance at distance exactly 1.0 |
| Creation over the app's own buffer (`newAccelerationStructureWithBuffer:offset:`) | Selector present; returns `NON_NIL`; build `OVER_BUFFER_BUILD_STATUS: 4`; `OVER_BUFFER_HIT: 1.000` | Real: the structure truly sits on the app's buffer and can be built and hit |
| Compacted-size write-back (`writeCompactedAccelerationStructureSize:toBuffer:offset:`) | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | Real: after the build the size is written into the target buffer, the value being the page size the structure occupies |
| Creation on a heap (`MTLHeap newAccelerationStructureWithDescriptor:`) | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | Real: the heap reports sizes, hands out structures and they build |

Reproduction commands (inside the guest; test sources named in each line):

```sh
# instances: mtas_inst.m (BLAS triangles + a one-instance TLAS + instance traversal)
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# own buffer / compacted size: mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# hit after building over the own buffer: mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# heap: mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### The original gap: blit then build in the same command buffer (fixed 2026-12-12)

The original judgement was "the build goes out as a control-ring immediate message, so the blit-then-build order inside one command buffer is unreliable". Measurements confirmed the ordering was the root cause, **not the source of the vertex bytes**: the host-side A/B (`REIMS_BUILD_NO_CPU_BYTES`, where the build never touches the guest's CPU mapping) reached the same conclusion, and the triangle regression stayed green.

The real chain was two mistakes at once:

- **Executed too early**: BUILD is a control-ring message, so the host immediately submits a one-shot command buffer and waits on a fence; the vertex-writing blit is still inside the guest's command buffer and only submits at `commit`. The build always ran before the blit and the structure held nothing.
- **Vertices read from the wrong place**: the guest buffer's CPU mapping **is never written back by the GPU**, so no matter how late the build runs, the mapping holds the buffer's initial zeros; the device-side copy is correct once the build runs late enough.

The fix (`graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs`):

1. The deferred build's flush point moved from "before the next command buffer **starts**" to "**after** that buffer's `finish_command_buffer`", that is, after the buffer has been submitted to the queue. The build's copy can then read the bytes the earlier buffer's blit wrote.
2. Build inputs prefer the device-side copy; only when the guest mapping really holds data (CPU-filled, not all zeros) are CPU bytes used directly. Both "CPU fills vertices" and "GPU fills vertices via blit" paths are correct, and the instance path does not regress.
3. The post-copy barrier's `dst_access_mask` gains `SHADER_READ` (the spec requires build input buffers to synchronise with `ACCELERATION_STRUCTURE_BUILD` + `SHADER_READ`); the CPU-fill path gains a `HOST → ACCELERATION_STRUCTURE_BUILD` `HOST_WRITE` barrier.

Real-machine measurements after the fix (same exe, 2026-12-12):

| Probe | Before | After |
| --- | --- | --- |
| `mtas_stream` (blit→build in one buffer) | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` (blit submitted separately, then build) | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` (an extra empty buffer inserted) | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` (CPU vertices + deferred build) | `1.000` | `1.000` |
| `mtas_stream5` (CPU vertices + unrelated blit) | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | no regression |

Host logs agree: before, `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]` (all zeros); after, `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]` (exactly that triangle).

The only related gap left is the intersection function table. The build still runs through a deferred flush rather than an op in the guest command stream; the semantics are equivalent and it costs one extra submit, so if BUILD ever becomes a command-stream op these two deferral paths can be deleted.

### Note: the source snapshot lags the binary

The guest sources in the repo's `overlay/guest` are a 12-08 snapshot: instance branches, heaps, own buffers and compacted sizes really are absent from it (which is why the previous edition recorded them as gaps). Rebuilding the driver from that snapshot (`make -j6 bundle`) and measuring actually regresses: `HIT_DISTANCE: -1.000`, no triangle is hit; reinstalling the original package restores `1.000` immediately. Therefore:

- live capability is judged by the **binary package**, and this document is written from measurement;
- the instance branch newly added in the snapshot (`RgfxSerializer::buildAccelerationStructureInstances` + encoder branch) is **unverified experimental code**, different from the live implementation, and cannot be counted as verified capability;
- to remove the inconsistency entirely, the guest sources matching the live package must be recovered and merged into the overlay, rather than patching the old snapshot.

## 7. Stub audit (2026-12-12): going through every stub, one by one, on whether it really works

Method: pull every `RGFX_UNSUPPORTED` / `return nil;` out of `overlay/guest/bundle/src/*.mm` (about 270 sites), group them by refusal message into 48 classes, then check each class against the host's `wire.rs` commands, the `decode/` branches, the `reims-vgpu-vulkan` backend and real-machine probes. Conclusions fall into four kinds, not two:

| Kind | Examples | Judgement |
| --- | --- | --- |
| ① Really absent | tensor, Metal 4 counter heap, ML encoder, sparse/placement sparse, GPU-side loop/conditional, tile pipelines, pipeline collections, the four dynamic-library variants, depth bounds and colour-attachment mapping (not even an op on the wire) | Zero commands on the wire and no host backend. The stub is correct |
| ② It already works; only some guest entry still refuses | Visible function tables: host `RGFX_FEATURE_FUNCTION_POINTERS` set (real machine `SUPPORTS_FNPTR: 1`), the three commands `FUNCTION_HANDLE_CREATE`(0x236) / `FUNCTION_TABLE_CREATE`(0x237) / `FUNCTION_TABLE_SET`(0x238), host `decode::function_table` and Vulkan `RtFunctionTable` all present; the guest compute pipeline's `+tableOfPipeline:` (`RgfxFunctionTable.mm`) can build tables too | Not "the host lacks it". **The render-stage setters no longer refuse either**: `RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` all forward to `newVisibleFunctionTableWithDescriptor:stage:` (line 1559) and really build a table for this pipeline and stage (landed in 8.1). The earlier "render-stage setters still refuse" was 12-08 wording |
| ③ Snapshot lags the live package | Instance builds, heap creation, AS over the own buffer, compacted-size write-back, and AS entries other than the intersection function table | All pass in the live package (see "second real-machine test"); the repo snapshot still holds stubs |
| ④ Conditional stubs, not gaps | All 10 `residency sets` sites are inside `#if RgfxMakesResidencySets`; 27 `kNoMeshes` guards mean "this encoder has no mesh pipeline"; `function pointers, where the host makes none` is decided by `supportsFunctionPointers` | Platform branches / preconditions — do not treat them as missing implementations |

One **false gap** found and fixed during the audit: the guest's `supportsRaytracing` always answered NO — the host's `rt_platform/answers.rs` hard-coded it to `Some(false)`, although acceleration structures had long worked. Real-machine measurement before the fix:

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- false gap: structures build and hit, yet the capability bit says no
DEVICE_INTERSECTION: NIL      <- device-level entry still nil (Metal builds tables from pipeline state); pipeline level already works
```

The device-level `newIntersectionFunctionTableWithDescriptor:` stays nil: it has no pipeline state and therefore no handles for that stage to fill — the same reason as the device-level visible-table entry. The real table-creating entries are the ones on pipeline state, all wired on 2026-12-12; see "8. Intersection function tables and render visible tables".

The fix is in two places, and either alone does nothing:

1. `rt_platform/answers.rs`: `Facts` gains `raytracing`, valued by whether `VK_KHR_acceleration_structure` is really enabled after the RT device is created (only if `device.extensions()` contains it); `identity`'s `supports_raytracing` follows it instead of the hard-coded `Some(false)`, with a unit test added.
2. `graphics/device_info.rs`'s `lane()`: it used to **force `supports_raytracing` (along with `supportsRaytracingFromRender`, `primitiveMotionBlur` and others) back to `Some(false)`** — conservative wording from the old experiment stage. The first fix did not take effect because of this — before the fix the host logged one true and one false line:

```
REIMS_RT: acceleration_structure_enabled true        <- platform computed it correctly
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- bit 13 (supportsRaytracing) smashed back to 0 by lane()
```

After removing `supports_raytracing` from the forced-false list:

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- bit 13 = 1, bit 14 (function pointers) = 1
guest probe: SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender` was still left false: rays from fragments had not been measured yet, to be flipped once a probe existed (**already flipped: the fragment probe `fragrt.m` passed on 2026-12-13 and it became `true`; see 8.12**). Regression: after the fix `mtas_stream` / `mtas_query` / `mtas_inst` still read `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN`, no fallback. This mattered more than adding stubs: apps usually ask `supportsRaytracing` first, and a NO sends them down the raster path, so the ray-tracing implementation never gets a chance.

The function-pointer row needs saying too: `newVisibleFunctionTableWithDescriptor:` returning nil on the **device** follows Metal's own deprecated entry (tables are built by pipelines) and is not a host gap; the one that can really build tables is on `MTLComputePipelineState`, and it is implemented.

Intersection function tables are now complete on the real machine (2026-12-12; see "8"): pipeline-state creation entries, the vocabulary, the opaque-triangle entry, bindings for five render stages and the compute encoder all exist, and the real-machine probe reads `RESULT: PASS`. What still cannot be done: custom intersectors for boxes/curves (`setFunction` can only fill triangle-acceptable words, and the translation layer still answers `not_implemented` for box/curve intersections), and the slot where a render shader **reads** a visible function table (the translation layer reports `DrawInput { cause: Slot }`). Both boundaries are documented with measured evidence in "8".

## 8. Intersection function tables and render visible tables: measurements after completion (2026-12-12)

Earlier sections recorded "intersection function tables" as the remaining real gap; this section describes the state after completion. The conclusion first: **intersection-function-table objects, vocabulary, the opaque-triangle entry, and bindings for five render stages and the compute encoder are all wired, and the real-machine probe reads PASS**; render-stage visible tables can also be built, filled with handles, bound and submitted. Only two things still cannot be done, both in the vendored translation layer rather than guest stubs: custom intersectors (box/curve) and "a render shader reading a visible-table slot".

### 8.1 What changed

Guest side (live package sources at `~/r/guest/bundle/src`):

| File | Change |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | New `RgfxIntersectionFunctionTable` (implements `MTLIntersectionFunctionTable`): `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` and its range form; `gpuResourceID` / `allocatedSize` / `resourceOptions` filled from the create reply. `setBuffer:offset:atIndex:` and `setBuffers:` only log once and are not sent (the host has no intersection-function argument channel) |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable` (the same `FUNCTION_TABLE_CREATE` with `_pad` set to 1 as the kind), `setFunctionTableEntriesOpaque` (entry id written as `0xFFFF…FFFF`, the "there is no handle" id) |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:` changed from `RGFX_UNSUPPORTED("ray tracing")` to really building a table (stage 0) |
| `RgfxRenderPipelineState.mm` | The five `newXxxIntersectionFunctionTableWithDescriptor:` plus `newIntersectionFunctionTableWithDescriptor:stage:` changed from forwarding to the device / returning nil into building a table for this pipeline and the matching stage; the five `xxxFunctionHandleWithFunction:` changed from empty to forwarding to `functionHandleWithFunction:stage:`; the five `newVisibleFunctionTableFromXxxStageWithDescriptor:` changed from forwarding to the device (which is always nil) into forwarding to this pipeline's stage variant |
| `RgfxCommandObjects.mm` | The compute encoder's 2 selectors and each of the 5 render stages' 2 (single and range) `setIntersectionFunctionTable(s)` changed from empty into really sending `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)`: intersection tables and visible tables share vocabulary and binding semantics exactly |

Host side:

| File | Change |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | New `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX`, commented as an opaque-triangle entry, not a handle |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set` changed from "one message, one `set_functions`" into splitting runs by kind: handle runs go to `set_functions`, opaque runs to `set_opaque_triangles`, ranges advanced segment by segment |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | The trait gains `set_opaque_triangles(range)`, documented as "reserved word, triangle candidates accepted as they are" |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | Implementation: `range.location` beyond 32 bits counts as `u32::MAX`, out-of-range is an RT refusal and counted (`RtRefusal`) |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | Fake implementation: entries move from the `set` to the `opaque` set, out-of-range not set |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `VisibleFunctionTable` gains `set_opaque_triangle(index)` and `set_opaque_triangles(first, count)`, writing `FunctionHandle::RESERVED_WORD` (consistent with the word layout in `bind/table.rs`) |

### 8.2 Real-machine probes (live package, exe 256,009,216 bytes)

Intersection function tables (`mtas_itable`: one compute-pipeline table plus one render fragment-stage table, four entries each, filled with opaque and nil, bound to buffer 0, then a triangle drawn):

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

Render-stage visible table (`mtas_vftbind`: `functionHandleWithFunction:stage:` gets a handle → build a fragment visible table → `setFunction:atIndex:` → bind to buffer 0 → draw a triangle):

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 The two things that still could not be done then, and the evidence (item 2 was fixed in 8.15)

1. **Custom intersectors (box/curve)**. The vocabulary can be written and bound, but the translation layer still answers `Unsupported::not_implemented(Feature::IntersectionFunctionTable)` for box/curve intersections (`intersection_candidates` and `select_table` in `vendor/metal2vulkan/.../lower/raytracing/mod.rs`): only the shape where "every reader is an intersect call and reads this one table" is accepted. So what can be expressed today is the "triangle candidates accepted as they are" half of the Metal contract; custom box/curve intersectors wait for the backend to implement that feature.
2. **The slot where a render shader reads a visible table**. Building the table, the handle, binding and submission all work (PASS above), but a fragment shader that really takes the table as input gets its pipeline refused by the translation layer:

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

The same probe with the table parameter removed from the shader, keeping only the binding, reads `RENDER_PIPELINE: OK`, `COMMIT: COMPLETED`. So the boundary is clear: **render-stage table objects and bindings are implemented; reading the table is still stuck at the translation layer's render input slot**.

*(2026-12-14 review: this item **has been fixed**, see 8.15 — the runtime no longer accepts only ordinary buffers with `kind == BufferKind::Buffer` when building render inputs; all three BufferKinds now enter the descriptor as read-only buffers. The paragraph above and the error text are kept as history; do not use them to judge "reading tables from render is impossible".)*

Intersection-function arguments (`setBuffer:offset:atIndex:`) are only logged once on the guest side and not sent: the host has no channel for intersection-function arguments, and sending them would be refused anyway; saying so is better than pretending to support them.

### 8.4 The AIR front end for custom intersectors (late 2026-12-12, committed `71a19d3`)

Before the change, MSL with intersection functions could not even get into AIR: `metal2vulkan-air`'s decoder hit a wall at the first metadata step because `air.intersection` was not in `abi/module.rs`'s known key table.

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

Now that works: `air.intersection` is recognised as `Named::Intersection`, the function, candidate kind (judged by the `air.bounding_box` / `air.triangle` / `air.curve` tag) and parameter count are read per entry, packed into `AirAbi::intersection_functions`, and registered as a library-function entry by symbol name (`EntrySource::Intersection` goes through `FunctionSource::Visible`). Checked against real-machine AIR:

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5` is exactly `origin / direction / min_distance / max_distance / primitive_id`, matching the WWDC20 expansion, with no extra binding buffer. Intersection functions now carry names too (taken from the symbol at decode), `Entry` has an extra `intersector: entry word → function`, and dispatch uses it directly instead of building another table in lowering.

**This only reaches "can decode, can register" — it does not hit yet.** Not a line of the runtime dispatch is written, behaviour is exactly as in 8.3, so the documentation wording is unchanged. Three things are still needed to really run it:

1. In `lower/raytracing/emit.rs`'s `traverse()`, AABB candidates (type 1) are currently skipped outright; they must instead fetch the candidate box, call the intersection function and, on acceptance, emit `OpRayQueryGenerateIntersectionKHR(t)`.
2. The intersection-function call has to be synthesised in the canon layer — `intersect()` is an intrinsic and AIR has no indirect call to the table entry; `devirt`'s "rewrite the indirect call" route is empty for it. `link.rs`'s `Candidate { word, def }` and `LinkedName.handle` already provide "entry word → imported function"; what is missing is the block, the call and the return-value selection.
3. Intersection functions reading extra buffers (`setBuffer:offset:atIndex:`) is still not sent from the guest, and the host has no such channel.

That is the accurate shape of this gap: **not "the AIR front end has no intersection functions at all", but "the front end has them, the dispatch does not"**. One note on where AIR comes from: the guest has no `metal` command-line compiler, and `MTLBinaryArchive` serialisation yields only a 102 B empty file; what works is the same-layer private SPI `-bitcodeData` (two probe lines: declare the protocol, then `[(id<SPIProbe>)fn bitcodeData]`).

### 8.5 Intersection function signatures decoded; the remaining dispatch scope narrows (late 2026-12-12, committed `6ebc59b`)

Dispatch must call intersection functions, so their signature must be known first. Apple's bounding-box signature is fixed at five items in fixed order, and the result is a struct with `accept_intersection` and `distance`. These are no longer "the documentation says so" but data retrievable in code: `abi::IntersectionFunction::layout()` yields `Vec<IntersectionParam>` (`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`) and `IntersectionResult { accept, distance }` by kind and parameter count; triangles, curves and anything with fewer than five parameters return `None` (those keep refusing — calling with wrong parameters is not allowed). Real-machine check: `box_isect.air` prints `params=5`, `layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`; three unit tests pass.

One sentence from the previous edition is corrected along the way: **the SPIR-V side does have a channel for "compile a second function"**, contrary to what was written. `spirv/builder/module.rs:984`'s `kept_routine(ret)` exists for functions "defined once by lowering, called in several places" (already used by texel/sampling emulation), `function.rs:339`'s `param(ty)` adds parameters, and `ops/memory.rs:191`'s `call(func, args)` emits `OpFunctionCall`. So "one five-parameter function returning `{accept, distance}` in the same module, called from `traverse`" is possible at the builder level.

Only one thing is really left, and the scope is narrower than before: **compile the intersection function's own AIR body into that routine**. Today `lower/emit.rs:1645`'s `emit_module` takes only `e.module.func(e.func)` (the entry body), `EmitCx::for_new_function` (`emit.rs:288`) is "a wrapper around the same body, same entry, same plan" and cannot swap in another AIR function body; `Entry` (`canon/mod.rs:234`) is the whole canonicalisation (`ep`, `cfg`, `dom`, `structs`…) produced for one entry function, with no second copy. So the minimal cut for dispatch is: **let canon produce a lowerable unit for a non-entry function**, then compile it in lowering with `kept_routine`, and finally hook up `traverse`'s AABB branch and `GenerateIntersection`. This is still a core-layer change, not a few lines, but the boundary is clear now — no longer "we do not know whether it can be done".

### 8.6 Signatures now really read from AIR; `Stage::Intersection` wired (2026-12-12)

8.5's "`layout()` yields five items by kind and parameter count" was an **inference**: parameter count and kind correct, order assumed from Apple's documentation. It is now **really read**: the five parameter ids and the result fields live in the `!air.intersection` node's sub-lists (result list first: `air.accept_intersection`, `air.distance`; parameter list after: `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id`, each carrying `air.arg_type_name`, `air.arg_name`, `air.arg_unused`). They are **not** on the function parameter attributes — reading attributes first measured `attrs=[]`, so the previous edition's assumption had no data behind it.

The fix: `abi/module.rs`'s `intersection_signature()` walks that node and records `params_roles` and `result` into `IntersectionFunction`; `layout()` returns `Some` only when "the first five ids are exactly Apple's five and in the same order", and any reordering, missing item or missing tag yields `None` (keep refusing, never call with wrong parameters). Measured, `box_isect.air` prints `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, and three new unit tests (reorder refused, untagged refused, four parameters refused) cover each case.

At the same time `Stage::Intersection` is really added to the ABI: two patches in `metal2vulkan-air` (`stage_bit`, which belongs to no stage bit and returns 0, and `max_total_threads`, `None`), and five in `metal2vulkan` (reflection refusals, the `Payload` slot refusal, `library::FunctionStage::Intersection` (the variant already existed, TYPE 6), `memory::static_root::stage_of` changed to return `Result` so the caller refuses, and the stage default block in `stage_io::plan` left empty). Build `EXIT=0`, full run 617 passed / 1 failed (the only failure is still the old case missing the `metal2vulkan-validation/.../engine` fixtures directory, unrelated to this change).

**This step changes no runtime behaviour**: intersection functions are still refused wholesale at `lower/raytracing/mod.rs:1265` (`Feature::IntersectionFunctionTable`), with not one line faked through. It only turns "where do parameters come from, what is the result, can it be a compilable unit" from guesswork into measured data.

### 8.7 The base for dispatch: an intersection function is now "a second compilable function in the same module" (2026-12-12)

The sentence left by 8.5/8.6 was "`emit_module` only compiles the entry body". That is now dismantled, in three steps:

1. **canon side**: `Entry::function_entry(func, ep)` (around `canon/mod.rs:337`) uses the same module and the same structs/samplers/facts, recomputes `cfg`/`dom` for `func`'s own body only, and returns an `Entry` view lowerable as an independent unit. It does **not** touch the old invariant "a module has exactly one defined function" — that constrains `Entry` construction, not views.
2. **select side**: `Plan` gains `intersector: Option<Intersector>` (`intersector = def + intersection EntryPoint + its own Plan`). After the entry plan is computed, `select()` recursively runs `select` on the function `e.intersector` names, boxing the second `Plan`. The recursion cannot spin: `function_entry` clears the view's `intersector` to `None`.
3. **emit side**: after `declare()` and before the entry function, `emit_module` uses `emit_intersection_function()` to structure the second body into a SPIR-V function and `finish()` it, storing the resulting `FuncId` in `EmitCx::intersector`; the entry's `traverse` then takes the callee from there. Callee is compiled before caller, sidestepping the builder's `UnfinishedFunction` restriction; `declare()` is module-level (types, globals, shared routines) and both functions share one copy, no duplicate declarations.

Status: `mtv-check.sh` EXIT=0, full air tests 617 passed / 1 failed (the only failure still the missing validation fixtures). **Runtime behaviour still unchanged in every line**: `lower/raytracing/mod.rs:1265` refuses wholesale as before and `traverse`'s AABB branch still does not commit, so merging it adds no "looks supported" illusion.

Three things remain, each with a concrete boundary:

1. **Emitting the intersection function's signature**. The entry's `OpFunctionParameter`s are currently emitted only for bindings (buffer/texture/AS); the intersection function's five are **value parameters** (`vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`) returning `{ bool accept, float distance }`. `ParamRole::IntersectionArgument(_)` only hooks `LowerFamily::RayTracing` in lowering and has no "emit as a function parameter" implementation — it must be added.
2. **The call at candidates**. `traverse()`'s AABB branch must take `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)` as `primitive_id`, call `EmitCx::intersector` with the query's own `origin/direction/tmin/tmax`, emit `OpRayQueryGenerateIntersectionKHR(distance)` when `accept` is true, then `Proceed`.
3. **Drop the refusal**. At `lower/raytracing/mod.rs:1265`, `refuse(Feature::IntersectionFunctionTable)` becomes "allow when `plan.intersector` exists".

One verified note so nobody walks in circles: **the primitive id of an AABB candidate is obtainable**. `SPV_KHR_ray_query` places only one restriction on `OpRayQueryGetIntersectionPrimitiveIndexKHR` — undefined when `ProceedKHR` has not returned true — unlike `GetIntersectionBarycentricsKHR` / `FrontFaceKHR`, which additionally require the candidate to be a triangle. So "take the bounding-box intersector's `primitive_id` from `Candidate`" is legal on Vulkan, and this route works without falling back to "inline it into our own traversal only".

### 8.8 All three remaining items done: signature, call at candidates, dropping the refusal (2026-12-12)

The three items listed in 8.7 all landed the same day, one by one:

1. **Signature emission** (`emit_intersection_function` in `lower/emit.rs`). The intersection function is no longer emitted as `mb.function(void)` but with a real signature: five `OpFunctionParameter`s — `vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id` — returning an `OpTypeStruct` `{ bool accept, float distance }`. Parameters are `hold`-ed into `EmitCx` in AIR's `Value::Arg(0..4)` order, and the body reads exactly those five values, one-to-one with the five operands at the call site.
2. **The call at candidates** (`traverse` in `lower/raytracing/emit.rs`). After the triangle commit inside the loop, a new block: when the candidate type is a bounding box (`OpRayQueryGetIntersectionTypeKHR` == 1), take `OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)` as `primitive_id`, call the intersection function with the query's own `origin/direction/tmin/tmax`, `composite_extract` `accept` and `distance`, emit `OpRayQueryGenerateIntersectionKHR(distance)` when `accept` is true, then `Proceed` to the next round as before.
3. **Drop the refusal** (`lower/raytracing/mod.rs`). The table-parameter guard changes from "refuse wholesale when there are intersection candidates" to "allow when the plan has a callable intersection function (`cx.entry.intersector.is_some()`) or when there is a non-candidate table", refusing only when a table is held with no callable function.

A **call gate** was added as well, to prevent "a table binds some other function yet we call our own intersector": `Intersector` carries a `word` (the `FunctionHandle` word the table entry selects it by), brought to the emit side as `EmitCx::intersector_word`; the bounding-box branch first reads the table entry word by the candidate's `InstanceShaderBindingTableRecordOffset`, and **calls only when it equals this `word`**. Empty tables, unbound tables, empty entries, the opaque-triangle reserved word (1) and other functions' words all skip the call and the candidate follows the triangle rule. So "to call or not" is decided by the runtime table contents, not faked at compile time.

New SPIR-V surface: `RayQueryInst::Generate { query, t }` (`OpRayQueryGenerateIntersectionKHR` = 4475), `builder::ops::ray::ray_query_generate`, the serialised value list and the `Write::Pointer` branch; in `spv.rs` 4475 loses its `#[cfg(test)]` (the matching `Debug for Op` arm removed too, or the non-test match would not be exhaustive).

**Local verification** (no validation profiles on this machine, so "really compile an entry" cannot be reached; structural level only):

- `mtv-check.sh` EXIT=0 (`cargo check -p metal2vulkan -p metal2vulkan-air` clean).
- Full air test run, 619: 617 passed / 1 failed / 1 ignored. The only failure is still the old `container::tests::committed_air_fixtures_parse_and_link` missing `metal2vulkan-validation/fixtures`, unrelated.
- `metal2vulkan`'s three `engine_intersector` tests all pass, but without profiles on this machine they **visibly skip** and are not treated as evidence.

**What is still needed for "really called"**: what passed this round is the emit side and the table-entry gate. For the runtime to have a word to read, "the table must really contain this `word`" — the guest's `MTLIntersectionFunctionTable setFunction:atIndex:` goes through the visible-table path (`FUNCTION_TABLE_CREATE` + `function_table_set`, writing a `FunctionHandle` word), and the host's `RtFunctionTable` wraps `rt::VisibleFunctionTable`, so both chains agree on word layout (`pipeline::table::FunctionHandle`). The next step is therefore a real-machine probe: compile a kernel with `[[intersection(bounding_box)]]` on the guest, get that intersection function's handle via `functionHandleWithFunction:`, `setFunction:atIndex:0` it into the intersection table, `intersect()` against an acceleration structure holding only the box, and check whether the host log and the readback really reach `OpRayQueryGenerateIntersectionKHR`. Until that probe passes, this item is not written up as "works".

### 8.9 First item closed: box intersectors go through real AABB primitives (2026-12-13)

This section says one thing: **the custom intersector (bounding box) works on the AABB primitive itself, with two-way probes as evidence — not a triangle-hull fallback.**

**1) The old conclusion "AABB cannot enter the BVH" is retracted.**
With the validation layer on (`VK_LAYER_KHRONOS_validation`), the real problem surfaced first: `VK_KHR_acceleration_structure` was enabled without the required `VK_KHR_deferred_host_operations` (VUID `01387`); after adding it, AABB structures build and traverse. In the probe `OUT_CANDIDATE_TYPE=1.0` (SPIR-V candidate enum AABB=1) shows **box candidates really entered the BVH and were seen by the shader** — the blocker was not the build but the shader's candidate handling.

**2) Two real culprits, both on the candidate submission path.**
- `OpRayQueryConfirmIntersectionKHR` was called for AABB candidates: that is only legal for triangle candidates; AABB candidates must use `OpRayQueryGenerateIntersectionKHR(distance)`. `traverse()` now dispatches by candidate type: box → generate with the intersector's returned `distance`; triangle (the `REIMS_BOX_AS_HULLS` hull) → confirm as before.
- The geometry slot was marked `OPAQUE`: an opaque box's hit is settled by traversal itself and the shader never sees the candidate. The default is now non-opaque, and box hits always go to the intersector.
Also `SkipAABBs` changed from "pinned to 0" to really emitted according to `geometry_cull`.

**3) Why box and triangle cannot share one BLAS.**
`VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` requires every geometry in a bottom-level structure to have the same `geometryType`; mixing is illegal (the sizes query in that round returned illegal values and cannot be used as evidence). On the AABB route the box is the only geometry.

**4) Default route, two-way probes (exe 256,324,608 bytes, guest bundle 2,491,488 bytes, no `REIMS_AABB_*` switch of any kind).**
Same MSL, only the intersector's `accept` constant swapped between `true`/`false`:

- `-DSIDED=1`: `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`.
- `-DSIDED=0`: `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`, `RESULT: PASS`.
- Triangle regression (`tri.m`): `D=2.0000 prim=0.0 kind=1.0 geom=0.0`, `TRIANGLE_HIT: OK`.

**5) Why these numbers are evidence, not self-justification.**
The hit distance `1.000000` is the constant `distance = 1.0` written inside the intersector, not the box surface's geometric distance (the box spans z∈[0,1] and the ray starts at z=-2, so the surface should report 2.0 or 3.0). The distance can only come from the intersector's return value, which means the candidate path really called it and submitted its answer as the hit. `OUT_CANDIDATE_TYPE=2.0` is Metal's `intersection_type::bounding_box`, i.e. the committed intersection type is a box, not a triangle. On the refusal side, same tree, same ray, same table, only the constant swapped: hits go to zero, which means the result is decided by the intersector's `accept`.

**6) What is still owed (no fake-pass wording).**
Triangle / curve intersector signature modelling (`abi::IntersectionFunction::layout()` still returns `None` for Triangle/Curve), the intersection function's own-buffer channel (guest `setBuffer:offset:atIndex:` still only logs), `supportsRaytracingFromRender` still `false`, and object-level table semantics — four items not done. The hull path remains as an explicit fallback (`REIMS_BOX_AS_HULLS`), where `primitive_id` still folds back as "hull triangle index → box index" via `/12`.

### 8.10 Second item closed: the intersection function's own-buffer channel (2026-12-13)

This item says one thing: **a buffer bound into the table by the guest's `MTLIntersectionFunctionTable setBuffer:offset:atIndex:` really is readable by the intersector's `[[buffer(0)]]` — not just logged.**

**1) The chain.** Guest `RgfxFunctionTable.mm::setBuffer:offset:atIndex:` → command `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (578; the original number 772 was rejected by the kext admission gate, which requires 513..751) → kext `rgfxSubmitAdmitted` → host `decode/function_table.rs::function_table_set_buffer` → the table object records buffer/offset by index → the translator allocates a synthetic slot 30 for the intersector's own-buffer parameters (`INTERSECTOR_ARGUMENT_SLOT_BASE`, counting down from 30, must stay `< BUFFER_SLOTS=31`) → at dispatch the table's argument buffer binds to slot 30 → the shader reads `scale[0]`.

**2) Three places that really blocked it.**
- **Push placement merging**: the intersector's memory plan goes through `Stage::Intersection`, and `push::window` returns `(0,0)` for that stage, so all its fields (including `PushField::ArgumentTableAddress`) spill into the argument block; reading "the argument block address" then requires reading the argument block address first — self-referential recursion. Fixed by merging intersector fields with kernel fields into one placement (`lower/select.rs::select`) and filtering out `ArgumentTableAddress`.
- **runtime refusing `Stage::Intersection` placements**: `metal2vulkan-runtime/src/pipeline.rs`'s KernelInput parsing originally recognised only kernel; it now accepts `Stage::Intersection` placements (skipped outright, `push_len`/`block_len` still from kernel) and `SlotRef{stage:Intersection}`.
- **The table object kept no argument buffer**: `rt_platform/function_table.rs` gains `argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>` and accessors; `rt_platform/compute.rs` binds synthetic slot 30 in both the `SetVisibleFunctionTable` and `SetVisibleFunctionTables` arms.

**3) Real-machine evidence (`boxbuf.m`, exe 257,727,488 bytes).**

```
OUT_DISTANCE: 3.000000      <- the distance the intersector read is the 3.0 in the buffer bound to the table
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               <- Metal's bounding_box
OUT_ENCODER_SCALE: 7.0      <- the encoder's own user buffer, no slot crossing
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE` is the constant 3.0 the intersector reads from the table-bound buffer (the box face's geometric distance is 1.0/2.0), while `OUT_ENCODER_SCALE` is 7.0, showing "the table-bound slot" and "the encoder's directly bound slot" are two independent channels.

**4) Known boundaries.** The synthetic slot currently serves index 0 only (`checked_sub` skips index>0), and a user writing `[[buffer(30)]]` collides with it with no detection; both are recorded here rather than pretended away.

### 8.11 Third item closed: triangle intersector signature modelling and real-machine call (2026-12-13)

This item says one thing: **for a `[[intersection(triangle, triangle_data)]]` intersection function, the whole chain — signature modelling, pipeline selection, emission, and a real call at every triangle candidate — runs on the real machine.**

**1) Official behaviour checked first (the user asked "check before writing").**
- The triangle intersector signature is `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])` returning `bool` (accept/reject), **with no distance output** — the query owns the distance. Only box is `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`.
- `[[geometry_id]]` may be omitted (the measured AIR metadata is `params=3, roles=[PrimitiveId, Barycentric]`).
- Also confirmed: for geometry with `opaque=YES`, Metal **skips the intersection function** and treats it as a hit (`MTLAccelerationStructureGeometryDescriptor.opaque`, per Apple's documentation). Sources: WWDC20 10012, WWDC21 10149, Apple's docs for `opaque`, `MTLAccelerationStructureGeometryDescriptor`.

**2) ABI modelling (`metal2vulkan-air/src/abi`).**
`IntersectionParam` gains `GeometryId` and `Barycentric`; `IntersectionFunction::layout()` dispatches by kind: BoundingBox keeps the old logic; Triangle requires the **stated roles to be a strictly increasing subsequence of `[PrimitiveId, GeometryId, Barycentric]`** (`geometry_id` may be skipped), `params >= stated.len()`, and the result to be `accept=true && distance=false`, otherwise `None`. `abi/module.rs::intersection_signature` now also parses `air.geometry_id` and `air.barycentric_coord`.

One real mistake along the way: the first version demanded a strict prefix, and on the real machine `layout=false`, so the plan chose no intersector and triangle candidates went through `table_accepts` and confirmed directly — exactly the fallback shape (`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`, yet `TRIANGLE_HIT: OK`). A diagnostic `RT isect plan:` revealed the real roles as `[PrimitiveId, Barycentric]`; after switching to the subsequence model, `layout=true` and `chosen=true`.

**3) Emission and calls.**
- `lower/emit.rs::emit_intersection_function` no longer hard-codes "5 parameters + 1 fat pointer" but walks `i.ep.params`: `IntersectionArgument` takes its type by role (Origin/Direction→`vec3<f32>`, Min/MaxDistance→`f32`, PrimitiveId/GeometryId→`u32`, Barycentric→`vec2<f32>`), `IntersectorArgument` counts its own parameters (each a `vec2<u32>` fat pointer), and the return type is `{bool,f32}` or `bool` depending on `i.result.distance`.
- `lower/raytracing/emit.rs::traverse` forks by kind: the triangle intersector only enters on triangle candidates, taking `RayQueryGetIntersectionPrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics` (`vec2<f32>`) in order, assembling parameters by `ids` plus a trailing fat pointer, and deciding `confirm` from the returned `bool`.
- `lower/select.rs`'s `Intersector` carries `kind` / `result`, passed through `EmitCx` to both the emit and call sides.

**4) The last two hurdles on the real machine.**
- `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })`: `lower/raytracing/mod.rs::select_param` did not handle `ParamRole::IntersectionArgument` (in the box probe those parameters happened never to be read, so it never surfaced). After adding "query values come from the call site, the plan needs no binding", the pipeline compiled.
- It compiled but `OUT_ISECT_COUNT: 0.0`: on the Vulkan side triangle geometry was hard-coded `OPAQUE`, and opaque candidates are settled by traversal itself and never handed to the shader. `rt_platform/acceleration.rs::triangles()` now emits non-opaque (AABB already did), and the probe sets `opaque = NO`.

**5) Real-machine evidence (`triisect.m`, exe 257,674,240 bytes, guest bundle 2,491,536 bytes).**
A triangle BLAS with one primitive, `opaque=NO`; the intersector takes two parameters `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`, with body `ctl[2]++`, `ctl[1]=prim`, `return bary.x >= ctl[0];`; the kernel sets `ctl[0]=2.0`, traces once, then traces again.

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               <- Metal's triangle
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        <- the intersector really ran twice (two traces)
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   <- bary.x >= 2.0 is false, refusal took effect
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED all OK
RESULT: PASS (0 failures)
```

The host log mirrors the whole chain: `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`. A count of 2 / refused hits at zero can only come from the intersector executing itself.

**6) What is still owed.** `IntersectionKind::Curve` is still unmodelled (`layout()` returns `None`; it needs curve geometry and `geometry_type`, and the guest has no curve geometry descriptor at all); `supportsRaytracingFromRender` is still `false`; object-level table semantics are not done. All three remain on the list below.

### 8.12 Fourth item closed: rays in render pipelines (`supportsRaytracingFromRender` really true) (2026-12-13)

This item is about: **a fragment shader firing rays inside a render pass and reading the hit**, and `supportsRaytracingFromRender` going from 0 to 1 — not "flip the flag and pretend", but an answer changed only after probe evidence.

**1) Prove the capability, then change the flag.** Fragment probe `fragrt.m`: a full-screen triangle drawing 1×1 pixel, fragment function `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` using `intersector<triangle_data>` to fire a ray from `(0.25,0.25,-2)` towards `+z` at a triangle BLAS, writing the hit distance into the colour attachment, then blitting it back. On the **old exe that still reported 0** it already worked:

```
PIXEL: R=1 G=255 B=0 A=255      <- G=255 is the hit triangle; R=1 is the distance 2/400 rounded to 8 bits
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED all OK
RESULT: PASS (0 failures)
```

In other words the fragment-side `setFragmentAccelerationStructure:atBufferIndex:` (guest `RgfxCommandObjects.mm:5796`) → the fragment shader's `[[buffer(0)]]` structure → query → hit readback chain already worked; only the answer was stuck.

**2) Only two places changed the answer, both "answer whatever the platform answers".**
- `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs`: `supports_raytracing_from_render` from `Some(false)` to `Some(facts.raytracing)`, with a unit test asserting it equals `supports_raytracing`.
- `crates/reims-vgpu/src/graphics/device_info.rs::lane()`: `supports_raytracing_from_render` removed from the forced-off list (its old comment literally said "turn it on once fragment rays have been probed", and now they have been). The remaining four (`primitive_motion_blur`, `function_pointers_from_render`, `render_dynamic_libraries`, `placement_sparse`) stay forced `false`, untouched.

**3) Real-machine evidence (`fragrt.m`, exe 257,691,648 bytes, guest bundle 2,491,536 bytes).**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     <- from 0 to 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4) A real regression fixed along the way.** The first regression after the flag change showed that the five-parameter box intersector (`[[intersection(bounding_box)]]` takes only origin/direction/min/max/primitive_id and **declares no own buffer**) failed to compile after the third item: `newComputePipelineState…` answered `Internal(Build)`. The cause: `lower/raytracing/emit.rs::traverse`'s call site **unconditionally** stuffed the table's argument-slot fat pointer in as a sixth parameter, while that signature has only five. The fix lets `CandidateCall` / `EmitCx` carry `intersector_own` (the count of `ParamRole::IntersectorArgument` in the plan) and appends fat pointers by that count, none when it is 0; the triangle branch appends by count too.

Full regression of four probes after the fix (same exe):

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 seven assertions all OK    RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                RESULT PASS
```

**5) What is still owed.** Object-level table semantics and `function_pointers_from_render` and three other flags are still off; on the render side only "fragment fires rays + triangle structure" has been probed — the fragment-side intersection function table (the guest interface exists but has not been run) has not. `IntersectionKind::Curve` was added in 8.13.

### 8.13 Fifth item closed: curve primitives + curve intersectors (2026-12-13)

Metal 3.1 curves have two independent gaps: **geometry** (`MTLAccelerationStructureCurveGeometryDescriptor` into a BLAS) and **intersector** (`[[intersection(curve, curve_data)]]`). Only when both are done does it really work; geometry alone means curves can only be hit by the default triangle intersector.

**1) Read the official behaviour precisely first.** Descriptor fields are `controlPointBuffer(+Offset)`, `controlPointCount`, `controlPointFormat` (Float3=30, Float=28, Float4=31), `controlPointStride` (0 means compact), `radiusBuffer(+Offset)`, `radiusFormat`, `radiusStride` (0 means 4), `indexBuffer(+Offset)`, `indexType`, `segmentCount`, `segmentControlPointCount` (2/3/4), `curveType` (Round=0/Flat=1), `curveBasis` (BSpline=0/CatmullRom=1/Linear=2/Bezier=3), `curveEndCaps` (None=0/Disk=1/Sphere=2). The curve intersector signature has only `accept_intersection` (**no distance**), takes one extra input `curve_parameter` (float, computed by Metal and handed to the function), and `intersection_type::curve` is **3** (none 0 / triangle 1 / box 2).

**2) Guest side: the SDK is too old, so take the class by name.** The guest headers have zero hits for `MTLCurveBasis` and `MTLCurveGeometryDescriptor`, so the descriptor must be created via `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` with KVC-filled fields; the encoder recognises curve geometry by `respondsToSelector:@selector(controlPointBuffer)`. Added `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7 u64 + 11 u32 + one explicit `reserved`, 112 bytes, otherwise `IntoBytes` reports E0277 over the trailing 44 bytes' 8-byte alignment padding). `RgfxMetalDevice+Queries.mm::rgfxASTriangles` gained `segmentCount * 256` accounting — without it a curve descriptor counts as 0 triangles and gets a single 4096-byte page, which the host's tessellation cannot fit (seen as the `CURVE sizes=4198400` fallback value).

**3) Host side: tessellate curves into tubular triangle meshes.** New `rt_platform/curve.rs`: `SAMPLES=9`, `SIDES=6`, 96 triangles per segment, Linear/Bezier(3,4)/CatmullRom(4)/uniform BSpline(3,4) weights, radius interpolated with the same basis functions, tangent by numerical differentiation then an orthonormal frame, emitting **per-vertex expanded triangles** (triangle soup, vertex count = 3×triangle count). A real bug here: the first version emitted 54 vertices per ring while declaring 96×3=288, and unindexed Vulkan triangle geometry only covered the first 54 with the rest zero, so rays missed (`OUT_HIT=0`); after switching to triangle soup, `OUT_DIST=1.7500`.

**4) Curve intersectors: ABI modelling + calls at candidates + lifting three upstream refusals.**
- `abi/mod.rs`: `IntersectionParam::CurveParameter`; `layout()` gains `CURVE = [PrimitiveId, GeometryId, CurveParameter]` with the same rules as triangles (strictly increasing subsequence, result `accept && !distance`); `abi/module.rs::intersection_signature` recognises `air.curve_parameter`.
- `lower/emit.rs::emit_intersection_function`: `CurveParameter => f32t`.
- `lower/raytracing/emit.rs`: `curve_candidate()` turns the candidate triangle into `(segment, t)` — `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8`; `traverse` gains a curve branch (called only on triangle candidates, passing seg/geom/t in signature order, appending fat pointers by `intersector_own`, and `ray_query_confirm` on a `bool` accept).
- Upstream has two places that **explicitly say "curves unsupported"**, and both must become supported or nothing compiles: the wholesale refusal `if t.curve_data { return Err(...) }` in `lower/raytracing/mod.rs`, and the `matches!(kind, BoundingBox | Triangle)` filter in `canon/intersector.rs::plan` (which is why a curve intersector would never be chosen, `chosen=false`). Without those two changes the errors are `curve tags refused` and `Internal(Invariant)` respectively.

**5) Two real bugs (both caught only by probes).**
- `committed()` wrote the constant 3 for curve Type unconditionally, so a **miss** also reported `type=3` and the refusal path looked ineffective; now it writes 3 only when the query really committed (non-zero), else 0.
- `committed()` returned the Vulkan triangle index (47) for PrimitiveId, while a Metal curve hit wants the **segment index** (0); now it divides by 96 for curves.
- One more hidden one: the call site read the candidate with `ray_query_get(..., true)` (committed semantics), which is 0 at the candidate stage, so the intersector always received `curve_parameter` 0; the triangle branch used `false`, and copying that fixed it. After the fix the intersector receives segment parameter 0.5.

**6) Real-machine evidence (exe 257,728,512 bytes, guest bundle 2,495,872 bytes).**
- `curvebuild.m` (geometry): `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`, `CURVE_BUILD PASS`. Host log `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`.
- `curveisect.m` (intersector): one Linear curve (two control points `(0,0,0)-(1,0,0)`, radius 0.25, uint16 indices), `intersector<curve_data>` firing from `(0.5,-2,0)` along `+y`; the intersector's own `[[intersection(curve, curve_data)]]` takes `primitive_id`/`curve_parameter` plus its own `[[buffer(0)]]`, accepting when `tparam >= ctl[0]`:

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   (correctly refused after the second trace raised the threshold to 2.0)
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED all OK        RESULT: PASS (0 failures)
```

Same exe, full regression: `boxone -DSIDED=1` (1.0/2.0), `boxone -DSIDED=0` (0.0/0.0), `boxbuf` (3.0/7.0), `triisect` (D=2.0, prim=0, type=1, bary 0.25/0.25, count 2.0), `fragrt` (`FROM_RENDER 1`, PIXEL R=1 G=255), `curvebuild` (1.75/47) — all `RESULT: PASS`.

**7) Wording must be precise; do not sell this as an analytic solution.**
- Distances and segment parameters are **tessellation accuracy** (9 samples × 6 sides, linear tube surface), not analytic curve values; more samples reduce the error at the cost of triangles.
- `type` always being 3 holds on the premise "the guest builds one curve geometry at a time"; mixing triangles and curves in one BLAS is not supported.
- Not implemented: `curveType=Flat` (always treated as a round tube), `curveEndCaps != None`, and geometry-level semantics beyond the curve primitive's `[[primitive_id]]` (with multiple geometries, Type/segment mapping needs dispatch by geometry_id).

### 8.14 Sixth item closed: object-level table semantics (two halves of the table index, empty entries do not call) (2026-12-13)

The sixth gap is not "can the intersector be called" but **which entry it is called on**. Both sides' official behaviour must be read together:

- **Metal (Apple docs, `intersectionFunctionTableOffset`)**: table index = instance offset + geometry offset; the original text says "Metal adds this offset to the instance offset … The sum of these offsets provides an index".
- **Vulkan (GLSL `gl_RayQueryCandidateIntersection` / SPIR-V ray query's `InstanceShaderBindingTableRecordOffset`)**: ray queries return only the instance half; the original text states "for ray queries this member has no functional effect, but is provided for completeness". The geometry half **must be added by the translation layer itself**.

**1) Host side: add both halves and write them into the instance record offset.**
- `rt_platform/acceleration.rs`: `AccelerationStructure` gains `table_offset: AtomicU32` with `table_offset()` / `set_table_offset()`; `build_triangles` / `build_aabbs` take a geometry offset as a trailing parameter and record it; `build_instances` gains `tables: &[u32]`, writing `table = instance_offset + geometry_table` per instance, refusing above `0x00ff_ffff` (the 24-bit field cannot hold it), landing in `instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`.
- `rt_platform/device.rs`: three layers of pass-through (`CurveBuild` gains `table_offset`, the three build trait methods gain `_table_offset`, instances gain `_tables`).
- wire: the triangle record's `_pad` renamed to `intersection_table_offset` (still 80 bytes), the box record 40→48 bytes, the curve record 13→14 u32; `decode/mod.rs` three pass-throughs + `PendingBuild.table_offset` + a shared `geometry_tables: Mutex<HashMap<u64,u32>>` (geometry offsets keyed by guest AS object id, read at instance build time, avoiding "reading 0 because the deferred build has not run yet").
- Guest: `RgfxSerializer.cpp/.hpp` three encoding functions take and write the parameter, `RgfxAccelerationStructureEncoder.mm` passes `intersectionFunctionTableOffset` in three places (curves guarded by `respondsToSelector`, as the old SDK lacks the property), and the `RgfxCurveGeometryDescriptor` protocol gains property ownership (without it `-Werror` fails).

**2) Object-level semantics: the table entry decides whether to call.**
- The gap: `lower/raytracing/emit.rs::traverse()`'s triangle-intersector branch (the `else` branch) called `fb.call` **unconditionally** whenever the candidate is a triangle. `intersector_bound()` (lines 476–505), the predicate "does this entry really hold this intersector", **was written but had zero call sites in the whole file**. Consequence: an entry 0 that never had a function set was still called — exactly what must not happen in Metal (an unset entry should make the intersection ignored, the candidate not committed).
- The fix: `reached = triangle && intersector_bound(fb, query, table, c.word)`; without a table (`table.is_none()`), the old behaviour "every triangle candidate reaches the intersector" is kept (no table, no entry to judge). `intersector_bound` reads `InstanceShaderBindingTableRecordOffset` as the index, takes the entry within bounds by `SIZE_WORD`/`FIRST_ENTRY_WORD`, reads 0 when out of range, and compares with the intersector's own `FunctionHandle` word (`NULL_WORD`/`RESERVED_WORD` naturally differ).

**3) Real-machine evidence.** The `insttable.m` probe was restructured into **one single-site dispatch per structure** (`k_b` fired three times, one case each for A/B/C), each trace dispatched separately so multiple sites cannot interfere:

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A proves the instance half works (entry=1 called), B proves the geometry half works once the host adds it (entry=1 called), C proves an empty entry (entry=0, never `setFunction`) **no longer calls** the intersector and the candidate is not committed (distance -1, calls 0). This is the same case that measured `distance 2.0 / calls 1.0` before `intersector_bound` was wired in; now there is a control.

Same exe, full regression (no regressions): `boxone -DSIDED=1` (`INTERSECTOR_RAN` + `HIT_IS_BOUNDING_BOX`), `-DSIDED=0` (`INTERSECTOR_REFUSAL_HONOURED`), `boxbuf` (3.0/7.0 + `INTERSECTOR_BUFFER_READ`), `triisect` (prim/bary/refusal five checks), `fragrt` (`PIXEL R=1 G=255`), `curveisect` (parameter/segment/refusal five checks), `curvebuild` (`OUT_HIT=1.0 OUT_DIST=1.7500`) — all `RESULT: PASS`.

**4) Another limit found the same round (an earlier misjudgement corrected here, recorded honestly, no fallback wording).**

An earlier note claimed "only the first intersect site in one invocation really calls the intersector" — **that was a misjudgement and is retracted**. Remeasured with "each site its own table, each its own counter" probes (`insttable.m`'s `k_two` / `k_miss_hit`): each site is preceded by an 8-parameter `OpRayQueryInitializeKHR` (all three `OpFunctionCall`s in SPIR-V point at the intersector). Real-machine data:

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     (miss first, hit after: the later site still calls)
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   (one table bound to two slots: 2 calls total)
TWO_SITES: first 2.00/0.0 second 2.00/2.0        (two tables: both calls counted on the second table's counter)
TWO_SITES_SWAPPED: counts follow binding order to the new last table
```

Conclusion: **later sites are not suppressed**; multi-site calls do happen. The real problem is argument-buffer slots — one dispatch has one synthetic intersector argument slot (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, and it must be `< BUFFER_SLOTS = 31`), so binding several intersection tables at once makes the later one overwrite the earlier, and the intersector reads the `[[buffer(n)]]` of the last table. That is a **single synthetic slot design limit**, not "no call".

Supporting "one dispatch, several tables each with its own parameters" needs the synthetic slot expanded from a single 30 to "30 + k" dispatched by table id, `BUFFER_SLOTS` raised, and the guest's `setBuffer:offset:atIndex:` carrying the table id — this touches the wire and the slot budget, a separate item not changed unilaterally this round.

### 8.15 Second item closed: render-stage reads of visible function tables (2026-12-13)

The second item noted in 8.3, "the slot where a render shader reads a visible table", is fixed. The cause was that the runtime classified slots into three kinds when building render inputs and accepted only ordinary buffers:

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

Visible function tables and intersection function tables are likewise "a run of u32 words" read-only buffers in `pipeline::table`, and that condition shut both out, so the whole render pipeline was refused with `DrawInput { cause: Slot }`. The fix removes that `if` so all three `BufferKind`s enter the descriptor as read-only buffers (`metal2vulkan-runtime/src/render.rs`, one condition).

Real-machine probe `fragtable` (fragment declares `visible_function_table<int(int)> ft [[buffer(0)]]`, reads it with `is_null_visible_function_table(ft)`, binds an 8-entry empty table, draws a full-screen triangle to a 4×4 RGBA8 target):

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

The key point: `is_null_visible_function_table` returns false when a real table is bound, so the fragment takes the "non-null" branch and outputs red — that is exactly "the table was read". Before the change the same probe was refused at `RENDER_PIPELINE`.

Running `insttable` immediately afterwards in the same launch, the six regressions are unaffected: `A_INSTANCE_OFFSET` 2.0/1 OK, `B_GEOMETRY_OFFSET` 2.0/1 OK, `C_NO_OFFSET` -1/0 OK, with only the two double-table parameter cases left (eighth item, described separately).

One item still missing: one dispatch, several tables each with its own intersector parameters (end of 8.14). That is an architectural boundary, see 8.16.

### 8.16 Eighth item: one dispatch, several tables each with its own intersector parameters (architectural boundary, 2026-12-13)

Metal's semantics are "parameters bind to the intersection function table object": each `MTLIntersectionFunctionTable` calls its own `setBuffer:offset:atIndex:`, and at the moment of the call "which table raised it" decides which data is read (see `setIntersectionFunctionTables(_:bufferRange:)` and WWDC22's `get_buffer`). Our layer cannot do that half; the evidence chain from five attempts follows.

**Attempt 1 | subtract the table slot on both sides** (`emit` and host both use `30 - table_slot`): compiles; real-machine A/B/C read `calls 0` (distance still 2.0), `COMPLETED` without crashing.

**Attempt 2 | change only the host binding to 29**: real machine `ERROR_DEVICE_LOST at vkQueueSubmit2`, `BLAS_BUILD_* FAILED … victim of GPU error/recovery`.

**Attempt 3 | instrumentation**: the host printed `RT isectroot: table_slot=Some(3) slot=27`, but `RT table bind` never printed once — proving "the slot number must really exist in the layout/plan".

**Attempt 4 | offset discrimination**: changing the call site's fat pointer offset from 0 to 16 bytes moved A/B's `calls` from 1 to 0 and C was 0 anyway — proving the intersector uses the base+offset passed at the call site (the offset is honoured), not a hard-coded root number.

**Attempt 5 | packed buffer**: keep root 30, offset by `table slot × 4096`, host copies each table's parameters into one host-side scratch buffer bound to 30. Compiles, real-machine A/B/C all `calls 0`. Cause: the parameter buffer is guest memory, but the intersector writes into the host-side packed buffer, so the guest's own `ctl` never sees the write-back — the wrong direction.

**Attempt 6 | eight synthetic parameter slots**: append seven `ParamBinding`s for the intersector in the ABI (fake AIR parameter numbers), the call site roots at `slot_root(slot_root(30 - table_slot))`, host binds by `30 - (s+index)`. The pipeline builds (`COMPUTE_PIPELINE: OK`, `FUNCTION_HANDLE: OK`, `INTERSECTION_TABLE: OK`), but `BLAS_BUILD_0/1` both `FAILED`, host `device … was lost at vkWaitSemaphores`. Cause: `memory/plan.rs` only creates slots for parameters that are really referenced (`if !u.referenced { continue; }`), and fake parameter numbers are neither referenced nor matching the function signature, so the slot never exists.

**Attempt 7 | model that parameter as an 8-element table** (`provenance::BufferTable` gains `selectable`, reads over the whole range, the plan layer creates a slot from the table head, the call site takes elements by table slot, the host binds by table slot): compiles, but render/compute pipelines are refused outright and the host log gives the exact location:

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

That is the intersection function's first instruction. The cause is again the two halves conflicting: the plan layer needs "parameter = eight element roots", while the lowering layer (`lower/access/buffer_table.rs::table_operand`) allows only "table element access must carry an element index", and the intersection function does plain pointer dereferences with no index.

**Conclusion**: this translation layer models `[[buffer(n)]]` as "one parameter ↔ one slot, and slots only for referenced parameters"; `count != 1` is refused outright with `AccessCause::BufferArray`. To really work, a new pointer representation is needed — "one parameter mapping several descriptors, selected by a runtime number" — changing both the plan and lowering layers, which is a new feature rather than a fix. It is recorded here so the seven attempts are not repeated. Two known correct long-term directions: (1) use `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer` direct dereference, but every device pointer's representation must change from "slot + offset" to "host 64-bit address", touching memory access/atomics/copies/ICB replay and the six items already working); (2) a host-side merged region with copy-in/copy-out synchronisation (needs a new guest-visible merged buffer and identification of parameter read/write sets).

## 9. Doc-vs-source review, 2026-12-15: what was wrong and is now fixed

| What the earlier edition said | What the source actually says | How to re-check |
| --- | --- | --- |
| "six classes we really implement" | six classic objects + the two compiler ones added in 12-14; 8 `@implementation RgfxMTL4` in the live package, still 6 in the 12-08 overlay | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| "four wire commands 0x21f-0x222" | **six**: plus `_BUILD_BOXES` = 0x223 and `_BUILD_CURVES` = 0x224 | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs` (lines 1687-1707) |
| "four decode branches 5445/5462/5521/5539" | **six**: 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs` "67,447 bytes / 1,342 lines" | **105,071 bytes / 2,041 lines** in the overlay snapshot (105,710 / 2,054 in the working tree) | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| "the only remaining gap is the intersection function table" | the table passes in pipeline state; the only open item is 8.16, plus device-level creation returning nil | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` (line 314) |
| section 8 intro: "only two things left: box/curve intersector and the render visible-table slot" | both closed in 8.9 / 8.13 / 8.15 and probed on the real machine; that intro is void | probe output in 8.9, 8.13, 8.15 |
| section 6 grep uses `overlay/.../RgfxHeap.mm` | the overlay has 18 files and **no** `RgfxHeap.mm`; that command is a no-op there | `ls overlay/guest/bundle/src | wc -l` (18); `ls ~/r/guest/bundle/src | wc -l` (221) |
