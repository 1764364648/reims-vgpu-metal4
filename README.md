Languages: **中文** · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu：在 Windows 上跑 Metal，以及我们改了哪些文件

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) 是个虚拟 GPU。它拿宿主显卡的 Vulkan 驱动，加上一套自己写的 macOS 驱动，让 QEMU 里的 x86-64 macOS 有硬件加速的图形。

这个仓库不含上游的完整源码，放的是五样东西，每样都能自己核：我们改过的文件；改完在这台 Windows 机器上跑出来的分数；驱动这台虚拟机用的宿主脚本（那会儿没有 SSH，全靠它们）；编出来的二进制，走 Release 不进 git；还有一张光追出图，Blender Cycles 渲的 2K，命令、终端输出、屏幕实拍和哈希一起给，见 [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)。

每份文档都有七种语言，中英日韩德西法，点下面任意一行进去：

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

读之前先记住三件事，后面不再重复。

1. 数字都是这台机器上真跑出来的，没估、也没抄别人的。每个数字旁边都给跑法，命令原文、探针源码、日志三样里至少一样，哈希和日志也一并放出来，可以一项一项对。
2. 没做好的地方就写没做好。哪些 `MTL4` 类是空实现、哪些入口直接拒绝、卡在协议哪一层，逐条列在 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)。跑不动的场景也写进去：561 MB 的 `loft.blend` 要 8.8 GB 显存，这台机器只有 7.7 GB，显存装不下就卡在 `Sample 0/128`，这是显卡容量的问题，跟光追做得怎么样没有关系。
3. 结论只对这一套配置成立：QEMU + reims-vgpu 跑的 x86-64 macOS 客户机（macOS 26.7.3 / 25G342），虚拟 GPU 报 `AMD - GeForce RTX 5060 Ti`、7.7 GB 显存、Metal 4，6 个 vCPU、8 GB 内存，宿主 Windows 11 + WHPX。换了硬件、驱动版本或者场景，一概不保证。要复现，先照 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) 把环境装成同一个状态，安装、启动、往外取文件都写在那份文档里。

