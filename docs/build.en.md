Languages: [中文](build.md) · **English** · [日本語](build.ja.md) · [한국어](build.ko.md) · [Deutsch](build.de.md) · [Español](build.es.md) · [Français](build.fr.md)

# How to build and publish

This repository holds source patches and documentation only. Binaries are not committed to git: a single artifact is 179 MB to 295 MB, which git is not built to carry.

## Toolchain (verified on this machine)

- Rust `nightly-2026-11-03`, Windows ship target `x86_64-pc-windows-gnullvm` (see `rust-toolchain.toml`)
- `C:\msys64\clang64\bin` must be on `PATH`; it provides `clang`, `lld`, `ninja`, `meson`
- The default msvc toolchain does not work — it fails with `linker link.exe not found`

## 1. Build the host library

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

Artifacts land in `target\dist-vulkan\`: `lib\libreims_vgpu.a` (295,011,564 B), `lib\libreims_vgpu.dll` (179,436,544 B), `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

## 2. Build QEMU (zero source changes)

Nothing in QEMU needs editing: `hw/display/reims-graphics-pci.c` simply uses the `reims_vgpu.h` that pkg-config points at. As long as the library header carries the window-ratio and scanout callback surfaces, it compiles.

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

Two traps:

- `-Werror` dies on `atfork_depth set but not used` in `util/rcu.c`, so `--disable-werror` is mandatory
- A full `ninja` stops at an undeclared Windows `pread` in `tests/qtest/pflash-cfi01-test.c`, which is unrelated to the main binary; build the exe target only

## 3. ABI note (important)

Both `RvgGraphicsCallbacks` and `RvgWindowConfig` use `struct_size` as a version guard. This version adds three surfaces:

- `RVG_WINDOW_RATIO_STEP_MAX` (256)
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written` (`RvgGraphicsScanoutWrittenFn`)

So the library and QEMU must be replaced as a pair built against the same `reims_vgpu.h`; otherwise the sizes disagree and creation is rejected.

## 4. Binary release

Distributed as GitHub Release attachments, never in git: `libreims_vgpu.a` (for statically linking QEMU), `libreims_vgpu.dll`, `qemu-system-x86_64.exe` (255,746,048 B).

## 5. Guest driver installation

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Verify with `cmp -s` afterwards. An unsigned build still loads (`codesign` reports `Operation not permitted` on that system path).

## 6. One-shot scripts

The two sections above are frozen into scripts, both verified by an actual run on this machine:

- `scripts/build-lib.ps1` — sets `PATH`, runs `xtask dist`, verifies the four artifacts, checks the three new API surfaces in the header
- `scripts/build-qemu.sh` — checks the ABI, runs configure (with `--disable-werror`), builds the exe target only

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Expected output: four lines for the library, `OK lib\libreims_vgpu.a 295011564 B` among them; for QEMU `ABI 检查通过` (ABI check passed), `ninja: no work to do`, and a `255746048 B` exe.

## 7. The upstream window-ratio implementation taken in on 2026-12-12

Upstream had two things we had only taken the declarations for, never the implementation. This time the real implementation was brought in:

- Keep the window at whole-step ratios: upstream `de3b20bd` (32 files, +2,879 lines). What was taken is the tree at that commit, 38 files in total; `crates/reims-vgpu-window`'s geometry, every native backend and `shape_checks` were all replaced.
- Repaint the scanout on dirty writes: the implementation from upstream `ddf1b04f` does **not** exist in the `de3b20bd` tree (two branches, the latter never merged into the former). So only the `scanout_written` declaration was kept (`reims_vgpu.h` line 397, `graphics.rs` line 333), so that QEMU can compile and register the callback; the host-side repaint logic is still empty.

Two things that bit us during the take-in:

1. `reims-vgpu-window/src/lib.rs` had `mod icon;` with no file behind it — the icon module was added upstream only on the evening of 12-08, so `src/icon.rs` and `icon/*.png` were taken along.
2. Taking the `de3b20bd` version of `crates/reims-vgpu/src/graphics.rs` directly would reference `refused::Cause`, `limit_host_memory` and `Pool::new(guest_ram)`, which our tree did not have yet (those are the memory changes after 12-08 22:31), and it would not compile. The version finally taken is `8b6ad7bb` (12-07 17:13): `copy_counts` already exists there, the memory changes have not landed yet, so it compiles. `graphics/tests.rs` comes from the same version.

Verification (after swapping the exe in the run directory, rebuilt and run on the same macOS guest):

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

Library artifacts: `libreims_vgpu.a` 295,267,008 B, `libreims_vgpu.dll` 179,622,400 B, `reims_vgpu.h` 76,896 B; QEMU relinked at 255,936,512 B.

## 8. Taking in upstream's "bound the Shared pool by the guest's RAM" on 2026-12-12

Upstream `a6db15eb` (12-08 22:31, `:bug: Bound the guest''s Shared pool by the guest''s RAM`, 16 files / +312 −97) solves a very concrete problem: the pool's range used to be "all of the GPU's memory heaps added up", which on this machine is **23,843 MiB**; the driver did not refuse, so an 8 GiB guest could eat through host memory (upstream measured on an RTX 2080 that an 8 GiB guest got 23.7 GiB of host-visible memory and the OOM killer eventually killed the VM). After the change the range is `min(sum of heaps, guest RAM)`, requests beyond it are refused as "no room in the range", and the guest bundle falls back to nil.

How it was taken in: six files — `pool.rs`, `pool/takes.rs`, `pool/tests.rs`, `graphics/tests.rs`, `decode/managed.rs`, `decode/fuzz.rs` — taken wholesale from upstream; `graphics.rs` cannot be overwritten wholesale (our version is `8b6ad7bb`, 12-07 17:13), so four spots were merged by hand:

1. `pool_range` gains a `guest_ram: Option<u64>` parameter, `room.sized(heaps, guest_ram)`, and the warning text becomes "the pool may take";
2. the computation of `guest_ram` moves from before `device_info` to after `memory_heaps` (because the pool needs it);
3. the pool's startup log prints one more clause, `at most the guest's N MiB of RAM`;
4. `Pool::new(range, guest_ram, host, now, source)` gains one parameter.

The header was not touched (upstream changed comments only this time, not a single ABI byte), so QEMU needs no change.

The verification used a one-off launch with `REIMS_VGPU_LOG=error,reims_vgpu::graphics=info` (the daily script runs at error level and does not show info lines), where the pool line reads:

```
pool: 8192 MiB of guest addresses at 0xac0000000, of 742400 MiB the host can give,
      for the GPU's 23843 MiB of memory heaps, at most the guest's 8192 MiB of RAM;
      its blocks are the GPU's own memory
```

The pool went from 23,843 MiB down to 8,192 MiB. Rebuilding `mtas_query` and re-running it on the same guest: `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`, `BUILD_PROVEN: hit the triangle at distance ~1` — ray tracing did not regress. Library `libreims_vgpu.a` 295,269,924 B, `.dll` 179,615,744 B; QEMU relinked at 255,929,856 B.

Upstream commits from the same batch that were **not** taken are recorded here with the reason, so this is not re-litigated later:

- `128cd597` (cap Private overflow by guest RAM): requires touching `rt_platform/device.rs` and `DeviceOptions::host_memory_limit`, which sits exactly on the ray-tracing patch path; decide after seeing the actual water level once Shared is capped.
- `0e85c35c` (pass the host's refusal reason to the guest): requires changing the `PAGES_BUFFER_ADDRESS` wire header text, and both QEMU and the option ROM records would have to follow; for single-machine personal use only the error code is missing.
- `be188d7e` (autorelease leak), `48634183` (don't answer with the wrong pixel when the pool is full): both are "is the behaviour right once the pool is full" questions, which presuppose the pool cap; wait until it actually hits the ceiling.
- `d2794e05` (cross-context pin crosstalk): only triggers when two guest processes pin into each other's Private blocks; verification and daily use are single-process, single-context.
