Languages: **中文** · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu：在 Windows 上跑 Metal，以及我们改了哪些文件

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) 是一个虚拟 GPU：它借助宿主 GPU 的 Vulkan 驱动，加上一套自己的 macOS 驱动，让 QEMU 里的 x86-64 macOS 拿到硬件加速图形。

本仓库**不包含上游项目的完整源码**，放的是五类东西，每一类都能自己核：我们**改动过的文件**、它们在一台 Windows 宿主机上产生的**实测分数**、驱动这台虚拟机用的**宿主端脚本**（当时没有 SSH，全靠它们操作）、把源码编出来的**构建产物**（走 Release，不进 git，见下文「构建产物」），以及**光追的成品证据**（Blender Cycles 渲出的一张 2K 图，连命令、终端输出、屏幕实拍与哈希一起给，见 [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)）。

**每份文档都有七种语言的同一份内容**（中 / 英 / 日 / 韩 / 德 / 西 / 法），从下面任意一行进去即可：

| 文档 | 七种语言 |
| --- | --- |
| 构建与发布（安装、编译） | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| 安装、启动与测试（跑分怎么跑） | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| 跑分明细 | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| 这台设备上的 Metal 4 | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| 编译缓存 | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Metal 4 未实现清单 | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| 光追成品证据（Blender 出图） | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| 出问题了怎么问（抓日志三步） | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

读之前先把这三条定下来，后面的内容不再重复解释，也不会留下需要追问的余地：

1. **这里每个数字都是同一台机器上实跑出来的**，不是估算、不是引用别人的结果；给数字的地方都同时给出跑法（命令原文 / 探针源码 / 日志），哈希或日志一并附上，可以逐项复核。
2. **说不行的就写不行。** 哪些 `MTL4` 类是空实现、哪些入口直接拒绝、哪条卡在协议哪一层，逐条列在 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)；跑不过的场景（例如 561 MB 的 `loft.blend` 需要 8.8 GB 显存、这台机器只有 7.7 GB，显存不够卡死——是显卡容量问题，不是光追没做好）也写进文档，不藏。
3. **所有结论只对这一套配置成立**：QEMU + reims-vgpu 的 x86-64 macOS 客户机（macOS 26.7.3 / 25G342），虚拟 GPU 报 `AMD - GeForce RTX 5060 Ti`、7.7 GB 显存、Metal 4，6 vCPU、8 GB 内存，宿主 Windows 11 + WHPX。换硬件、换驱动版本、换场景一概不保证，复现前请先按 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) 把环境装成同一状态（安装、启动、取文件都在那份文档里）。

**本项目是在上游 [reims-vgpu](https://github.com/steelbrain/reims-vgpu) 的基础上做的改动**：上游项目由 steelbrain 维护，先感谢上游作者把虚拟 GPU 做成可用的开源项目并公开分享——没有它，下面这些改动、实测和成品证据都不存在。我们自己的工作就是在这个基础上继续往前推：把 Metal 4 打通、把光追链路补到能出图，并把每一处改动、每一个实测数字都留在本仓库里。上游项目本身的安装与用法以它自己的文档为准。

## 怎么安装、怎么用（照这个顺序做）

这一节给最短路径：**只想跑起来的人不用编**，想自己从源码复现的按三步编。细节在 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)（装与跑）和 [docs/build.md](docs/build.md)（编与发布）。

**先决条件**：一台 Windows 11 宿主，开着 WHPX；一个能起 macOS 的 QEMU 客户机（OVMF + OpenCore + qcow2 磁盘，这三样本仓库不提供，用你自己那份）；想自己编还要 Rust `nightly-2026-11-03`，并且 `C:\msys64\clang64\bin` 在 PATH 里（提供 `clang`、`lld`、`ninja`、`meson`）。

**路线 A：不编，直接用 Release 里的东西（最快）**

1. 下载 Release 里的 `qemu-system-x86_64.exe`（257,691,648 字节）和 `reims-graphics.bundle.zip`（880,081 字节）；
2. 把 bundle 装进客户机（见下面「客户机装驱动」那段）；
3. 拿 `scripts/launch-qemu.cmd` 当模板，把里面的路径改成你自己的，启动。

**路线 B：自己编，三步**

