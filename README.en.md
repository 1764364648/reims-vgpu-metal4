Languages: **中文** · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu: running Metal on Windows, and which files we changed

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) is a virtual GPU. It takes the host card's Vulkan driver and a macOS driver of its own, and gives macOS x86-64 inside QEMU hardware-accelerated graphics.

This repository does not hold upstream's full source. It holds five things, each of which you can check yourself: the files we changed; the scores those changes produced on this Windows machine; the host scripts that drive this virtual machine (there was no SSH then, these were the only way in); the binaries, delivered through Releases and never committed to git; and one finished ray-traced frame, 2K from Blender Cycles, shipped with the command, the terminal output, screen captures and the hash, in [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md).

Every document exists in seven languages, Chinese, English, Japanese, Korean, German, Spanish and French. Any row below takes you there.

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

Three things to remember before you read on. They are not repeated below.

1. The numbers are real runs on this machine. Nothing is estimated and nothing is copied from someone else. Next to every number there is a way to obtain it, at least one of the exact command, the probe source or the log, and the hashes and logs are attached, so you can check item by item.
2. What we did not get working is written as not working. Which `MTL4` classes are empty implementations, which entry points refuse outright, which layer of the protocol each one sticks at, all listed one by one in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md). Scenes that will not run are listed too: the 561 MB `loft.blend` wants 8.8 GB of VRAM and this machine has 7.7 GB, so it stalls at `Sample 0/128` because the card cannot hold it. That is a capacity limit, and it says nothing about whether the ray tracing works.
3. The conclusions hold for this one configuration: an x86-64 macOS guest (macOS 26.7.3 / 25G342) under QEMU + reims-vgpu, virtual GPU reporting `AMD - GeForce RTX 5060 Ti` with 7.7 GB VRAM and Metal 4, 6 vCPU, 8 GB RAM, host Windows 11 + WHPX. Change the hardware, the driver version or the scene and nothing is guaranteed. To reproduce, first put the environment in the same state following [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md); installation, launching and getting files out are all in that document.