这个项目是在上游 [reims-vgpu](https://github.com/steelbrain/reims-vgpu) 上做的改动。上游由 steelbrain 维护，先谢谢人家把虚拟 GPU 做成能用的开源项目还公开分享，没有它，下面的改动、实测和出图都不存在。我们做的事是在这个基础上往前推：把 Metal 4 打通，把光追补到能出图，每一处改动和每一个实测数字都留在这个仓库里。上游自己的安装和用法，看上游的文档。

## 怎么安装、怎么用（照这个顺序做）

先说要什么。一台 Windows 11 宿主，开着 WHPX；一个能起 macOS 的 QEMU 客户机，OVMF、OpenCore、qcow2 磁盘这三样仓库不给，得用你自己的；要是打算自己编，还要 Rust `nightly-2026-11-03`，并且 `C:\msys64\clang64\bin` 在 PATH 里，`clang`、`lld`、`ninja`、`meson` 都由它提供。

只想让它跑起来的话，不用编。去 Release 下 `qemu-system-x86_64.exe`（257,691,648 字节）和 `reims-graphics.bundle.zip`（880,081 字节），把 bundle 装进客户机，再把 `scripts/launch-qemu.cmd` 里的路径改成你自己的，启动。

想自己从源码复现，三步。

1. 编宿主库：

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <你的 reims-vgpu 源码目录>
```

产物在 `target\dist-vulkan\`，要的是 `lib\libreims_vgpu.a`、`lib\libreims_vgpu.dll`、`include\reims_vgpu.h`、`lib\pkgconfig\reims-vgpu.pc`。

2. 编 QEMU：

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

QEMU 源码一个字没改，脚本只是把刚编的库链上去。`--disable-werror` 必须带着，不然 `util/rcu.c` 里一个没用上的变量就能把编译搞死。

3. 客户机装驱动：

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

这里有三个坑。库和 QEMU 要用同一份 `reims_vgpu.h` 编出来成对换，`struct_size` 是版本守卫，尺寸对不上，创建设备时就被拒。那个系统路径上 `codesign` 会报 `Operation not permitted`，不管它，unsigned 照样能加载。装完重启客户机，能进桌面，`系统信息` 里显卡写 `AMD - GeForce RTX 5060 Ti`、`Metal Support: Metal 4`，这三块才算接上。

启动参数都写在 `scripts/launch-qemu.cmd` 里，照抄的时候改三处路径就行：QEMU 本体和 `-L` 指的那个 share 目录，`D:\ReimsVMs\mac` 底下的 OVMF、OpenCore 和磁盘，还有图形设备那个 option ROM。要紧的参数是 `-accel whpx`、`-smp 6`（按你的物理核心数改，改了得重新测）、`-m 8192M`、`-device reims-graphics-pci,…,resolution=2560x1440`，还有 `-display none`。`-display none` 意味着没有窗口可以点，往客户机投键鼠用 `scripts/vmclick.ps1` 和 `vmtype.ps1`，截图用 QMP 的 `screendump`，用法在下面「宿主端脚本」。客户机和宿主之间没有共享目录，取文件走客户机的 ssh 或 scp。

跑个分试试。客户机里装 Geekbench，`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`，官网下载页在有些网络下会回 403，用这个 CDN 直链稳。先 `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` 把开头两个框绕过去，然后 `--compute Metal` 跑一次，差不多一分钟。分数怎么读、一次要记哪四样，见 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)。

装不上就别急着描述现象，先把日志拿出来。宿主那边有 `qemu-launch.log`，启动前加 `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` 能多出些行；客户机那边 `sudo log collect --last 10m`。三步的完整流程在 [docs/troubleshooting/README.md](docs/troubleshooting/README.md)。

## 这台机器测了多少分

环境是 x86-64 macOS 26.7.3（25G342），机型 `iMac20,1`，6 个 vCPU，8GB 内存，客户机里 GPU 报成 `AMD - GeForce RTX 5060 Ti`，`Metal Support: Metal 4`，宿主 Windows 11 + WHPX。测的是 Geekbench 7 的 Metal 计算：

| 轮次 | 分数 |
| --- | --- |
| 基线，本构建 | 113,939 |
| 配置层终态 | 114,914 |
| 同一构建、同一天、不绑核 | **117,956，本机实测最高** |
| 全进程绑在 0x555 上 | 101,215（低了 14.2%，已还原） |

分数只跟同一次构建、同一套启动参数有关。`-cpu` 里那个型号名是给 macOS 看的，不是这台机的物理 CPU，改 `-smp` 分数就变，所以这里只写 vCPU 数。

对外只报 Geekbench 7。Geekbench 6.5.0 是前一天跑的，宿主带着日常负载时 109,598，重启后 133,342，中间一行代码没改，差了 21.7%。那是宿主当时的状态，别人复现不出来，所以这两个数只留在 `results.md` 里存证，不用来让你信什么。

逐项分数、平台各字段的原值、跟苹果那一边的对照、哪些数据不能跨 Geekbench 版本比，都在 [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md)。怎么装、怎么启、装完怎么用，包括宿主库和 QEMU 怎么编、客户机驱动装在哪、Geekbench 怎么准备、分数怎么取，看 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)。

## Metal 4 的开关在哪

客户机里能读到 `Metal Support: Metal 4` 而不是 Metal 3，靠三处改动。每处源码里都留了注释，写着怎么撤回去。代码和理由在 [docs/metal4.md](docs/metal4.md)。

1. `crates/reims-vgpu/src/graphics/device_info.rs` 里的 `lane()`，标了 `METAL4-HOST-EXPERIMENT`，宿主的家族表对 5002 回答"支持"。
2. `guest/bundle/src/RgfxMetalDevice.mm` 里的 `-supportsFamily:`，标了 `METAL4-EXPERIMENT`，查表之前遇到 5002 就直接 `return YES`。
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`，把 `MTL4CommandAllocator`、`MTL4CommandBuffer`、`MTL4CommandQueue`、`MTL4ArgumentTable`、`MTL4ComputeCommandEncoder`、`MTL4RenderCommandEncoder` 这几个类实现在经典编码器和线上协议之上。函数指针和参数布局还是拒绝，光线追踪的创建入口已经接上了，下面会讲。

想留在 Metal 3，复制 overlay 时跳过这三个文件。

哪些 `MTL4` 类是真实现，一共六个，分配器、命令缓冲、队列、参数表、计算编码器、渲染编码器。哪些入口直接拒绝，编译器、归档、计数器、参数布局、tensor 这些；动态库是例外，`newDynamicLibrary:error:` 和 `newDynamicLibraryWithURL:error:` 是真实现，得宿主报了 `RGFX_FEATURE_DYNAMIC_LIBRARIES` 才通。哪些是接受但不做事的空实现，每条又卡在线上协议、宿主后端还是 Apple 私有对象的哪一层，都逐条写在 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)。