1. 宿主库：`pwsh -File scripts\build-lib.ps1 -SrcDir <你的 reims-vgpu 源码目录>`，产物在 `target\dist-vulkan\`（`lib\libreims_vgpu.a`、`lib\libreims_vgpu.dll`、`include\reims_vgpu.h`、`lib\pkgconfig\reims-vgpu.pc`）；
2. QEMU：`/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh`，源码零改动，只链接上面那个库；`--disable-werror` 必须带，否则 `util/rcu.c` 的一个告警会把它编死；
3. 客户机装驱动：

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

三点要记住：库与 QEMU 必须用**同一份** `reims_vgpu.h` 成对替换（`struct_size` 做版本守卫，尺寸不一致会在创建设备时被拒）；这个系统路径上 `codesign` 会报 `Operation not permitted`，unsigned 也能加载，忽略就行；重启客户机后能出桌面、`系统信息` 里显卡是 `AMD - GeForce RTX 5060 Ti`、`Metal Support: Metal 4`，才算三块接上了。

**启动与操作**

启动参数固化在 `scripts/launch-qemu.cmd`，照抄时只改三处路径：QEMU 本体与 `-L` 的 share 目录、`D:\ReimsVMs\mac` 下的 OVMF / OpenCore / 磁盘、图形设备的 option ROM。关键参数是 `-accel whpx`、`-smp 6`（按你的物理核心改，改了就得重测）、`-m 8192M`、`-device reims-graphics-pci,…,resolution=2560x1440`、`-display none`。`-display none` 下没有窗口可直接点，往客户机投键鼠用 `scripts/vmclick.ps1` / `vmtype.ps1`，截图用 QMP 的 `screendump`——这几支脚本的用法见下面「宿主端脚本」。客户机与宿主之间没有共享目录，取文件走客户机的 ssh / scp。

**用它：跑一次分**

客户机里装 Geekbench（`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`，官方下载页在部分网络下会 403），先 `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` 绕开首次的两个框，再 `--compute Metal` 跑一次，约 60 秒。分数怎么读、一次要记哪四样，见 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)。

**装不上怎么办**

先别描述现象，先给日志：宿主 `qemu-launch.log`（启动前加 `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` 能拿到更细的行）、客户机 `sudo log collect --last 10m`。三步全流程见 [docs/troubleshooting/README.md](docs/troubleshooting/README.md)。

## 这台机器测了多少分

环境：x86-64 macOS 26.7.3（25G342），机型 `iMac20,1`，6 个 vCPU，8GB 内存，客户机里 GPU 报成 `AMD - GeForce RTX 5060 Ti`，`Metal Support: Metal 4`，宿主是 Windows 11 + WHPX。测试项为 Geekbench 7 的 **Metal** 计算：

| 轮次 | 分数 |
| --- | --- |
| 基线，本构建 | 113,939 |
| 配置层终态 | 114,914 |
| 同一构建、同一天、不绑核 | **117,956——本机实测最高** |
| 全进程绑在 0x555 上 | 101,215（低 14.2%，已还原） |

分数只跟「同一次构建 + 同一套启动参数」有关：CPU 型号是启动参数给 macOS 看的，不是这台机的物理 CPU，改 `-smp` 就会改分数，所以这里只写 vCPU 数。

**对外只报 Geekbench 7。** Geekbench 6.5.0 是前一天跑的，宿主带日常负载时 109,598，重启后 133,342——中间没有任何代码改动，差 21.7%。那是宿主当时的状态，不是别人能复现的成绩，所以这两个数只留在 `results.md` 里存证，不作为本仓库请你相信的数字。

逐项分数、平台各字段原值、苹果阵营对照、以及哪些数据不能跨 Geekbench 版本比较，见 [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md)。**怎么装、怎么启动、装完怎么用**（宿主库与 QEMU 的编法、客户机驱动装在哪、Geekbench 怎么准备、分数怎么取），见 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)。

## Metal 4 的开关在哪

客户机里能读到 `Metal Support: Metal 4` 而不是 Metal 3，靠的是三处改动，每处源码里都留了注释说明怎么撤回去。代码与理由见 [docs/metal4.md](docs/metal4.md)：

1. `crates/reims-vgpu/src/graphics/device_info.rs` 的 `lane()`：标记 `METAL4-HOST-EXPERIMENT`——宿主的家族表对 5002 回答"支持"。
2. `guest/bundle/src/RgfxMetalDevice.mm` 的 `-supportsFamily:`：标记 `METAL4-EXPERIMENT`——在查表之前，遇到 5002 直接 `return YES`。
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`——把 `MTL4` 的几个类（`MTL4CommandAllocator`、`MTL4CommandBuffer`、`MTL4CommandQueue`、`MTL4ArgumentTable`、`MTL4ComputeCommandEncoder`、`MTL4RenderCommandEncoder`）实现到经典编码器和线上的协议之上；函数指针、参数布局仍然拒绝；光线追踪的创建入口已经接上（见下文）。

