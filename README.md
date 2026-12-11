# reims-vgpu: Metal on Windows, and what we changed

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) is a virtual GPU that gives
x86-64 macOS in QEMU accelerated graphics on the host GPU's Vulkan driver, through
macOS drivers of its own. This repository does not contain the project. It holds
**the files we changed**, the **measurements** they produced on one Windows host,
and the **host-side scripts** that drove the VM without SSH.

The project is upstream's. Read, install and file issues there:
<https://github.com/steelbrain/reims-vgpu>.

## What this machine measured

x86-64 macOS 26.7.3 (25G342), `iMac20,1`, 6 vCPU of an AMD Ryzen 5 9600X, 8GB, guest
GPU reported as `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`, WHPX on
Windows 11. Geekbench 7, **Metal** compute:

| run | score |
| --- | --- |
| baseline, this build | 113,939 |
| configuration final | 114,914 |
| same build, same day, no core pinning | **117,956 — the highest measured here** |
| all processes pinned to cores 0x555 | 101,215 (−14.2%, reverted) |

The first baseline run has a public result page:
<https://browser.geekbench.com/v7/gpu/488899>.

**Only Geekbench 7 is quoted.** Geekbench 6.5.0 was run the day before and gave
109,598 on a loaded host and 133,342 after a reboot — a 21.7% difference with no
code change in between. That is the host's state, not a result anyone can
reproduce, so those two numbers stay in `results.md` as a record and are not the
number this repository asks you to trust.

Numbers, per-field platform data, the Apple-side comparison and what must not be
compared across Geekbench versions: [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md).
How the VM was started, what Geekbench needed, and the UI traps:
[docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Metal 4: where the switch is

The guest says `Metal Support: Metal 4`, not Metal 3, because of three places —
each carries a comment that says how to undo it. [docs/metal4.md](docs/metal4.md)
has the code and the reasoning:

1. `crates/reims-vgpu/src/graphics/device_info.rs`, `lane()`: `METAL4-HOST-EXPERIMENT`
   — the host's family table answers yes to 5002.
2. `guest/bundle/src/RgfxMetalDevice.mm`, `-supportsFamily:`: `METAL4-EXPERIMENT`
   — a bare `return YES` for 5002 before the table is consulted.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm` — the `MTL4` classes
   (`MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`,
   `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`)
   implemented over the classic encoders and the wire, with ray tracing, function
   pointers and argument layouts still refused.

To keep Metal 3, skip those three files when copying the overlay.

## Using the overlay

`overlay/` mirrors the upstream tree's layout: 39 files, 4.06MB, the ones we
changed. Copy it over a checkout of upstream, and build as upstream's README says.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # the QEMU build, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# Windows, the same thing
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

These files replace upstream's whole file, not a patch: an overlay file differs
from upstream wherever the work landed, and copying it is the same as applying
that change.

### The files

| area | files |
| --- | --- |
| guest Metal drivers | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Vulkan backend | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, and `rt_platform.rs` |
| the platform's core | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| the device's wire | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| the guest's command decoding | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, and `graphics/device_info.rs` |
| the workspace | `Cargo.toml`, `Cargo.lock` |

### How this list was made

The tree this came from was unpacked on 2026-12-08 at 02:xx (1,973 files carry
that timestamp). Files whose mtime is later than that are the ones touched after:
40 of them, of which one, `dist3.log`, is a stray build log and is not here.
**mtime proves a file was written, not that its content differs from upstream.**
An overlay copy is safe either way — an unchanged file copies back identically —
but a per-hunk diff needs upstream's tree of the same commit to exist, and we have
not made one.

## The host scripts

These drove the VM from Windows without SSH, which is what this setup had: QEMU
started with `-display none`, no `hostfwd`, no shared directory.

| script | what it does |
| --- | --- |
| `scripts/launch-qemu.cmd` | the QEMU command this host ran: WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` at 2560x1440, user networking. Its paths (`D:\ReimsVMs`, the QEMU build) are this machine's; change them. |
| `scripts/qmp.ps1` | one QMP call over the unix socket (`-Socket`), e.g. `screendump` |
| `scripts/qmpseq.ps1` | a QMP session: screenshot, keys by qcode 120ms apart, or typing text |
| `scripts/vmclick.ps1` | clicks the guest by posting `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` to QEMU's window at the guest framebuffer's coordinates |
| `scripts/vmtype.ps1` | types text into the guest, one key at a time, with shift pairs for capitals and symbols |
| `scripts/vmdrag.ps1` | drags a window inside the guest |

`vmclick.ps1` exists because **QMP's own mouse injection did not work here**: every
`input-send-event` with `btn` or `rel`/`abs` returned `{"return": {}}` and the guest
sees no movement and no click. Keys over QMP work, so long as they go one at a
time — 30 or more in one batch lose some. Pointing the window's client area at the
guest's framebuffer 1:1 (this VM: 2336x1316 at screen origin 112,24) makes the
posted coordinates the guest's own.

## Boundaries

- `vendor/qemu` is not here; it is upstream's submodule.
- Not committed anywhere: the macOS disk image, the QEMU build, any toolchain.
- One host, one GPU, one macOS build. Every number here was measured on this
  machine; the spreads reported are run-to-run on it, not cross-machine.
- Geekbench 6 and Geekbench 7 scores are not comparable; see the results page.

## License

The files under `overlay/` are upstream's work, redistributed under the project's
own terms, GPL-2.0-or-later OR LGPL-3.0-or-later at the recipient's choice; their
copyright is its authors'. See upstream's `LICENSE` and `LICENSES/`. The documents
and scripts written here are offered under the same terms. Metal and macOS are
trademarks of Apple Inc.; this repository is not affiliated with, sponsored by, or
endorsed by Apple Inc. or by the reims-vgpu authors.