光追单独说。2026-12-12 更新，这一条已经从「只能创建」推进到真能命中，链路通了。

- 宿主 Vulkan 后端的 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`，三角形构建现在收宿主侧的 CPU 顶点字节。之前客户端三角形待在 shared 内存里，没有对应的 Vulkan 缓冲，结果 `bytes copied 0`，建出来的结构是空的，现在这个根因没了。
- 四条线命令 0x21f 到 0x222，CREATE、BUILD、COPY、BUILD_INSTANCES，宿主侧也解了。
- 客户机的 `MTLAccelerationStructure` 对象类，加 4 个创建入口，size、size+resourceIndex、descriptor、size+descriptor。
- 客户机的 `RgfxAccelerationStructureCommandEncoder` 是真编码器，不是占位。它解析 `MTLPrimitiveAccelerationStructureDescriptor` 的第一个三角形几何，取顶点和索引缓冲的对象 id、偏移、`vertexStride`、`triangleCount`、`indexType`，索引能读就扫一遍求真 `max_vertex`，`copy` 和 `copyAndCompact` 转成 COPY，`refit` 当整构建处理。

实测在 macOS 26.7.3 客户机上跑的，`make bundle` 0 错误，产物 2,363,336 字节：`BUILD_STATUS: 4`、`TRACE_STATUS: 4`、`HIT_DISTANCE: 1.000`、`HIT_PRIMITIVE: 0`。射线原点 `(0.2, 0.2, 1.0)`，方向 `(0, 0, -1)`，三角形 `(0,0,0)-(1,0,0)-(0,1,0)`，几何距离正好 1.0，这个命中数是真算出来的，不是返回的常量。

2026-12-12 又做了一次真机实测，跑的是线上装着的那个驱动包，不是重编产物。实例顶层构建 `TOP_SIZE: 4608`、`TOP_STATUS: 4`、`HIT_DISTANCE: 1.000`，穿过 TLAS 命中了实例里的三角形。自有 buffer 上创建出来是 `NON_NIL`，构建后 `HIT 1.000`。压缩尺寸回写 `COMPACTED_SIZE: 65536`。堆上创建 `NON_NIL`，`HEAP_BUILD_STATUS: 4`。上一版 README 把这四项写成「没做」，那是照 12-08 的源码快照下的结论，实测作废。

同一天还修掉一个能力位上的假缺口。`MTLDevice.supportsRaytracing` 以前一直答 NO，`rt_platform/answers.rs` 写死 `Some(false)`，`graphics/device_info.rs` 的 `lane()` 又给砸成 false，可结构其实早就建得出来、命得中。现在这个位跟着 `VK_KHR_acceleration_structure` 到底启没启用来走，客人探针读 `SUPPORTS_RAYTRACING: 0 → 1`。`supportsRaytracingFromRender` 还是 false，片元里发射线还没实测。App 一般都先问这个位，答 NO 就直接走光栅路径，所以这一条比补桩更要紧。2026-12-12 还把相交函数表补齐了：管线状态上的创建入口，计算 1 条加渲染 5 条全 stage；`RgfxIntersectionFunctionTable` 类；opaque triangle 入口；五个渲染 stage 和计算编码器的绑定，全实现，真机探针 `RESULT: PASS`，细节和输出在 `docs/metal4-unimplemented.md` 第八节。同时补掉了渲染管线五个 stage 的 `xxxFunctionHandleWithFunction:` 空实现，还有五个 `newVisibleFunctionTableFromXxxStageWithDescriptor:` 误转 device 的桩。做不到的还剩两条，都在翻译层：box/curve 的自定义 intersector，还有渲染着色器读可见表那个槽，`DrawInput { cause: Slot }`。

## 光追能出图：一张成品证据（2026-12-15）

上面那些是探针和状态位，下面这张是出片。客户机图形终端里跑 Blender 4.2.23 LTS 的 Cycles，只启用虚拟 GPU（`AMD - GeForce RTX 5060 Ti`，Metal），渲 Bitterli 的 Barbershop 室内场景，2560×1440、128 spp、`max_bounces=12`，`RENDER_SECONDS 115.78`，产物两端的 SHA-256 一致。

画里那些镜面反射、玻璃折射、多次弹射出来的彩色溢光和软阴影，光栅化管线做不出来。一张图就能说明光追链路真的通到了出图这一步，不用靠探针。命令原文、终端输出、宿主侧屏幕实拍、哈希和适用范围都在 [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md)（[English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)）。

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

适用范围还是那一套 QEMU + reims-vgpu 配置。更重的官方场景 `loft.blend`，561 MB，在这台机器上峰值 8.8 GB，超过 7.7 GB 显存，卡在 `Sample 0/128`。这是显存装不下，跟光追实现没有关系，同一套驱动跑 Barbershop 是正常出图的，记录也在证明文档里。

## 同缓冲先 blit 写顶点再构建：2026-12-12 已修

这条原来记的是真缺口，实测下来根因是两件事叠在一起。一是执行位置太早，构建是控制环的立即消息，收到就自建命令缓冲提交、等 fence，而 blit 要等客人 `commit` 才提交。二是顶点读错了地方，客人缓冲的 CPU 映射从来不会被 GPU 写回，永远是初始的全零，设备侧那份拷贝得等构建足够晚才是对的。

改法是把构建先挂起，`PendingBuild`，等后面那条命令缓冲的 `finish_command_buffer` 之后才冲刷执行。顶点优先取设备侧 `vkCmdCopyBuffer` 的拷贝，只有客人映射里确实有非零数据（CPU 自己填的）才走 CPU 字节直填。拷贝后的屏障补 `SHADER_READ`，CPU 直填那条补 `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`。

修完真机实测：`mtas_stream`（同缓冲 blit→build）从 `-1.000` 变 `1.000`，`mtas_stream2`、`mtas_stream3` 一样，`mtas_stream4`、`mtas_stream5`、`mtas_query`、`mtas_inst`（`INSTANCE_PROVEN`）都没回退。宿主日志对得上，修之前 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`，修之后同一支探针读到 `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`。