想保持 Metal 3，复制 overlay 时跳过这三个文件即可。

哪些 `MTL4` 类是**真实现**（六个：分配器、命令缓冲、队列、参数表、计算编码器、渲染编码器），哪些入口**直接拒绝**（编译器、归档、计数器、参数布局、tensor 等；动态库是例外——`newDynamicLibrary:error:` 与 `newDynamicLibraryWithURL:error:` 是真实现，宿主报了 `RGFX_FEATURE_DYNAMIC_LIBRARIES` 才通），哪些是**接受但不做事**的空实现，以及每条卡在线上协议、宿主后端还是 Apple 私有对象的哪一层：**逐条写在 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) 里**。

光线追踪单独说（2026-12-12 更新）：这一条已经从「只有创建」推进到**真命中**，整条链路都通了。

- 宿主 Vulkan 后端 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`：三角形构建现在接受宿主侧 CPU 顶点字节，解决的是「客户端三角形在 shared 内存、没有对应 Vulkan 缓冲，于是 `bytes copied 0`、构建出来的结构是空的」那个根因。
- 四条线命令 0x21f–0x222（CREATE / BUILD / COPY / BUILD_INSTANCES）及其宿主解码。
- 客户机 `MTLAccelerationStructure` 对象类与 4 个创建入口（size、size+resourceIndex、descriptor、size+descriptor）。
- 客户机 `RgfxAccelerationStructureCommandEncoder` 是**真编码器**，不是占位：解析 `MTLPrimitiveAccelerationStructureDescriptor` 的首个三角形几何，取顶点/索引缓冲的对象 id、偏移、`vertexStride`、`triangleCount`、`indexType`，索引可读时扫索引求真 `max_vertex`，`copy` 与 `copyAndCompact` 转成 COPY，`refit` 按整构建处理。

实测（macOS 26.7.3 客户机，`make bundle` 0 错误，产物 2,363,336 字节）：`BUILD_STATUS: 4`、`TRACE_STATUS: 4`、`HIT_DISTANCE: 1.000`、`HIT_PRIMITIVE: 0`。射线原点 `(0.2, 0.2, 1.0)`、方向 `(0, 0, -1)`，三角形 `(0,0,0)-(1,0,0)-(0,1,0)`，几何距离恰为 1.0——命中数是真的，不是返回的常量。

2026-12-12 二次真机实测（跑的是线上实际安装的驱动包，不是重编产物）：实例顶层构建 `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000`（穿过 TLAS 命中实例内三角形）；自有 buffer 上创建 `NON_NIL` 且构建后 `HIT 1.000`；压缩尺寸回写 `COMPACTED_SIZE: 65536`；堆上创建 `NON_NIL` 且 `HEAP_BUILD_STATUS: 4`。**上一版 README 把后四项列为「没做」，是照 12-08 源码快照下的结论，实测作废。**

同一天还修掉一处能力位假缺口：`MTLDevice.supportsRaytracing` 以前一直答 NO（`rt_platform/answers.rs` 写死 `Some(false)`，`graphics/device_info.rs` 的 `lane()` 又强制砸成 false），而结构其实早就能建、能命中。现在这个位跟着 `VK_KHR_acceleration_structure` 是否真启用走，客人探针 `SUPPORTS_RAYTRACING: 0 → 1`；`supportsRaytracingFromRender` 仍留 false（片元发射线还没实测）。App 普遍先问这个位，答 NO 就直接走光栅路径——所以这条比补桩更要紧。2026-12-12 又把相交函数表补齐了：管线状态上的创建入口（计算 1 条 + 渲染 5 条全 stage）、`RgfxIntersectionFunctionTable` 类、opaque triangle 入口、五个渲染 stage 与计算编码器的绑定全部实现，真机探针 `RESULT: PASS`（细节与实测输出见 `docs/metal4-unimplemented.md` 第八节）。同时补掉了渲染管线五个 stage 的 `xxxFunctionHandleWithFunction:` 空实现和五个 `newVisibleFunctionTableFromXxxStageWithDescriptor:` 误转 device 的桩。仍做不到的两条在翻译层：box/curve 的自定义 intersector，以及渲染着色器读可见表那个槽（`DrawInput { cause: Slot }`）。

## 光追能出图：一张成品证据（2026-12-15）

上面那些是探针和状态位，**下面这张是出片**：客户机图形终端里跑 Blender 4.2.23 LTS 的 Cycles，只启用虚拟 GPU（`AMD - GeForce RTX 5060 Ti`，Metal），渲 Bitterli 的 Barbershop 室内场景，2560×1440、128 spp、`max_bounces=12`，`RENDER_SECONDS 115.78`，产物 SHA-256 两端一致。

画面里的镜面反射、玻璃折射、多次弹射的彩色溢光与软阴影，光栅化管线做不出来——这是"光追链路真的通到出图"的成品级证据，不是探针。命令原文、终端输出、宿主侧屏幕实拍、哈希与适用范围都在 [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md)（[English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)）。

![Barbershop 2K 渲染结果：2560×1440、128 spp、Blender 4.2.23 LTS Cycles、Metal 虚拟 GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![客户机图形终端：命令原文与起跑时间 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![同一个终端窗口：Sample 128/128 Finished、Saved、Time 01:55.58、DEVICES、SCENE_STATS、RENDER_SECONDS 115.78、OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![客户机「预览」打开 barbershop_2k.png，标题栏可见文件名](docs/proof/raytracing-barbershop/preview.jpg)

| 项目 | 值 |
| --- | --- |
| 渲染器 | Blender 4.2.23 LTS（`d0cbe84903e8`），Cycles 路径追踪 |
| 设备 | 虚拟 GPU，`AMD - GeForce RTX 5060 Ti`，7.7 GB 显存，Metal 4 |
| 场景 | Bitterli Barbershop，1819 物体 / 559,267 三角面 |
| 输出 | 2560×1440，128 spp，`max_bounces=12`，降噪 |
| 耗时 | `RENDER_SECONDS 115.78`（采样段 `Time: 01:55.58`） |
| 文件 | `barbershop_2k.png`，4,597,878 字节，SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

适用范围同上：只在这一套 QEMU + reims-vgpu 配置上验证过；更重的官方场景 `loft.blend`（561 MB）在这台机器上峰值 8.8 GB，超过 7.7 GB 显存，卡在 `Sample 0/128`——**这是显存容量不够，不是光追实现的问题**（同一套驱动跑 Barbershop 正常出图），记录在证明文档里。

## 「同缓冲先 blit 写顶点、再构建」——2026-12-12 已修

这条原来记作真缺口，根因实测是两件事叠在一起：**执行位置太早**（构建是控制环立即消息，收到就自建命令缓冲提交并等 fence，而 blit 要等客人 `commit` 才提交）＋**顶点读错地方**（客人缓冲的 CPU 映射从不被 GPU 写回，永远是初始全零；设备侧那份拷贝在构建足够晚时才是对的）。

改法：宿主把构建先挂起（`PendingBuild`），等它后面那条命令缓冲 `finish_command_buffer` **之后**才冲刷执行；顶点优先取设备侧 `vkCmdCopyBuffer` 的拷贝，只有客人映射里确实有非零数据（CPU 自己填的）才走 CPU 字节直填；拷贝后屏障补 `SHADER_READ`，CPU 直填那条补 `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`。

修后真机实测：`mtas_stream`（同缓冲 blit→build）`-1.000 → 1.000`，`mtas_stream2 -1.000 → 1.000`，`mtas_stream3 -1.000 → 1.000`，`mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst`（`INSTANCE_PROVEN`）全部不回退。宿主日志同步印证：修前 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`，修后同一支探针是 `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`。

