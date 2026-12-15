Languages: **中文** · [English](compile-cache.en.md) · [日本語](compile-cache.ja.md) · [한국어](compile-cache.ko.md) · [Deutsch](compile-cache.de.md) · [Español](compile-cache.es.md) · [Français](compile-cache.fr.md)

# 编译缓存：让每次重启不再冷编

## 问题

Sponza 2K / 256 spp 在虚拟机里跑完要 80 秒左右，但每次重启后第一次跑要 240 秒以上，多出来的时间全花在 shader 编译上。渲染本身不是瓶颈。

## 三个根因

**1. 启动脚本自己把缓存挪走了。** `restart.ps1` 每次启动前把 `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` 整个改名成 `rt-old-75`，`stages/`（编译器产物）和 `pipelines-<UUID>`（驱动 pipeline cache）一起被扔掉，于是每次都从零开始编。

**2. 上游 Windows 分支的配额公式有缺陷。** `os/compile_helper/windows.rs` 里：

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged` 是提交电荷（含 pagefile，实测 43.2 − 6.5 = 36.7 GB），比物理内存 31.2 GB 还大，`ullTotalPhys.saturating_sub(charged)` 直接饱和成 0。结果 helper 的 room = 0 MiB、cap = 0 MiB，启动即被 `OverRoom { bytes: 1208320, cap: 0 }` 杀掉，全部退回主进程直编，冷跑 325 秒。

改成用提交上限（pagefile 总量）做减数：

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room 变成 4832 MiB、cap 3072 MiB，10 个 helper 全部正常退出（峰值 1560 MiB）。

**3. 座位配额只够一个 helper。** 把 `seat_cap` 从 `(0, Some(room)) => ceiling.min(room)` 改成 `Some(room) => ceiling.min(room / 2)`，让两个 helper 能并排。实测 `takes a seat beside` 计数仍是 0（guest 是同步等 `newComputePipelineState` 返回，host 手里同时只有一个 SPIR-V），所以并行没生效，但这个改动本身无害，留着。

## 数据

| 场景 | 耗时 |
| --- | --- |
| 直编、配额缺陷未修（cap 0） | 325 s |
| helper 链、配额修正后首次冷填充 | 324.81 s |
| 同一 exe 第二次（缓存热） | 83.66 s |
| 改 stamp 后重启首跑 | 84.58 s |
| 再验一次 | 98.80 s |
| 最近一次冷填充 | 101.84 s（Sample0 6.57 s） |

逐 stage 分解（清 stages、保留驱动缓存）：10 次填充合计 4.84 s，其中 device（NVIDIA 编译 ISA）0.56 s、compile（metal2vulkan 构建 SPIR-V）1.58 s、其余（helper 启动/管道/落盘）约 2.7 s；单样本 weight 514780 总 613 ms、weight 190132 总 362 ms。

结论：首次填充约 100 秒（含 helper 拉起），之后同版本重启的首跑稳定在 85–100 秒，纯渲染约 80 秒。剩下的差距主要是驱动侧首次 ISA 编译，改不动。

## 脚本改动

`scripts/restart-cache.ps1`：

- 用 `opencore.qcow2` 的修改时间做 stamp，版本没变就保留 `rt` 目录（不再 `rt-old-75`）。
- 保留的同时把 `stages/` 和 `pipelines-*` 刷新到 `rt-cache-backup`。
- `rt` 目录被清掉或不存在时，从备份恢复再启动。
- 只改 exe 不清 stage 缓存；opencore 变了才判定为新版本。

## 缓存包

`stages/` 10 个文件 32 MB + `pipelines-<UUID>` 4 MB，压缩后 35 MB：

https://aka.doubaocdn.com/s/h7DMGa7x3i

解压回 `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\` 即可跳过首次冷编。`pipelines-*` 绑定 GPU UUID 与驱动版本，换卡或升级驱动后自动失效（不会崩，只是重编一次）；`stages/` 是内容寻址，跨机可用。

## 补丁

`patches/compile-cache.patch` 两处，对 `crates/reims-vgpu-vulkan`：

```
git apply -p1 patches/compile-cache.patch
```

补完 `cargo xtask dist` 重编，再替换 exe 与 `reims-vgpu-compile.exe`。

## 语义版本：翻译器一变，旧产物必须全作废

`stages/` 是内容寻址，但寻址的 key 里装着 `metal2vulkan::cache::SEMANTICS_VERSION`（本次 2457）。它表示“翻译器输出的语义版本”，只认手工 bump，不认二进制。改了翻译器产出（ABI 元素大小、sampler 槽位、纹理声明、阶段填充顺序都算）却不升这个数，新构建会把旧构建写下的 lowering 和 pipeline 当命中的记录复用：两边的类型布局对不上，浮点值会被读成整数索引。

实测症状是整帧静默变黑，日志里 `Shadow buffer full (1036831949 / 2048)`——1036831949 是 `0x3DCCCCCD`，正是 `0.1f` 的比特位，阴影页索引被灌进了浮点垃圾。

规矩：只要动翻译器输出，先 bump `SEMANTICS_VERSION`，再编译。store 打开时看到版本比自己记的新，会把两代 generation 整批退役，不需要手工删目录。
