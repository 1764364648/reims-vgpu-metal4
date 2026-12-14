Languages: [中文](compile-cache.md) · **English** · [日本語](compile-cache.ja.md) · [한국어](compile-cache.ko.md) · [Deutsch](compile-cache.de.md) · [Español](compile-cache.es.md) · [Français](compile-cache.fr.md)

# Compile cache: no more cold compiles on every restart

## The problem

Sponza 2K / 256 spp takes about 80 seconds inside the VM, but the first run after every restart takes more than 240 seconds, and all of the extra time goes into shader compilation. Rendering itself is not the bottleneck.

## Three root causes

**1. The launch script moved the cache away itself.** `restart.ps1` renamed the whole `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` to `rt-old-75` before every start, throwing away `stages/` (compiler output) and `pipelines-<UUID>` (driver pipeline cache) together, so every run compiled from zero.

**2. The quota formula in the upstream Windows branch is flawed.** In `os/compile_helper/windows.rs`:

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged` is the commit charge (pagefile included; measured 43.2 − 6.5 = 36.7 GB), which is larger than the 31.2 GB of physical memory, so `ullTotalPhys.saturating_sub(charged)` saturates to 0. The helper therefore gets room = 0 MiB and cap = 0 MiB, is killed at start-up by `OverRoom { bytes: 1208320, cap: 0 }`, everything falls back to compiling in the main process, and a cold run takes 325 seconds.

Use the commit limit (total pagefile) as the subtrahend instead:

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room becomes 4832 MiB and cap 3072 MiB; all 10 helpers exit normally (peak 1560 MiB).

**3. The seat quota only left room for one helper.** Changing `seat_cap` from `(0, Some(room)) => ceiling.min(room)` to `Some(room) => ceiling.min(room / 2)` lets two helpers run side by side. The measured `takes a seat beside` count is still 0 (the guest waits synchronously for `newComputePipelineState` to return, so the host only ever holds one SPIR-V at a time), so the parallelism does not actually take effect; the change itself is harmless, so it stays.

## Numbers

| Scenario | Time |
| --- | --- |
| Direct compile, quota bug unfixed (cap 0) | 325 s |
| Helper chain, first cold fill after the quota fix | 324.81 s |
| Same exe, second run (cache warm) | 83.66 s |
| First run after restart with a changed stamp | 84.58 s |
| Re-check | 98.80 s |
| Most recent cold fill | 101.84 s (Sample0 6.57 s) |

Per-stage breakdown (stages cleared, driver cache kept): 10 fills total 4.84 s, of which device (NVIDIA ISA compile) 0.56 s, compile (metal2vulkan builds SPIR-V) 1.58 s, the rest (helper start-up/pipeline/write-out) about 2.7 s; a single sample weight 514780 totals 613 ms, weight 190132 totals 362 ms.

Conclusion: the first fill costs about 100 seconds (helper start-up included); after that, the first run on a restart of the same version settles at 85–100 seconds, with pure rendering at about 80 seconds. What remains is mostly the driver-side first ISA compile, which we cannot change.

## Script changes

`scripts/restart-cache.ps1`:

- Uses the modification time of `opencore.qcow2` as the stamp; if the version has not changed, the `rt` directory is kept (no more `rt-old-75`).
- While keeping it, refreshes `stages/` and `pipelines-*` into `rt-cache-backup`.
- If the `rt` directory was cleared or does not exist, restores it from the backup before starting.
- Changing only the exe does not clear the stage cache; only a changed opencore counts as a new version.

## Cache bundle

`stages/` 10 files 32 MB + `pipelines-<UUID>` 4 MB, 35 MB compressed:

https://aka.doubaocdn.com/s/h7DMGa7x3i

Unpack it back into `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\` and the first cold compile is skipped. `pipelines-*` is bound to the GPU UUID and driver version, so it expires automatically after a card swap or driver upgrade (no crash, just one recompile); `stages/` is content-addressed and portable across machines.

## Patch

`patches/compile-cache.patch` has two hunks, against `crates/reims-vgpu-vulkan`:

```
git apply -p1 patches/compile-cache.patch
```

After applying, rebuild with `cargo xtask dist`, then replace the exe and `reims-vgpu-compile.exe`.