相交函数表在 2026-12-12 已补齐（见第 49 行那段与文档第八节）。翻译层还剩两条边界，但第二条已经推进了一半：`air.intersection` 现在能解码、相交函数能注册成库函数条目（`box_isect` 实测 `kind=BoundingBox params=5`），只是运行时派发还没写，命中行为与之前一样。把 BUILD 做进客户机命令流（`RGFX_OP_*ACCEL*` 一族）现在是性能优化项，不再是语义缺口。


还有一处必须写清：`overlay/guest` 的客户机源码是 12-08 快照，比线上包旧；用它 `make bundle` 重编后实测三角形都打不中（`HIT_DISTANCE: -1.000`），装回原包立刻恢复 `1.000`。所以线上能力以**二进制包为准**，overlay 里的实例分支属于未验证实验代码。逐条证据与复现命令见 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) 的「光线追踪」一节。

## 怎么用这份 overlay

`overlay/` 的目录结构与上游树一一对应，收录 93 个文件、8.02 MB，都是我们改过的，或者 2026-12-12 从上游取入的（见 `docs/build.md` 第七节）。把它覆盖到上游的检出目录上，再按上游 README 的说法编译。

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

这份树是 2026-12-08 凌晨 02:xx 解包的（有 1,973 个文件带这个时间戳）。修改时间晚于那个时刻的，就是之后被动过的：当时是 40 个，其中 `dist3.log` 是一份散落的编译日志，没有收进来。后来光追那一轮又动了几个文件，2026-12-12 取入上游窗口比例与图标模块时又加了 44 个文件的副本，overlay 现在共 93 个（8.02 MB）。**修改时间只能证明文件被写入过，不能证明它与上游内容不同。** 按 overlay 整份覆盖是安全的——没改的文件复制回去也一模一样；但要按 hunk 做 diff，得先有同一 commit 的上游树，这个我们没做。

