# reims-vgpu：在 Windows 上跑 Metal，以及我们改了哪些文件

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) 是一个虚拟 GPU：它借助宿主 GPU 的 Vulkan 驱动，加上一套自己的 macOS 驱动，让 QEMU 里的 x86-64 macOS 拿到硬件加速图形。

本仓库**不包含这个项目本身**，只放三类东西：我们**改动过的文件**、它们在一台 Windows 宿主机上产生的**实测分数**，以及驱动这台虚拟机用的**宿主端脚本**（当时没有 SSH，全靠它们操作）。

项目归上游所有。安装、读文档、报 issue 请去上游：<https://github.com/steelbrain/reims-vgpu>。

## 这台机器测了多少分

环境：x86-64 macOS 26.7.3（25G342），机型 `iMac20,1`，AMD Ryzen 5 9600X 上分 6 个 vCPU，8GB 内存，客户机里 GPU 报成 `AMD - GeForce RTX 5060 Ti`，`Metal Support: Metal 4`，宿主是 Windows 11 + WHPX。测试项为 Geekbench 7 的 **Metal** 计算：

| 轮次 | 分数 |
| --- | --- |
| 基线，本构建 | 113,939 |
| 配置层终态 | 114,914 |
| 同一构建、同一天、不绑核 | **117,956——本机实测最高** |
| 全进程绑在 0x555 上 | 101,215（低 14.2%，已还原） |

最早的基线有一次公开结果页：<https://browser.geekbench.com/v7/gpu/488899>。

**对外只报 Geekbench 7。** Geekbench 6.5.0 是前一天跑的，宿主带日常负载时 109,598，重启后 133,342——中间没有任何代码改动，差 21.7%。那是宿主当时的状态，不是别人能复现的成绩，所以这两个数只留在 `results.md` 里存证，不作为本仓库请你相信的数字。

逐项分数、平台各字段原值、苹果阵营对照、以及哪些数据不能跨 Geekbench 版本比较，见 [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md)。虚拟机怎么启动、Geekbench 怎么准备、界面上有哪些坑，见 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)。

## Metal 4 的开关在哪

客户机里能读到 `Metal Support: Metal 4` 而不是 Metal 3，靠的是三处改动，每处源码里都留了注释说明怎么撤回去。代码与理由见 [docs/metal4.md](docs/metal4.md)：

1. `crates/reims-vgpu/src/graphics/device_info.rs` 的 `lane()`：标记 `METAL4-HOST-EXPERIMENT`——宿主的家族表对 5002 回答"支持"。
2. `guest/bundle/src/RgfxMetalDevice.mm` 的 `-supportsFamily:`：标记 `METAL4-EXPERIMENT`——在查表之前，遇到 5002 直接 `return YES`。
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`——把 `MTL4` 的几个类（`MTL4CommandAllocator`、`MTL4CommandBuffer`、`MTL4CommandQueue`、`MTL4ArgumentTable`、`MTL4ComputeCommandEncoder`、`MTL4RenderCommandEncoder`）实现到经典编码器和线上的协议之上；函数指针、参数布局仍然拒绝；光线追踪的创建入口已经接上（见下文）。

想保持 Metal 3，复制 overlay 时跳过这三个文件即可。

哪些 `MTL4` 类是**真实现**（六个：分配器、命令缓冲、队列、参数表、计算编码器、渲染编码器），哪些入口**直接拒绝**（编译器、归档、计数器、动态库、参数布局、tensor 等），哪些是**接受但不做事**的空实现，以及每条卡在线上协议、宿主后端还是 Apple 私有对象的哪一层：**逐条写在 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) 里**。

光线追踪单独说（2026-12-12 更新）：宿主 Vulkan 后端（新增 `rt_platform/acceleration.rs`）、四条线命令（0x21f–0x222）、宿主解码、客户机绑定（compute 8224、render 4191）、客户机 `MTLAccelerationStructure` 对象类与 4 个创建入口**都已完成**，并在 macOS 26.7.3 客户机里 `make bundle` 编译通过（0 错误，产物 2,350,536 字节，导出 `_OBJC_CLASS_$_RgfxAccelerationStructure`）。还缺的是构建这一段：`accelerationStructureCommandEncoder` 仍返回 nil，因为 BUILD 现在是控制环上的立即消息、不是命令流 op，直接发会在填顶点的 blit 之前就构建。细节与证据见 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) 的「光线追踪」一节。

## 怎么用这份 overlay

`overlay/` 的目录结构与上游树一一对应，收录 45 个文件、4.20MB，都是我们改过的。把它覆盖到上游的检出目录上，再按上游 README 的说法编译。

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # QEMU 那份构建，194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# Windows 上等价的做法
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

这些文件是**整文件替换**，不是 patch：某处改动落在哪个文件，那个文件就与上游不同，整份复制过去等于应用了这处改动。

### 文件清单

| 区域 | 文件 |
| --- | --- |
| 客户机 Metal 驱动 | `guest/bundle/src/`：`RgfxMetalDevice.mm`、`RgfxMetalDevice+Unsupported.mm`、`RgfxRenderPipelineState.mm`、`RgfxResource.mm`、`RgfxResidencySet.h`、`RgfxEncoder.cpp`、`RgfxEncoder.hpp`、`RgfxCommandObjects.mm` |
| Vulkan 后端 | `crates/reims-vgpu-vulkan/src/rt_platform/`：`buffer.rs`、`device.rs`、`render.rs`、`compute.rs`、`acceleration.rs`、`render_pipeline.rs`、`pipeline.rs`，以及 `rt_platform.rs` |
| 平台核心 | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`、`core/platform.rs`、`core/testkit/impls/{compute,encoders,render,resource}.rs` |
| 设备的线协议 | `crates/reims-vgpu-graphics/src/wire.rs`、`include/reims_graphics_wire.h`、`src/ops/{render,compute}.rs`、`tests/header.rs` |
| 客户机的命令解码 | `crates/reims-vgpu/src/graphics/decode/`：`mod.rs`、`render.rs`、`compute.rs`、`fuzz.rs`、`function_table.rs`，以及 `graphics/device_info.rs` |
| 工作区 | `Cargo.toml`、`Cargo.lock` |