相交函数表在 2026-12-12 补齐了，见上面那段和文档第八节。翻译层还剩两条边界，第二条推进了一半：`air.intersection` 现在能解码，相交函数能注册成库函数条目（`box_isect` 实测 `kind=BoundingBox params=5`），只是运行时派发还没写，命中行为跟之前一样。把 BUILD 做进客户机命令流（`RGFX_OP_*ACCEL*` 那一族）现在是性能优化的事，不是语义缺口了。

还有一处得写清楚。`overlay/guest` 里的客户机源码是 12-08 的快照，比线上包旧。用它 `make bundle` 重编，实测三角形全打不中（`HIT_DISTANCE: -1.000`），把原包装回去立刻回到 `1.000`。所以线上能力以二进制包为准，overlay 里那个实例分支是没验证过的实验代码。逐条证据和复现命令在 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) 的「光线追踪」一节。

## 怎么用这份 overlay

`overlay/` 的目录结构跟上游树一一对应，93 个文件，8.02 MB，都是我们改过的，或者 2026-12-12 从上游取进来的，见 `docs/build.md` 第七节。把它盖到上游的检出目录上，再照上游 README 编译。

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

这些文件是整份替换，不是 patch。改动落在哪个文件，那个文件就跟上游不一样，整份复制过去，改动就生效了。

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

树是 2026-12-08 凌晨 02:xx 解包的，1,973 个文件带着那个时间戳。修改时间比它晚的，就是之后动过的：当时 40 个，其中 `dist3.log` 是一份散落的编译日志，没算进来。后来光追那一轮又动了几个，2026-12-12 取进上游的窗口比例和图标模块时加了 44 个文件的副本，overlay 现在 93 个，8.02 MB。修改时间只能说明文件被写过，说明不了内容跟上游不一样。整份覆盖是安全的，没改的文件复制回去也一模一样；但要按 hunk 做 diff，得先有同一 commit 的上游树，这个我们没做。

## 构建产物（Release 附件）