## 构建产物（Release 附件）

`overlay/` 是源码，编出来的东西不放进 git，放在本仓库 Releases 里。**这些产物不是上游发布的，是我们把 `overlay/` 覆盖到上游源码后自己编的**；上游只对源码负责，不对这几个文件负责。

| 附件 | 大小 | 是什么 |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | 用本仓库编译出的 `libreims_vgpu.a` 重链的 QEMU（`--target-list=x86_64-softmmu`、`--disable-werror`）。这台机器上就是拿它跑起来的，光追命中那组结果出自它。2026-12-13 18:35 重链（光追第二项：相交函数自有 buffer 通道；第三项：三角形 intersector 真机调用；第四项：渲染管线里发射线，`supportsRaytracingFromRender` 随探针证据改为 true；并修掉无自有 buffer 的盒 intersector 调用点多传一个参数导致的编译回归），四项探针全 PASS。 |
| `reims-graphics.bundle.zip` | 880,081 B（解包 2,491,536 B） | 客户机侧 Metal 驱动包，未签名，装到 `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`。 |
| `libreims_vgpu.a`（未附） | 295,269,924 B | 静态库，重链 QEMU 需要它，加 `lib/pkgconfig/reims-vgpu.pc` 与 `include/reims_vgpu.h`（76,896 B）。按 `docs/build.md` 自行编译即可，需要的话再补传。 |
| `libreims_vgpu.dll`（未附） | 179,615,744 B | 同一份代码的 DLL 形态，宿主进程内直连时用。同上，自行编译或补传。 |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B（解包 56 MB） | 编出上面这批东西的整棵源码树快照，2,017 个文件，去掉构建目录。GPL 的源码义务由它履行。 |

**对应源码在哪（这条改过，因为查下来发现原来的说法不成立）**：一开始以为产物 = 上游某次 master 提交 + `overlay/`。2026-12-12 拉下上游仓库逐文件比对，这个说法被推翻：

- 上游 HEAD 当时是 `e9ac43bc`（12-11）。以它为基线，我们的树在源码范围内有 **201 个文件内容不同、24 个上游有而我们没有**。
- 而 `overlay/` 收了 **93 个文件**：48 个来自光追那一轮（其中 47 个与上游不同、1 个与上游一模一样），其余 45 个是 2026-12-12 从上游分两批取入的（`de3b20bd` 的窗口比例实现与配套图标模块 41 个，`a6db15eb` 的 Shared 池按客户机 RAM 封顶那一批，含 `pool.rs`、`pool/takes.rs`、`pool/tests.rs`）。剩下的约 150 个差异文件不是我们改的，是那棵树本身就和当前上游不同版。
- 又拿 12-06 到 12-09 之间的 323 个上游提交逐个比，差异条目最少的一次仍有 225 条（202 改 + 23 删）。**没有一个上游提交能复原这棵树。**