This project is a set of changes on top of upstream [reims-vgpu](https://github.com/steelbrain/reims-vgpu). Upstream is maintained by steelbrain, and thanks to them first for turning a virtual GPU into a usable open-source project and sharing it. Without it, none of the changes, measurements or the render below would exist. What we did is push on from there: get Metal 4 through, get ray tracing far enough to render a frame, and keep every change and every measured number in this repository. For installing and using upstream itself, read upstream's own documentation.

## How to install and use it (follow this order)

First, what you need. A Windows 11 host with WHPX enabled. A QEMU guest that can boot macOS; OVMF, OpenCore and a qcow2 disk are not in this repository, use your own. If you plan to build, also Rust `nightly-2026-11-03` and `C:\msys64\clang64\bin` on PATH, which supplies `clang`, `lld`, `ninja` and `meson`.

If you just want it running, do not build. Download `qemu-system-x86_64.exe` (257,691,648 bytes) and `reims-graphics.bundle.zip` (880,081 bytes) from Releases, install the bundle into the guest, change the paths in `scripts/launch-qemu.cmd` to your own and launch.

If you want to reproduce it from source, three steps.

1. Build the host library:

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <your reims-vgpu source dir>
```

The products land in `target\dist-vulkan\`: `lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

2. Build QEMU:

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

QEMU source is untouched; the script just links the library you built. Keep `--disable-werror`, otherwise one unused variable in `util/rcu.c` kills the build.

3. Install the guest driver:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Three traps here. The library and QEMU have to be built from the same `reims_vgpu.h` and swapped as a pair; `struct_size` guards the version and a mismatch is rejected when the device is created. On that system path `codesign` reports `Operation not permitted`; ignore it, an unsigned build loads anyway. After a reboot the guest has to reach the desktop and System Information has to show the GPU as `AMD - GeForce RTX 5060 Ti` with `Metal Support: Metal 4`; then the three parts are connected.

The launch parameters sit in `scripts/launch-qemu.cmd`. If you copy it, change three paths: the QEMU binary and the share directory its `-L` points at, the OVMF, OpenCore and disk under `D:\ReimsVMs\mac`, and the graphics device's option ROM. The parameters that matter are `-accel whpx`, `-smp 6` (set it to your physical core count, and re-measure if you change it), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, and `-display none`. With `-display none` there is no window to click, so send keyboard and mouse with `scripts/vmclick.ps1` and `vmtype.ps1` and take screenshots with QMP `screendump`; usage is under "Host-side scripts" below. Guest and host have no shared directory, so move files out through the guest's ssh or scp.

Run a benchmark to see it work. Install Geekbench in the guest from `https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`; the official download page returns 403 on some networks, this CDN link is steadier. Run `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` to skip the first two dialogs, then run once with `--compute Metal`, about a minute. How to read the score and the four things to record each run are in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

If it will not install, do not start describing the symptom; get the logs first. The host has `qemu-launch.log`; add `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` before launching for more lines. In the guest, `sudo log collect --last 10m`. The full three-step routine is in [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## How many points this machine scored

The environment is x86-64 macOS 26.7.3 (25G342), model `iMac20,1`, 6 vCPU, 8 GB RAM, the guest GPU reporting `AMD - GeForce RTX 5060 Ti` and `Metal Support: Metal 4`, on a Windows 11 + WHPX host. The test is Geekbench 7 Metal compute:

| Round | Score |
| --- | --- |
| baseline, this build | 113,939 |
| final configuration | 114,914 |
| same build, same day, no core pinning | **117,956, the highest measured here** |
| whole process pinned to 0x555 | 101,215 (14.2% lower, since reverted) |

Scores depend only on the same build with the same launch parameters. The model name in `-cpu` is what macOS is shown, not this machine's physical CPU, and changing `-smp` changes the score, so only the vCPU count is written here.

Only Geekbench 7 is reported publicly. Geekbench 6.5.0 ran the day before: 109,598 with the host under daily load, 133,342 after a reboot, with no code change in between, a 21.7% gap. That was the host's state at the time and nobody else can reproduce it, so those two numbers stay in `results.md` as a record and are not offered as something to believe.

Item-by-item scores, the platform fields as recorded, the comparison with the Apple side, and which data must not be compared across Geekbench versions are in [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). How to install, how to launch and how to use it afterwards, including building the host library and QEMU, where the guest driver goes, preparing Geekbench and pulling the score out, is in [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Where the Metal 4 switch is

The guest reads `Metal Support: Metal 4` instead of Metal 3 thanks to three changes. Each has a comment in the source saying how to revert it. Code and reasoning are in [docs/metal4.md](docs/metal4.md).

1. `lane()` in `crates/reims-vgpu/src/graphics/device_info.rs`, marked `METAL4-HOST-EXPERIMENT`: the host's family table answers "supported" for 5002.
2. `-supportsFamily:` in `guest/bundle/src/RgfxMetalDevice.mm`, marked `METAL4-EXPERIMENT`: before the table is consulted, 5002 returns `YES` directly.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, which implements `MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder` and `MTL4RenderCommandEncoder` on top of the classic encoders and the wire protocol. Function pointers and argument layouts are still refused. The ray-tracing creation entry points are wired up, see below.

To stay on Metal 3, skip those three files when copying the overlay.

Which `MTL4` classes are real implementations: six of them, allocator, command buffer, queue, argument table, compute encoder, render encoder. Which entry points refuse outright: compiler, archive, counters, argument layouts, tensor and so on. Dynamic libraries are the exception; `newDynamicLibrary:error:` and `newDynamicLibraryWithURL:error:` are real implementations and only work when the host reports `RGFX_FEATURE_DYNAMIC_LIBRARIES`. Which ones accept and do nothing, and which layer each is stuck at, the wire protocol, the host backend or Apple's private objects, is written item by item in [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

Ray tracing gets its own paragraph. Updated 2026-12-12: this line has moved from creation only to real hits, and the chain works end to end.

- The host Vulkan backend `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`. Triangle builds now take the host-side CPU vertex bytes. Before, the client's triangles sat in shared memory with no matching Vulkan buffer, which gave `bytes copied 0` and an empty structure; that root cause is gone.
- Four wire commands 0x21f through 0x222, CREATE, BUILD, COPY and BUILD_INSTANCES, decoded on the host side too.
- The guest's `MTLAccelerationStructure` object class, plus 4 creation entry points: size, size+resourceIndex, descriptor, size+descriptor.
- The guest's `RgfxAccelerationStructureCommandEncoder` is a real encoder, not a placeholder. It parses the first triangle geometry in `MTLPrimitiveAccelerationStructureDescriptor`, takes the vertex and index buffer object ids, offsets, `vertexStride`, `triangleCount` and `indexType`, scans the indices for the true `max_vertex` when they are readable, turns `copy` and `copyAndCompact` into COPY, and treats `refit` as a full build.

Measured on a macOS 26.7.3 guest, `make bundle` with 0 errors, artifact 2,363,336 bytes: `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Ray origin `(0.2, 0.2, 1.0)`, direction `(0, 0, -1)`, triangle `(0,0,0)-(1,0,0)-(0,1,0)`, geometric distance exactly 1.0. That hit number is computed, not a returned constant.

Another on-machine run on 2026-12-12, against the driver package actually installed, not a rebuild. Instance top-level build `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, hitting a triangle inside an instance through the TLAS. Creation on an owned buffer gives `NON_NIL`, and `HIT 1.000` after the build. Compacted size written back `COMPACTED_SIZE: 65536`. Heap creation `NON_NIL`, `HEAP_BUILD_STATUS: 4`. The previous README listed those four as not done; that came from the 12-08 source snapshot and the measurement voids it.

The same day we fixed a false gap in a capability bit. `MTLDevice.supportsRaytracing` always answered NO, `rt_platform/answers.rs` had `Some(false)` hard-coded and `lane()` in `graphics/device_info.rs` forced it to false again, while structures could in fact be built and hit all along. The bit now follows whether `VK_KHR_acceleration_structure` is really enabled, and the guest probe reads `SUPPORTS_RAYTRACING: 0 → 1`. `supportsRaytracingFromRender` stays false; rays emitted from fragments have not been measured. Apps usually ask this bit first and take the raster path on a NO, so this mattered more than filling stubs. On 2026-12-12 the intersection function table was completed as well: the creation entry points on pipeline state, 1 compute plus all 5 render stages; the `RgfxIntersectionFunctionTable` class; the opaque triangle entry; bindings for the five render stages and the compute encoder. All implemented, and the on-machine probe reads `RESULT: PASS`; details and output are in section 8 of `docs/metal4-unimplemented.md`. Also fixed the empty `xxxFunctionHandleWithFunction:` stubs in the five render stages and the five `newVisibleFunctionTableFromXxxStageWithDescriptor:` stubs that forwarded to the device by mistake. Two things still do not work, both in the translation layer: custom intersectors for box and curve, and the slot where a render shader reads a visible table, `DrawInput { cause: Slot }`.

## Ray tracing renders a frame: one finished proof (2026-12-15)

The above are probes and status bits. What follows is an image. In the guest's graphical terminal, Blender 4.2.23 LTS Cycles runs with only the virtual GPU enabled (`AMD - GeForce RTX 5060 Ti`, Metal), rendering Bitterli's Barbershop interior at 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, and the artifact's SHA-256 matches at both ends.

The mirror reflections, glass refraction, the colour bleeding from repeated bounces and the soft shadows in that frame are things a rasteriser cannot produce. One image is enough to show the ray-tracing chain reaches the point of rendering, without leaning on a probe. The exact command, terminal output, host-side captures, hashes and scope are in [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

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

The scope is still this one QEMU + reims-vgpu configuration. The heavier official scene `loft.blend`, 561 MB, peaks at 8.8 GB on this machine, past the 7.7 GB of VRAM, and stalls at `Sample 0/128`. That is the card not holding the scene, and it has nothing to do with how the ray tracing is implemented: the same driver renders Barbershop normally. It is recorded in the proof document.

## Same buffer, blit the vertices first then build: fixed 2026-12-12

This was logged as a real gap. Measurement showed the root cause was two things stacked. One, it ran too early: a build is an immediate message of the control ring, so on receipt it made its own command buffer, submitted and waited on a fence, while the blit only submits when the client commits. Two, the vertices were read from the wrong place: the client buffer's CPU mapping is never written back by the GPU and stays all zeros, and the device-side copy is only right when the build happens late enough.

The fix suspends the build (`PendingBuild`) and flushes it after the `finish_command_buffer` of the command buffer that follows. Vertices come preferably from the device-side `vkCmdCopyBuffer` copy; CPU bytes are used directly only when the client mapping really holds non-zero data, filled in by the CPU itself. The post-copy barrier adds `SHADER_READ`, and the CPU-direct path adds `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Measured after the fix: `mtas_stream` (same buffer blit→build) went from `-1.000` to `1.000`, and `mtas_stream2` and `mtas_stream3` the same. `mtas_stream4`, `mtas_stream5`, `mtas_query` and `mtas_inst` (`INSTANCE_PROVEN`) show no regression. The host log agrees: before the fix `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, after it the same probe reads `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

The intersection function table was completed on 2026-12-12, see the paragraph above and section 8 of the document. Two boundaries remain in the translation layer, and the second is half done: `air.intersection` can be decoded now and an intersection function can be registered as a library function entry (`box_isect` measures `kind=BoundingBox params=5`), but runtime dispatch is not written, so hit behaviour is unchanged. Building BUILD into the guest command stream, the `RGFX_OP_*ACCEL*` family, is now a performance job rather than a semantic gap.

One more thing needs saying. The guest source in `overlay/guest` is a 12-08 snapshot, older than the shipped package. Rebuilding with it through `make bundle` hit no triangles at all (`HIT_DISTANCE: -1.000`), and putting the original package back restored `1.000` at once. So shipping capability is defined by the binary package, and the instance branch in the overlay is unverified experiment code. Item-by-item evidence and reproduction commands are in the "Ray tracing" section of [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## How to use this overlay

`overlay/` mirrors the upstream tree one to one: 93 files, 8.02 MB, either changed by us or taken from upstream on 2026-12-12, see section 7 of `docs/build.md`. Copy it over an upstream checkout and build as the upstream README says.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # the QEMU build, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# the same thing on Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

These are whole-file replacements, not patches. Wherever a change landed in a file, that file differs from upstream, so copying the whole file applies the change.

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

The tree was unpacked on 2026-12-08 at 02:xx; 1,973 files carry that timestamp. Files modified later than that were touched afterwards: 40 of them at the time, and `dist3.log`, a stray build log, was left out. The ray-tracing round touched a few more, and the 2026-12-12 take-in of upstream's window ratio and icon modules added copies of 44 files, so the overlay is 93 files now, 8.02 MB. A modification time only says a file was written; it does not say the content differs from upstream. Copying the overlay wholesale is safe, unchanged files copy back identical. To diff by hunk you would need the upstream tree at the same commit, and we did not do that.

## Build artifacts (Release attachments)

`overlay/` is source. Build products do not go into git; they sit in this repository's Releases. These files are not upstream's release; we built them by copying `overlay/` over upstream source. Upstream is responsible for the source and not for these files.

| Attachment | Size | What it is |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | QEMU relinked against the `libreims_vgpu.a` built from this repository (`--target-list=x86_64-softmmu`, `--disable-werror`). This machine runs on it, and the ray-tracing hits came from it. Relinked on 2026-12-13 18:35: ray tracing item two, the intersection functions' own buffer channel; item three, the triangle intersector called on-machine; item four, emitting rays inside the render pipeline, with `supportsRaytracingFromRender` flipped to true on probe evidence; plus a compile regression fixed, caused by an extra argument at the box intersector call site when there is no owned buffer. All four probes PASS. |
| `reims-graphics.bundle.zip` | 880,081 B (2,491,536 B unpacked) | The guest-side Metal driver bundle, unsigned, goes into `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (not attached) | 295,269,924 B | Static library, needed to relink QEMU, together with `lib/pkgconfig/reims-vgpu.pc` and `include/reims_vgpu.h` (76,896 B). Build it per `docs/build.md`; ask and it gets uploaded. |
| `libreims_vgpu.dll` (not attached) | 179,615,744 B | The same code as a DLL, for direct in-process use on the host. Same again: build it or ask. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B (56 MB unpacked) | A snapshot of the whole source tree that produced the files above, 2,017 files, build directories removed. It discharges the GPL source obligation. |

Where the corresponding source is has changed. At first we assumed artifacts were some upstream master commit plus `overlay/`. On 2026-12-12 we pulled upstream and compared file by file, and the assumption did not hold.

- Upstream HEAD was `e9ac43bc` (12-11) at the time. Against that baseline our tree differs within source scope by 201 files with different content, plus 24 files upstream has and we do not.
- `overlay/` holds 93 files. 48 come from the ray-tracing round, 47 of them different from upstream and 1 identical. The other 45 were taken from upstream on 2026-12-12 in two batches: `de3b20bd`'s window-ratio implementation and its icon module, 41 files, and `a6db15eb`'s cap of the Shared pool by guest RAM, including `pool.rs`, `pool/takes.rs` and `pool/tests.rs`. The remaining ~150 differing files are not our changes; that tree itself is a different version from upstream today.
- We also compared the 323 upstream commits between 12-06 and 12-09 one by one. The smallest difference was still 225 entries, 202 changed and 23 deleted. No upstream commit reproduces this tree.

So these binaries correspond to a source tree unpacked on 2026-12-08 at 02:xx plus the current `overlay/` (93 files). It equals no upstream commit, so we do not write a tidy "upstream commit X plus overlay". The corresponding source is the Release attachment `reims-vgpu-source-snapshot-20261208.zip`: 2,017 files, 56 MB, with `vendor/`, `target/` and `build/` removed and everything else as it was. Unpack it, copy `overlay/` over it wholesale, and what you build is these binaries. How to build is in [docs/build.md](docs/build.md).

The QEMU side is unaffected and can be pinned. Baseline `c143c2f437a0c6388bc90091aab8518624ec1b9f`, and this repository changed not one character of QEMU source: `git status --porcelain` shows only `?? build-reims/`, and `git diff HEAD --stat` is empty. So take upstream QEMU source as it is.

Licence. Upstream code is redistributed under GPL-2.0-or-later or LGPL-3.0-or-later, the recipient chooses, with copyright held by the upstream authors. The QEMU side is GPL-2.0-or-later. The GPL requires that the corresponding source be available when binaries are distributed, and `reims-vgpu-source-snapshot-20261208.zip` is that source, so the combination is compliant and upstream source does not have to go into the git repository.

## Host-side scripts

There was no SSH on this setup, and the QEMU started with `-display none` had no `hostfwd` and no shared directory. These scripts were the only way to operate it.

| Script | Purpose |
| --- | --- |
| `scripts/launch-qemu.cmd` | the QEMU command this machine actually runs: WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` 2560x1440, user networking. The paths inside, `D:\ReimsVMs` and the QEMU location, are this machine's; change them. |
| `scripts/qmp.ps1` | sends one QMP command over the unix socket (`-Socket`), for example `screendump` |
| `scripts/qmpseq.ps1` | a whole QMP session: screenshot, then keys one at a time by qcode every 120ms, or type a block of text |
| `scripts/vmclick.ps1` | posts `WM_MOUSEMOVE`, `WM_LBUTTONDOWN` and `WM_LBUTTONUP` to the QEMU window to click in the guest, with coordinates from the guest framebuffer |
| `scripts/vmtype.ps1` | types text into the guest key by key, uppercase letters and symbols via shift combinations |
| `scripts/vmdrag.ps1` | drags a window inside the guest |

`vmclick.ps1` exists because QMP's built-in mouse injection does not work here. Every `input-send-event` with `btn` or `rel`/`abs` returns `{"return": {}}`, and the guest neither moves nor sees a click. The keyboard over QMP works, as long as events go one at a time; put 30 or more in at once and keys get dropped. Line the window's client area up with the guest framebuffer one to one (this VM is 2336x1316 with the window origin at screen 112,24) and the posted coordinates equal guest coordinates.

## When something breaks: get the log first

Do not describe the symptom first; give the log first. With a log I can point at the layer, whether it is the host Vulkan backend, the wire protocol, the guest driver or the app itself; without one there is only guessing. The three steps below run from fastest, give all of them if you can.

Step one, the host log. One command on Windows is enough. The launch script already redirects QEMU's stdout and stderr into `D:\ReimsGo\qemu-launch.log`, so the log is always there. For finer driver lines, add an environment variable before launching:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace is the most complete, but huge
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Attach `host-tail.log`. If the time from reproducing to failing is short, the whole `qemu-launch.log` is better.

Step two, the guest log, pick one of two. The least effort, one file to send, needs the admin password:

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Text only, no bundle:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` is a single file, send it as an attachment. `rgfx-client.log` is plain text, easy to paste in the message.

Step three, the command you ran. For any render, probe or app reproduction command, append `2>&1 | tee run.log` so the log and the exact command stay together. Like this repository's ray-tracing proof, one command gives both what the command was and what the result was:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

Bring these four and follow-up questions mostly stop:

1. configuration, the output of `system_profiler SPDisplaysDataType` in the guest (GPU name, Metal version, VRAM), plus the host's CPU, RAM and Windows version;
2. `host-tail.log` or the whole `qemu-launch.log`;
3. `rgfx.logarchive` or `rgfx-client.log`;
4. reproduction steps, every command from boot to the failure, reduced to the smallest scene you can, since a smaller scene locates faster.

With all four, most problems are located in one pass. Without logs there is only trial and error, the slowest road for both sides.

## Boundaries

- `vendor/qemu` is not here; it is the upstream submodule.
- No binaries are committed: the macOS disk image, QEMU build products and toolchains stay out, and the few large files that get built live only in Release attachments.
- One host, one GPU, one macOS build. The numbers were measured on this machine, and the variation quoted in the text is between repeated runs on it, not across machines.
- Geekbench 6 and Geekbench 7 scores are not comparable; details on the benchmark details page.

## Licence

The files under `overlay/` are upstream work, redistributed under the project's own terms: GPL-2.0-or-later or LGPL-3.0-or-later, the recipient chooses, copyright with the authors. See upstream's `LICENSE` and `LICENSES/`. The documents and scripts written here are provided under the same terms. Metal and macOS are trademarks of Apple Inc.; this repository has no connection with Apple Inc. or with the authors of reims-vgpu, and is not endorsed by them.