`overlay/` 是源码，编出来的东西不进 git，放在本仓库 Releases 里。这几个文件不是上游发的，是我们把 `overlay/` 盖到上游源码上自己编的，上游只对源码负责，不管这几个文件。

| 附件 | 大小 | 是什么 |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | 拿本仓库编出的 `libreims_vgpu.a` 重链的 QEMU，`--target-list=x86_64-softmmu`、`--disable-werror`。这台机器就是用它跑起来的，光追命中那组结果出在它身上。2026-12-13 18:35 重链过一次，光追第二项是相交函数的自有 buffer 通道，第三项是三角形 intersector 真机调用，第四项是在渲染管线里发射线、`supportsRaytracingFromRender` 跟着探针证据改成 true，另外修了没有自有 buffer 时盒 intersector 调用点多传一个参数引起的编译回归，四项探针全 PASS。 |
| `reims-graphics.bundle.zip` | 880,081 B（解包 2,491,536 B） | 客户机那边的 Metal 驱动包，没签名，装到 `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`。 |
| `libreims_vgpu.a`（未附） | 295,269,924 B | 静态库，重链 QEMU 要用，另外还要 `lib/pkgconfig/reims-vgpu.pc` 和 `include/reims_vgpu.h`（76,896 B）。照 `docs/build.md` 自己编就行，需要的话再补传。 |
| `libreims_vgpu.dll`（未附） | 179,615,744 B | 同一份代码的 DLL，宿主进程内直连时用。一样，自己编或者让我补传。 |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B（解包 56 MB） | 编出上面这些东西的整棵源码树快照，2,017 个文件，去掉了构建目录。GPL 的源码义务靠它履行。 |

对应源码在哪，这条后来改过。一开始我们以为产物等于上游某个 master 提交加 `overlay/`。2026-12-12 把上游拉下来逐文件比了一遍，这说法不成立。

- 上游 HEAD 当时是 `e9ac43bc`（12-11）。拿它当基线，我们的树在源码范围里有 201 个文件内容不同，另外 24 个上游有我们没有。
- `overlay/` 收的是 93 个文件：48 个来自光追那一轮，其中 47 个跟上游不同，1 个一模一样；剩下 45 个是 2026-12-12 分两批从上游取的，`de3b20bd` 的窗口比例实现和配套图标模块 41 个，`a6db15eb` 的 Shared 池按客户机 RAM 封顶那一批，含 `pool.rs`、`pool/takes.rs`、`pool/tests.rs`。其余约 150 个差异文件不是我们改的，是那棵树本身就跟现在的上游不同版。
- 又把 12-06 到 12-09 之间的 323 个上游提交挨个比，差异最少的一次也有 225 条，202 改 23 删。没有一个上游提交能把这棵树复原出来。

所以这几个二进制对应的是一棵 2026-12-08 02:xx 解包的源码树，加现在的 `overlay/`（93 个文件）。它不等于上游任何一个提交，我们也就不写「上游某提交 + overlay」那种好听的话。对应源码以 Release 的 `reims-vgpu-source-snapshot-20261208.zip` 为准：2,017 个文件、56 MB，`vendor/`、`target/`、`build/` 这些构建目录去掉了，其余原样打包。把它解开，再把 `overlay/` 整份盖上去，编出来就是这几个二进制。怎么编看 [docs/build.md](docs/build.md)。

QEMU 那边不受影响，能钉死。基线是 `c143c2f437a0c6388bc90091aab8518624ec1b9f`，本仓库没改过 QEMU 源码一个字，`git status --porcelain` 只多出一个 `?? build-reims/`，`git diff HEAD --stat` 是空的，所以 QEMU 直接用上游源码就行。

许可这块：上游代码按 GPL-2.0-or-later 或 LGPL-3.0-or-later 再分发，接收方自己选，版权归上游作者。QEMU 那边是 GPL-2.0-or-later。GPL 要求分发二进制的时候能给出对应源码，`reims-vgpu-source-snapshot-20261208.zip` 就是这份源码，所以这个组合是合规的，也不用把上游源码塞进 git 仓库。

## 宿主端脚本

这套环境没有 SSH，`-display none` 启的 QEMU 也没有 `hostfwd`，没有共享目录，当时只能靠下面这几个脚本操作。

