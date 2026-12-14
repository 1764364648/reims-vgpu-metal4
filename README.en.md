Languages: **中文** · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu: running Metal on Windows, and which files we changed

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) is a virtual GPU: using the host GPU's Vulkan driver plus a macOS driver of its own, it gives x86-64 macOS inside QEMU hardware-accelerated graphics.

This repository **does not contain the upstream project's full source**. It holds five kinds of things, each of which you can check yourself: the **files we changed**, the **measured scores** those changes produced on one Windows host, the **host-side scripts** used to drive this virtual machine (there was no SSH at the time, these were the only way in), the **build artifacts** compiled from the source (delivered through Releases, never in git — see "Build artifacts" below), and the **finished proof for ray tracing** (a 2K image rendered by Blender Cycles, delivered together with the command, the terminal output, on-screen captures and the hash — see [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)).

**Every document here exists in seven languages** (Chinese / English / Japanese / Korean / German / Spanish / French); any row below takes you there:

| Document | Seven languages |
| --- | --- |
| Build and publish (install, compile) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Install, launch and test (how to run the benchmark) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Benchmark details | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 on this device | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Compile cache | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Metal 4 unimplemented list | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Ray tracing proof (a Blender render) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| When something breaks: how to ask (grab the log in three steps) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Fix these three rules before you read on; the rest of the text will not explain them again, and leaves nothing for you to chase down:

1. **Every number here was measured by actually running on one machine**, not estimated and not quoted from someone else; wherever a number appears, the way to obtain it appears with it (the exact command / probe source / log), with hashes or logs attached, so it can be re-checked item by item.
2. **What does not work is written as not working.** Which `MTL4` classes are empty implementations, which entry points refuse outright, which layer of the protocol each one is stuck at — all listed one by one in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md); scenarios that cannot run (for example the 561 MB `loft.blend` needs 8.8 GB of VRAM while this machine has 7.7 GB, so it stalls for lack of VRAM — a graphics-card capacity problem, not a ray-tracing failure) are also written into the docs, nothing is hidden.
3. **All conclusions hold only for this one configuration**: an x86-64 macOS guest (macOS 26.7.3 / 25G342) under QEMU + reims-vgpu, with the virtual GPU reporting `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4, 6 vCPU, 8 GB RAM, on a Windows 11 + WHPX host. Different hardware, driver version or scene is not guaranteed at all; before reproducing, install the environment into the same state following [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (installation, launch and taking files out are all in that document).

**This project is a set of changes built on top of upstream [reims-vgpu](https://github.com/steelbrain/reims-vgpu)**: the upstream project is maintained by steelbrain, and first, thanks to the upstream author for turning a virtual GPU into a usable open-source project and sharing it publicly — without it, none of the changes, measurements and finished proof below would exist. Our own work is to push on from that base: getting Metal 4 through, getting the ray-tracing chain to the point of producing images, and leaving every change and every measured number in this repository. Installation and usage of the upstream project itself follow its own documentation.

## How to install and use it (follow this order)

This section gives the shortest path: **anyone who just wants it running does not need to build anything**, and anyone reproducing from source builds in three steps. Details are in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (install and run) and [docs/build.md](docs/build.md) (build and publish).

**Prerequisites**: a Windows 11 host with WHPX enabled; a QEMU guest that can boot macOS (OVMF + OpenCore + a qcow2 disk — this repository does not provide these, use your own); to build it yourself you also need Rust `nightly-2026-11-03` and `C:\msys64\clang64\bin` in PATH (providing `clang`, `lld`, `ninja`, `meson`).

**Route A: no building, just use what is in Releases (fastest)**

1. Download `qemu-system-x86_64.exe` (257,691,648 bytes) and `reims-graphics.bundle.zip` (880,081 bytes) from Releases;
2. Install the bundle into the guest (see "install the guest driver" below);
3. Use `scripts/launch-qemu.cmd` as a template, change the paths inside to yours, and launch.

**Route B: build it yourself, three steps**

1. Host library: `pwsh -File scripts\build-lib.ps1 -SrcDir <your reims-vgpu source dir>`, products land in `target\dist-vulkan\` (`lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`);
2. QEMU: `/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh` — zero source changes, it only links the library above; `--disable-werror` is mandatory, otherwise one warning in `util/rcu.c` kills the build;
3. Install the guest driver:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Three things to remember: the library and QEMU must be replaced as a pair built from the **same** `reims_vgpu.h` (`struct_size` guards the version, and a size mismatch is rejected when the device is created); `codesign` reports `Operation not permitted` on that system path and an unsigned build loads anyway, so ignore it; after rebooting the guest, only when the desktop comes up and System Information shows the GPU as `AMD - GeForce RTX 5060 Ti` with `Metal Support: Metal 4` are the three parts connected.

**Launch and control**

The launch parameters are frozen in `scripts/launch-qemu.cmd`; when copying it, change only three paths: the QEMU binary and its `-L` share directory, the OVMF / OpenCore / disk under `D:\ReimsVMs\mac`, and the graphics device's option ROM. The key parameters are `-accel whpx`, `-smp 6` (change it to your physical core count, and re-measure if you do), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, `-display none`. With `-display none` there is no window to click, so keyboard and mouse go into the guest via `scripts/vmclick.ps1` / `vmtype.ps1` and screenshots via QMP `screendump` — see "Host-side scripts" below. There is no shared directory between guest and host, so move files out through the guest's ssh / scp.

**Using it: run one benchmark**

Install Geekbench in the guest (`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`; the official download page returns 403 on some networks), run `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` to skip the first two dialogs, then run once with `--compute Metal` — about 60 seconds. How to read the score and the four things to record are in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

**If it will not install**

Don't describe the symptom first; give the logs first: host `qemu-launch.log` (add `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` before launching for finer lines), guest `sudo log collect --last 10m`. The full three-step routine is in [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## How many points this machine scored

Environment: x86-64 macOS 26.7.3 (25G342), model `iMac20,1`, 6 vCPU, 8 GB RAM, the guest's GPU reported as `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`, host Windows 11 + WHPX. The test is Geekbench 7 **Metal** compute:

| Round | Score |
| --- | --- |
| baseline, this build | 113,939 |
| final configuration | 114,914 |
| same build, same day, no core pinning | **117,956 — highest measured on this machine** |
| whole process pinned to 0x555 | 101,215 (14.2% lower, since reverted) |

Scores depend only on "the same build + the same launch parameters": the CPU model is what the launch parameters show macOS, not this machine's physical CPU, and changing `-smp` changes the score, so only the vCPU count is written here.

**Only Geekbench 7 is reported publicly.** Geekbench 6.5.0 ran the day before: 109,598 with the host under daily load, 133,342 after a reboot — with no code change in between, a 21.7% gap. That was the host's state at the time, not a score anyone else can reproduce, so those two numbers stay in `results.md` as a record and are not offered as numbers this repository asks you to believe.

Item-by-item scores, the platform fields as recorded, the Apple comparison, and which data must not be compared across Geekbench versions are in [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). **How to install, how to launch, how to use it once installed** (building the host library and QEMU, where the guest driver goes, how to prepare Geekbench, how to get the score out) is in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Where the Metal 4 switch is

The guest reads `Metal Support: Metal 4` instead of Metal 3 thanks to three edits, each with a comment in the source explaining how to revert it. Code and reasoning are in [docs/metal4.md](docs/metal4.md):

1. `lane()` in `crates/reims-vgpu/src/graphics/device_info.rs`: marked `METAL4-HOST-EXPERIMENT` — the host's family table answers "supported" for 5002.
2. `-supportsFamily:` in `guest/bundle/src/RgfxMetalDevice.mm`: marked `METAL4-EXPERIMENT` — before consulting the table, 5002 returns `YES` directly.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm` — implements the `MTL4` classes (`MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`) on top of the classic encoders and the wire protocol; function pointers and argument layouts are still refused; the ray-tracing creation entry points are already wired up (see below).

To stay on Metal 3, just skip these three files when copying the overlay.

Which `MTL4` classes are **real implementations** (six: allocator, command buffer, queue, argument table, compute encoder, render encoder), which entry points **refuse outright** (compiler, archive, counters, argument layouts, tensor and so on; dynamic libraries are the exception — `newDynamicLibrary:error:` and `newDynamicLibraryWithURL:error:` are real implementations, and they only work when the host reports `RGFX_FEATURE_DYNAMIC_LIBRARIES`), which are **empty implementations that accept but do nothing**, and which layer each one is stuck at — the wire protocol, the host backend, or semantics only Apple's private objects have: **all written item by item in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)**.