所以这几个二进制对应的是一棵 **2026-12-08 02:xx 解包的源码树 + 当前 `overlay/`（93 个文件）**，它不等于上游任何一个提交，也就不写「上游 X 提交 + overlay」这种漂亮话。对应源码以 Release 附件 `reims-vgpu-source-snapshot-20261208.zip` 为准：2,017 个文件、56 MB，去掉 `vendor/`、`target/`、`build/` 这些构建目录，其余原样打包，把它解开、再把 `overlay/` 整份覆盖上去，编出来的就是这几个二进制。怎么编见 [docs/build.md](docs/build.md)。

QEMU 侧不受这个影响，能钉死：基线 `c143c2f437a0c6388bc90091aab8518624ec1b9f`，且本仓库**没有改 QEMU 源码一个字**（`git status --porcelain` 只有 `?? build-reims/`，`git diff HEAD --stat` 为空），QEMU 补上游源码即可。

**许可**：上游代码按 GPL-2.0-or-later 或 LGPL-3.0-or-later（由接收方选）再分发，版权归上游作者；QEMU 侧 GPL-2.0-or-later。GPL 要求分发二进制时能给出对应源码，`reims-vgpu-source-snapshot-20261208.zip` 就是这份源码——所以这个组合是合规的，也不是把上游源码塞进 git 仓库。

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

## 出问题了怎么问：先把日志抓下来（最快三步）

本节有独立的多语言版本，内容与下面这段逐段对应：[English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md)。

**不用先描述现象，先给日志。** 有日志我一眼能定位到哪一层（宿主 Vulkan 后端 / 线上协议 / 客户机驱动 / App 本身）；没有日志只能靠猜。下面三条按「最快」排，能全给就给全。

**第一步：宿主侧日志（Windows，一条命令）**

启动脚本本来就把 QEMU 的 stdout/stderr 重定向进 `D:\ReimsGo\qemu-launch.log`，所以日志一直在。要更细的驱动日志，启动前加一个环境变量再跑：

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 换成 trace 最全，但很大
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

把 `host-tail.log` 附上即可；如果从复现到出问题时间很短，直接给整个 `qemu-launch.log` 更好。

**第二步：客户机侧日志（macOS，两条里选一条）**

最省事、一个文件就能发的（需要管理员密码）：

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

只想看文字、不想打包：

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` 是单个文件，直接当附件发；`rgfx-client.log` 是纯文本，方便贴进正文。

**第三步：跑的那条命令本身**

任何渲染、探针、App 的复现命令，都在末尾加 `2>&1 | tee run.log`，日志和命令原文一起留下。像本仓库光追证明那样，一条命令就能同时给出「命令是什么」和「结果是什么」：

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**发之前请顺手带上这四样，基本不用再追问**

1. 配置：客户机里 `system_profiler SPDisplaysDataType` 的输出（GPU 名、Metal 版本、显存），宿主 CPU/内存/Windows 版本；
2. `host-tail.log` 或整个 `qemu-launch.log`；
3. `rgfx.logarchive` 或 `rgfx-client.log`；
4. 复现步骤：从开机到出问题的每一步命令，能缩到最小场景就缩（场景越小我定位越快）。

有了这四样，绝大多数问题一次就能定位；缺了日志，只能靠反复试探，那是双方都最慢的路。

## 边界

- `vendor/qemu` 不在本仓库里，它是上游的 submodule。
- 仓库里不提交二进制：macOS 磁盘镜像、QEMU 构建产物、工具链都不入库，编出来的几个大文件只放在 Release 附件里。
- 一台宿主机、一块 GPU、一个 macOS 构建。这里的每个数字都是在这台机器上测的；文中给的波动是同机多次之间的，不是跨机器的。
- Geekbench 6 与 Geekbench 7 的分数不可比，详见跑分明细页。

## 许可

`overlay/` 下的文件是上游的工作成果，按项目自身的条款再分发：GPL-2.0-or-later 或 LGPL-3.0-or-later，由接收方选择；版权归其作者。详见上游的 `LICENSE` 与 `LICENSES/`。本仓库写的文档与脚本按同样的条款提供。Metal 与 macOS 是 Apple Inc. 的商标；本仓库与 Apple Inc.、与 reims-vgpu 的作者均无关联，也未获其背书。