| 脚本 | 作用 |
| --- | --- |
| `scripts/launch-qemu.cmd` | 本机实际跑的 QEMU 命令：WHPX、6 SMP、8GB、q35、`reims-graphics-pci` 2560x1440、user 网络。里面的路径，`D:\ReimsVMs` 和 QEMU 的位置，是这台机器的，记得改。 |
| `scripts/qmp.ps1` | 通过 unix socket 发一条 QMP 命令（`-Socket`），比如 `screendump` |
| `scripts/qmpseq.ps1` | 一次完整 QMP 会话：截图，按 qcode 每 120ms 逐键发送，或者输入整段文本 |
| `scripts/vmclick.ps1` | 给 QEMU 窗口投 `WM_MOUSEMOVE`、`WM_LBUTTONDOWN`、`WM_LBUTTONUP`，点客户机，坐标取客户机帧缓冲的 |
| `scripts/vmtype.ps1` | 往客户机逐键输文本，大写字母和符号用 shift 组合 |
| `scripts/vmdrag.ps1` | 在客户机里拖窗口 |

写 `vmclick.ps1` 是因为 QMP 自带的鼠标注入在这台机器上不管用。所有带 `btn` 或者 `rel`/`abs` 的 `input-send-event` 都回 `{"return": {}}`，客户机既不动也看不到点击。键盘走 QMP 是好的，前提是一条一条发，一次塞 30 个以上就会丢键。把窗口客户区对准客户机帧缓冲做 1:1 映射（这台虚拟机 2336x1316，窗口原点在屏幕 112,24），投出去的坐标就等于客户机坐标。

## 出问题了怎么问：先把日志抓下来

现象不用先描述，日志先给。有日志一眼能定位到哪一层，宿主 Vulkan 后端、线协议、客户机驱动还是 App 本身；没日志只能猜。下面三条按快的排，能给全就给全。

第一步，宿主侧日志。Windows 上一条命令就够，启动脚本本来就把 QEMU 的 stdout 和 stderr 重定向进 `D:\ReimsGo\qemu-launch.log`，日志一直在。想要更细的驱动日志，启动前加个环境变量：

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 换成 trace 最全，但很大
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

附上 `host-tail.log` 就行。如果从复现到出问题时间很短，整个 `qemu-launch.log` 更好。

第二步，客户机侧日志，两条里挑一条。最省事的，一个文件就能发，要管理员密码：

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

只想看文字，不打包：

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` 是单个文件，直接当附件发；`rgfx-client.log` 是纯文本，方便贴正文。

第三步，跑的那条命令本身。渲染、探针、App，复现命令一律在末尾加 `2>&1 | tee run.log`，日志和命令原文一起留下。像本仓库的光追证明，一条命令同时给出命令是什么、结果是什么：

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

发之前顺手带上这么四样，基本不用再追问：

1. 配置，客户机里 `system_profiler SPDisplaysDataType` 的输出，GPU 名、Metal 版本、显存，加上宿主的 CPU、内存、Windows 版本；
2. `host-tail.log` 或者整个 `qemu-launch.log`；
3. `rgfx.logarchive` 或者 `rgfx-client.log`；
4. 复现步骤，从开机到出问题的每一步命令，能缩到最小场景就缩，场景越小定位越快。

四样齐了，绝大多数问题一次就能定位。缺日志只能反复试探，那是双方最慢的路。

## 边界

- `vendor/qemu` 不在本仓库，它是上游的 submodule。
- 二进制不提交：macOS 磁盘镜像、QEMU 构建产物、工具链都不入库，编出来那几个大文件只放在 Release 附件里。
- 一台宿主机、一块 GPU、一个 macOS 构建。数字都是这台机器上测的，文里说的波动是同机多次之间的，不是跨机器。
- Geekbench 6 和 Geekbench 7 的分数不能比，细节在跑分明细页。

## 许可

`overlay/` 下的文件是上游的成果，按项目自己的条款再分发：GPL-2.0-or-later 或 LGPL-3.0-or-later，接收方选，版权归作者。具体看上游的 `LICENSE` 和 `LICENSES/`。本仓库写的文档和脚本按同样的条款给。Metal 和 macOS 是 Apple Inc. 的商标，本仓库跟 Apple Inc. 和 reims-vgpu 的作者都没有关系，也没得到他们的背书。