Ray tracing deserves its own paragraph (updated 2026-12-12): this line has moved from "creation only" to **real hits**, the whole chain is connected.

- Host Vulkan backend `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`: triangle builds now accept host-side CPU vertex bytes, which fixes the root cause of "the client's triangles live in shared memory with no matching Vulkan buffer, so `bytes copied 0` and the built structure is empty".
- Four wire commands 0x21f–0x222 (CREATE / BUILD / COPY / BUILD_INSTANCES) and their host-side decoding.
- The guest's `MTLAccelerationStructure` object class and 4 creation entry points (size, size+resourceIndex, descriptor, size+descriptor).
- The guest's `RgfxAccelerationStructureCommandEncoder` is a **real encoder**, not a placeholder: it parses the first triangle geometry of `MTLPrimitiveAccelerationStructureDescriptor`, takes the vertex/index buffer object ids, offsets, `vertexStride`, `triangleCount`, `indexType`, scans the indices for the true `max_vertex` when they are readable, turns `copy` and `copyAndCompact` into COPY, and treats `refit` as a full build.

Measured (macOS 26.7.3 guest, `make bundle` with 0 errors, artifact 2,363,336 bytes): `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Ray origin `(0.2, 0.2, 1.0)`, direction `(0, 0, -1)`, triangle `(0,0,0)-(1,0,0)-(0,1,0)`, geometric distance exactly 1.0 — the hit count is real, not a returned constant.

Second on-machine measurement on 2026-12-12 (run against the driver package actually installed in the guest, not a rebuild): instance top-level build `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000` (hitting a triangle inside an instance through the TLAS); creation on an owned buffer `NON_NIL` and `HIT 1.000` after the build; compacted size write-back `COMPACTED_SIZE: 65536`; heap creation `NON_NIL` with `HEAP_BUILD_STATUS: 4`. **The previous README listed the last four as "not done"; that conclusion was drawn from the 12-08 source snapshot and is void per measurement.**

The same day also fixed a false capability-bit gap: `MTLDevice.supportsRaytracing` always answered NO ( `rt_platform/answers.rs` hard-coded `Some(false)`, and `lane()` in `graphics/device_info.rs` forced it to false again), while structures could in fact be built and hit all along. The bit now follows whether `VK_KHR_acceleration_structure` is really enabled, and the guest probe reads `SUPPORTS_RAYTRACING: 0 → 1`; `supportsRaytracingFromRender` still stays false (fragment-emitted rays have not been measured). Apps generally ask this bit first and take the raster path on a NO — so this mattered more than patching stubs. On 2026-12-12 the intersection function table was also completed: the pipeline-state creation entry points (1 compute + 5 render stages), the `RgfxIntersectionFunctionTable` class, the opaque triangle entry, and the bindings for five render stages and the compute encoder are all implemented, and the on-machine probe reads `RESULT: PASS` (details and measured output in section 8 of `docs/metal4-unimplemented.md`). At the same time the empty `xxxFunctionHandleWithFunction:` stubs for the five render stages and the five `newVisibleFunctionTableFromXxxStageWithDescriptor:` stubs that wrongly forwarded to the device were fixed. Two things still cannot be done, both in the translation layer: custom intersectors for box/curve, and the slot where a render shader reads a visible table (`DrawInput { cause: Slot }`).

## Ray tracing produces images: one finished proof (2026-12-15)

The above are probes and status bits; **what follows is a rendered frame**: in the guest's graphical terminal, Blender 4.2.23 LTS Cycles runs with only the virtual GPU enabled (`AMD - GeForce RTX 5060 Ti`, Metal), rendering Bitterli's Barbershop interior at 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, with the artifact's SHA-256 matching on both ends.

The specular reflections, glass refraction, multi-bounce colour bleeding and soft shadows in that frame cannot be produced by a rasterisation pipeline — this is finished-grade evidence that "the ray-tracing chain really reaches the point of producing an image", not a probe. The exact command, terminal output, host-side screen captures, hashes and scope are in [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Barbershop 2K render: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, Metal virtual GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Guest graphical terminal: the exact command and the start time 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![The same terminal window: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![The guest's Preview opening barbershop_2k.png, filename visible in the title bar](docs/proof/raytracing-barbershop/preview.jpg)

| Item | Value |
| --- | --- |
| Renderer | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles path tracing |
| Device | virtual GPU, `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4 |
| Scene | Bitterli Barbershop, 1819 objects / 559,267 triangles |
| Output | 2560×1440, 128 spp, `max_bounces=12`, denoised |
| Timing | `RENDER_SECONDS 115.78` (sampling phase `Time: 01:55.58`) |
| File | `barbershop_2k.png`, 4,597,878 bytes, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