### 这份清单是怎么来的

这份树是 2026-12-08 凌晨 02:xx 解包的（有 1,973 个文件带这个时间戳）。修改时间晚于那个时刻的，就是之后被动过的：共 40 个，其中 `dist3.log` 是一份散落的编译日志，没有收进来。**修改时间只能证明文件被写入过，不能证明它与上游内容不同。** 按 overlay 整份覆盖是安全的——没改的文件复制回去也一模一样；但要按 hunk 做 diff，得先有同一 commit 的上游树，这个我们没做。

## 宿主端脚本

这套环境没有 SSH，`-display none` 启动的 QEMU 也没有 `hostfwd`、没有共享目录，下面这些脚本是当时唯一的操作手段。

| 脚本 | 作用 |
| --- | --- |
| `scripts/launch-qemu.cmd` | 本机实际跑的 QEMU 命令：WHPX、6 SMP、8GB、q35、`reims-graphics-pci` 2560x1440、user 网络。里面的路径（`D:\ReimsVMs`、QEMU 构建位置）是这台机器的，记得改。 |
| `scripts/qmp.ps1` | 通过 unix socket 发一条 QMP 命令（`-Socket`），例如 `screendump` |
| `scripts/qmpseq.ps1` | 一次完整 QMP 会话：截图、按 qcode 每 120ms 逐键发送，或输入整段文本 |
| `scripts/vmclick.ps1` | 给 QEMU 窗口投递 `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` 来点击客户机，坐标取客户机帧缓冲的坐标 |
| `scripts/vmtype.ps1` | 往客户机里逐键输入文本，大写字母和符号用 shift 组合 |
| `scripts/vmdrag.ps1` | 在客户机内拖动窗口 |

写 `vmclick.ps1` 的原因是**QMP 自带的鼠标注入在这台机器上不起作用**：所有带 `btn` 或 `rel`/`abs` 的 `input-send-event` 都返回 `{"return": {}}`，而客户机既没有移动也看不到点击。键盘走 QMP 是有效的，前提是逐条发送——一次塞 30 个以上会丢键。把窗口客户区对准客户机帧缓冲做 1:1 映射（这台虚拟机是 2336x1316、窗口原点在屏幕 112,24），投递的坐标就直接等于客户机坐标。

## 边界

- `vendor/qemu` 不在本仓库里，它是上游的 submodule。
- 任何地方都没有提交：macOS 磁盘镜像、QEMU 构建产物、任何工具链。
- 一台宿主机、一块 GPU、一个 macOS 构建。这里的每个数字都是在这台机器上测的；文中给的波动是同机多次之间的，不是跨机器的。
- Geekbench 6 与 Geekbench 7 的分数不可比，详见跑分明细页。

## 许可

`overlay/` 下的文件是上游的工作成果，按项目自身的条款再分发：GPL-2.0-or-later 或 LGPL-3.0-or-later，由接收方选择；版权归其作者。详见上游的 `LICENSE` 与 `LICENSES/`。本仓库写的文档与脚本按同样的条款提供。Metal 与 macOS 是 Apple Inc. 的商标；本仓库与 Apple Inc.、与 reims-vgpu 的作者均无关联，也未获其背书。