Scope is the same as above: verified only on this one QEMU + reims-vgpu configuration; the heavier official scene `loft.blend` (561 MB) peaks at 8.8 GB on this machine, over the 7.7 GB of VRAM, and stalls at `Sample 0/128` — **that is a shortage of VRAM capacity, not a problem with the ray-tracing implementation** (the same driver renders Barbershop normally), and it is recorded in the proof document.

## "Same buffer: blit the vertices first, then build" — fixed 2026-12-12

This was previously recorded as a real gap; measurement showed the root cause was two things stacked: **executing too early** (a build is an immediate message of the control ring, so upon receipt it built its own command buffer, submitted it and waited on a fence, while the blit only submits when the client `commit`s) **plus reading vertices from the wrong place** (the client buffer's CPU mapping is never written back by the GPU and stays all zeros; the device-side copy is only correct when the build happens late enough).

The fix: the host suspends the build (`PendingBuild`) and only flushes it **after** the `finish_command_buffer` of the command buffer that follows it; vertices are taken preferentially from the device-side `vkCmdCopyBuffer` copy, and CPU bytes are used directly only when the client mapping really holds non-zero data (filled in by the CPU itself); the post-copy barrier adds `SHADER_READ`, and the CPU-direct path adds `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

On-machine measurement after the fix: `mtas_stream` (same-buffer blit→build) `-1.000 → 1.000`, `mtas_stream2 -1.000 → 1.000`, `mtas_stream3 -1.000 → 1.000`, and `mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst` (`INSTANCE_PROVEN`) all show no regression. The host log confirms it: before the fix `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, after the fix the same probe reads `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

The intersection function table was completed on 2026-12-12 (see the paragraph at line 49 and section 8 of the document). Two boundaries remain in the translation layer, but the second is half done: `air.intersection` can now be decoded and an intersection function can be registered as a library function entry (`box_isect` measures `kind=BoundingBox params=5`), only runtime dispatch is not written yet, so hit behaviour is unchanged. Building BUILD into the guest command stream (the `RGFX_OP_*ACCEL*` family) is now a performance optimisation, no longer a semantic gap.

One more thing must be said clearly: the guest source in `overlay/guest` is a 12-08 snapshot, older than the shipping package; rebuilding with it via `make bundle` showed triangles never hitting (`HIT_DISTANCE: -1.000`), and reinstalling the original package restored `1.000` immediately. So shipping capability is defined by **the binary package**, and the instance branch in the overlay is unverified experimental code. Item-by-item evidence and reproduction commands are in the "Ray tracing" section of [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## How to use this overlay

`overlay/` mirrors the upstream tree one-to-one, holding 93 files and 8.02 MB, all of them either changed by us or taken from upstream on 2026-12-12 (see section 7 of `docs/build.md`). Copy it over an upstream checkout and build as the upstream README says.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # the QEMU build, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# the equivalent on Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

These files are **whole-file replacements**, not patches: wherever a change lands in a file, that file differs from upstream, so copying the whole file applies that change.

### File list

| Area | Files |
| --- | --- |
| Guest Metal driver | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Vulkan backend | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, plus `rt_platform.rs` |
| Platform core | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| The device's wire protocol | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Guest command decoding | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, plus `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### Where this list came from

This tree was unpacked on 2026-12-08 at 02:xx (1,973 files carry that timestamp). Anything modified later than that moment was touched afterwards: 40 files at the time, of which `dist3.log` was a stray build log and was not included. The ray-tracing round later touched a few more, and the 2026-12-12 take-in of the upstream window-ratio and icon modules added copies of 44 more files, so the overlay now holds 93 (8.02 MB). **A modification time only proves a file was written, not that its content differs from upstream.** Copying the overlay wholesale is safe — unchanged files copy back identical; but to diff by hunk you would first need the upstream tree at the same commit, which we did not do.

## Build artifacts (Release attachments)

`overlay/` is source; the compiled results are not committed to git but placed in this repository's Releases. **These artifacts are not published by upstream — we built them ourselves after copying `overlay/` over the upstream source**; upstream is responsible for the source only, not for these files.

| Attachment | Size | What it is |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | QEMU relinked against the `libreims_vgpu.a` built from this repository (`--target-list=x86_64-softmmu`, `--disable-werror`). This is what runs on this machine, and the ray-tracing hit results come from it. Relinked 2026-12-13 18:35 (ray tracing item two: intersection functions over an owned buffer channel; item three: triangle intersector called on-machine; item four: emit rays inside the render pipeline, `supportsRaytracingFromRender` flipped to true on probe evidence; plus fixing a compile regression caused by an extra argument at the box intersector call site when there is no owned buffer), all four probes PASS. |
| `reims-graphics.bundle.zip` | 880,081 B (2,491,536 B unpacked) | The guest-side Metal driver bundle, unsigned, installed into `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (not attached) | 295,269,924 B | Static library, needed to relink QEMU, together with `lib/pkgconfig/reims-vgpu.pc` and `include/reims_vgpu.h` (76,896 B). Build it yourself per `docs/build.md`; upload on request. |
| `libreims_vgpu.dll` (not attached) | 179,615,744 B | The same code as a DLL, for direct in-process use on the host. Same as above: build it yourself or ask for an upload. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B (56 MB unpacked) | A snapshot of the whole source tree that built the artifacts above, 2,017 files, build directories removed. It is what discharges the GPL source obligation. |

**Where the corresponding source is (this line changed, because checking showed the earlier claim did not hold)**: at first we assumed artifacts = some upstream master commit + `overlay/`. On 2026-12-12 we pulled the upstream repository and compared file by file, and that claim fell apart:

- Upstream HEAD was then `e9ac43bc` (12-11). Against that baseline, our tree differs within source scope: **201 files with different content, 24 that upstream has and we do not**.
- Meanwhile `overlay/` holds **93 files**: 48 from the ray-tracing round (47 of them different from upstream, 1 identical), and the other 45 taken from upstream on 2026-12-12 in two batches (`de3b20bd`'s window-ratio implementation and its icon module, 41 files; `a6db15eb`'s cap of the Shared pool by guest RAM, including `pool.rs`, `pool/takes.rs`, `pool/tests.rs`). The remaining ~150 differing files are not our changes — that tree itself is a different version from current upstream.
- We then compared all 323 upstream commits between 12-06 and 12-09 one by one; the fewest differing entries any of them produced was still 225 (202 changed + 23 deleted). **No upstream commit can reproduce this tree.**

So these binaries correspond to **a source tree unpacked on 2026-12-08 at 02:xx + the current `overlay/` (93 files)**; it equals no upstream commit, so no pretty phrase like "upstream commit X + overlay" is written here. The corresponding source is defined by the Release attachment `reims-vgpu-source-snapshot-20261208.zip`: 2,017 files, 56 MB, with `vendor/`, `target/`, `build/` removed and everything else packed as-is; unpack it, copy `overlay/` over it wholesale, and what you build is these binaries. How to build: [docs/build.md](docs/build.md).

The QEMU side is unaffected and can be pinned exactly: baseline `c143c2f437a0c6388bc90091aab8518624ec1b9f`, and this repository **did not change a single character of QEMU source** (`git status --porcelain` shows only `?? build-reims/`, `git diff HEAD --stat` is empty), so take upstream QEMU source as-is.

**Licence**: upstream code is redistributed under GPL-2.0-or-later or LGPL-3.0-or-later (the recipient chooses), copyright held by the upstream authors; the QEMU side is GPL-2.0-or-later. The GPL requires that the corresponding source be available when binaries are distributed, and `reims-vgpu-source-snapshot-20261208.zip` is that source — so this combination is compliant, and it is not stuffing upstream source into a git repository.

## Host-side scripts

This environment had no SSH, and the QEMU launched with `-display none` had neither `hostfwd` nor a shared directory, so these scripts were the only way to operate it at the time.

| Script | Purpose |
| --- | --- |
| `scripts/launch-qemu.cmd` | the QEMU command this machine actually runs: WHPX, 6 SMP, 8 GB, q35, `reims-graphics-pci` 2560x1440, user networking. The paths inside (`D:\ReimsVMs`, the QEMU build location) belong to this machine — remember to change them. |
| `scripts/qmp.ps1` | sends one QMP command over the unix socket (`-Socket`), e.g. `screendump` |
| `scripts/qmpseq.ps1` | a full QMP session: screenshot, then send keys one by one by qcode every 120 ms, or type a whole text block |
| `scripts/vmclick.ps1` | posts `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` to the QEMU window to click in the guest, with coordinates taken from the guest framebuffer |
| `scripts/vmtype.ps1` | types text into the guest key by key, uppercase letters and symbols via shift combinations |
| `scripts/vmdrag.ps1` | drags a window inside the guest |

`vmclick.ps1` exists because **QMP's built-in mouse injection does not work on this machine**: every `input-send-event` with `btn` or `rel`/`abs` returns `{"return": {}}` while the guest neither moves nor sees a click. The keyboard over QMP does work, provided each event is sent separately — stuffing 30 or more at once drops keys. Map the window's client area 1:1 onto the guest framebuffer (this VM is 2336x1316 with the window origin at screen 112,24) and the posted coordinates equal guest coordinates directly.

## When something goes wrong: grab the log first (three fastest steps)

This section has its own multilingual version, matching the text below paragraph for paragraph: [English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md).

**Don't describe the symptom first; give the log first.** With a log I can point at the layer immediately (host Vulkan backend / wire protocol / guest driver / the app itself); without one I can only guess. The three steps below are ordered by "fastest"; give all of them if you can.

**Step one: host-side log (Windows, one command)**

The launch script already redirects QEMU's stdout/stderr into `D:\ReimsGo\qemu-launch.log`, so the log is always there. For a more detailed driver log, add one environment variable before launching:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace is the most complete, but huge
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Just attach `host-tail.log`; if the time from reproducing to failing is short, the whole `qemu-launch.log` is better.

**Step two: guest-side log (macOS, pick one of two)**

The least effort, one file to send (needs the admin password):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

If you only want text and no bundle:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` is a single file, send it as an attachment; `rgfx-client.log` is plain text, easy to paste into the message body.

**Step three: the command you ran**

For any render, probe or app reproduction command, append `2>&1 | tee run.log` so the log and the exact command are both kept. Like this repository's ray-tracing proof, one command then gives both "what the command was" and "what the result was":

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**Please bring these four along before posting; then follow-up questions are mostly unnecessary**

1. Configuration: the output of `system_profiler SPDisplaysDataType` in the guest (GPU name, Metal version, VRAM), plus the host's CPU / RAM / Windows version;
2. `host-tail.log` or the whole `qemu-launch.log`;
3. `rgfx.logarchive` or `rgfx-client.log`;
4. Reproduction steps: every command from boot to the failure, reduced to the smallest scene possible (the smaller the scene, the faster I can locate it).

With these four, the vast majority of problems are located in one pass; without logs there is only trial and error, which is the slowest road for both sides.

## Boundaries

- `vendor/qemu` is not in this repository; it is the upstream submodule.
- No binaries are committed here: the macOS disk image, QEMU build products and toolchains are all out of the repository; the few large files that get built live only in Release attachments.
- One host, one GPU, one macOS build. Every number here was measured on this machine; the variation quoted in the text is between repeated runs on the same machine, not across machines.
- Geekbench 6 and Geekbench 7 scores are not comparable; details on the benchmark details page.

## Licence

The files under `overlay/` are upstream work, redistributed under the project's own terms: GPL-2.0-or-later or LGPL-3.0-or-later, at the recipient's choice; copyright held by their authors. See upstream's `LICENSE` and `LICENSES/`. The documents and scripts written in this repository are provided under the same terms. Metal and macOS are trademarks of Apple Inc.; this repository is not affiliated with Apple Inc. or with the authors of reims-vgpu, and is not endorsed by them.
