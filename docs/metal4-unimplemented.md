# Metal 4 的桩：我们真做了哪些类，哪些还是空的，为什么

这份文件回答三件事：客户机 bundle 里哪几个 `MTL4` 类是真实现、哪些入口直接拒绝、哪些"接受但不做事"，以及每条到底卡在哪。所有结论都对应代码：`overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`。**行号口径（2026-12-15 复核后统一）**：标 `overlay` 的是仓库 `overlay/` 里的 12-08 快照（18 个文件）；标「线上包」「12-14」的是客户机 `~/r/guest/bundle/src` 里实际装着的 12-14 包（221 个文件）。两份不是一回事，数出来的数字也不同，所以下文都写明是哪一份。

> **适用范围（重要）**：本文件上下所有内容——实现状态判断、探针输出、性能数字、复现命令与结论——**只在本作者这一台自建机器配置上实测过**：Windows 宿主 + x86_64 macOS 客户机（QEMU + reims-vgpu），客户机显卡对端实测报告为 `AMD - GeForce RTX 5060 Ti`，驱动与 bundle 均为文中各条目日期所示的版本。**换到其他机器、其他 GPU、其他驱动版本、其他宿主或客户机平台，不保证能用，也不保证结果一致**；本文不为任何他方环境背书，请以你自己环境里的实测结果为准。

## 一、真实现的 MTL4 类：六个经典对象 + 编译器两件（2026-12-15 复核）

Metal 4 的 `MTL4` 对象里，最早实现的是下面这六个，它们都工作在同一套经典线协议之上；2026-12-14 的线上包里又补上了编译器两件（`RgfxMTL4Compiler`、`RgfxMTL4CompilerTask`，见第二节第一行），所以在线上包源码里 `grep -c '@implementation RgfxMTL4'` 数出来是 **8**，而仓库 `overlay/` 的 12-08 快照里仍是 **6**。两个数都对，取决于数的是哪份树。

| 类 | 实现的协议 | 真做了什么 | 已知局限 |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | 只是一个令牌：分配不占内存，`allocatedSize` 返回 0，`reset` 不做任何事 | 线上没有 per-allocator 的内存可回收，内存其实来自经典 command buffer |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | 每次 `beginCommandBuffer…` 从设备唯一的经典队列取一个 `MTLCommandBuffer`；`renderCommandEncoderWithDescriptor:` 与 `computeCommandEncoder` 真建编码器；`endCommandBuffer` 记账；提交时 `rgfxSubmit` 把经典 buffer `commit`；debug group 透传 | 没有 Metal 4 的 GPU 侧依赖解析，录制顺序就是提交顺序 |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` 逐个调 `rgfxSubmit`；`signalEvent:value:` / `waitForEvent:value:` 用一个只装这一条 op 的经典 buffer 实现，保证与编码顺序一致 | 没有 drawable，没有稀疏映射 |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | 按槽位记四种名字：buffer 的 GPU 地址、buffer 的 resource ID、纹理 ID、采样器 ID | `setAddress:attributeStride:atIndex:` 的 stride **也记**（`_bufferStrides`，渲染编码器真发 `setVertexBuffer:offset:attributeStride:atIndex:`）；表本身不产生绑定，绑定发生在 `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | 设管线、`setArgumentTable:` 按槽解析并绑定、线程组内存、`dispatchThreadgroups:…`、`dispatchThreads:…`（把线程换算成组，向上取整）、按 GPU 地址的间接 dispatch（先解析回 buffer + offset）、`endEncoding` | `setImageblockWidth:height:` 空操作；`dispatchThreadsWithIndirectBuffer:…` 不编码 |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | 把 `MTL4RenderPassDescriptor` 整份复制成经典 pass（附件、清除值、load/store、尺寸、`visibilityResultBuffer` 都在），`setArgumentTable:atStages:` 按 vertex/fragment/tile 三个阶段拆成经典逐槽调用，`endEncoding` 收尾 | 其余选择器靠 `forwardingTargetForSelector:` 转发给经典编码器，转发不到的没有独立实现 |

还有一个容易看错的地方：文件开头那段注释（约 471–485 行）写着"Metal 4 的编码器还不在这里，`renderCommandEncoderWithDescriptor:` 和 `computeCommandEncoder` 仍返回 nil"——**那段是更早写的，已经过时**。这两个入口现在都返回真编码器。

另外两个私有选择器也接了：`newCommandQueue4` 返回普通 `MTL4CommandQueue`，`newDevicePoolAliasedCommandAllocator` 返回普通分配器（因为这个分配器本来就不占内存，别名等于不别名）。

## 二、直接拒绝的入口：返回 nil，带错误或一条 unsupported 日志

> **2026-12-14 复核（以客户机 `~/r/guest/bundle/src`，223 文件、最新 12-14 为准）**：本节有 8 条已经不是"拒绝"了，线上包里有实现类与实现体，下面表内逐条用「**12-14 已实现**」标出并给出文件行号。仓库里的 `overlay/guest/bundle/src` 是 12-08 的 18 文件快照，仍停在拒绝版本 —— 这是本节此前写错的根因，不是实现退回去了。计数器类的实现是"对象与 storage 真存在、采样值填 `MTLCounterErrorValue`（0xFF…）/ 0"：入口不再 nil，数值仍不是真 GPU 计数，两者要分开说。

### 编译器与管线数据

| 入口 | 返回 | 错误域 / 码 | 为什么 |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **12-14 已实现**：`RgfxMTL4Compiler`（返回非 nil） | 无（不再报错） | 原来写"没有实现类、线上也没有编译命令"是照 12-08 快照写的。线上 `Unsupported.mm:262` 返回 `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`；`RgfxMTL4Compiler.mm`（同文件 `@implementation` 1589 行）把 `MTL4LibraryDescriptor` 转给设备的经典 `newLibraryWithSource:options:error:`，另有 `RgfxMTL4CompilerTask`（1904 行）承接 completionHandler 形式；`pipelineDataSetSerializer` 仍返回 nil（线上确无数据集序列化），`newDynamicLibrary:` 两条在编译器上明确报"Dynamic libraries have no creator on this device" |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1（`MTLDeviceErrorNotSupported`），"Device does not support Metal 4." | 没有归档/反归档链路，任何 URL（包括 nil）都拒绝 |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | 日志 | 管线集合的序列化没有线上命令 |
| `newPipelineLibraryWithFilePath:error:` | nil | 日志 | 管线库文件格式是 Apple 私有的 |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 时 `MTLBinaryArchiveDomain` 2 "At least one option must be set."；options≠0 时走 unsupported | Metal 4 的 binary library 入口仍拒；**但经典 `MTLBinaryArchive` 这条链是活的**：`newBinaryArchiveWithDescriptor:` 真建（`RgfxMetalDevice+Pipelines.mm:1218`），`RgfxBinaryArchive` 有完整的 add（compute / render / tile / mesh 四种 pipeline functions、function、library）+ `serializeToURL:error:`（真校验父目录、`rgfxWriteArchiveFile` 组包、`RgfxWriteFileWhole` 原子写，`RgfxBinaryArchive.mm:666` 起 + `RgfxBinaryArchiveFile.cpp`）。原来"二进制库需要编译产物序列化，线上没有"只对 Metal 4 成立 |

### 计数器与时间戳

| 入口 | 返回 | 为什么 |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **12-14 已实现**：`RgfxCounterHeap`，非 nil（只有 descriptor nil 或 `count==0` 才 nil） | 线上包有 `RgfxCounterHeap.mm`：driver-owned 的 `count * 8B` 共享 buffer，条目初值 0（"没人写过就等于 invalidated 的 resolve 值 0"），`resolveCounterRange:` / `invalidateCounterRange:` 都真做。原来写"线上没有 Metal 4 counter heap 命令"指的是没有 GPU 侧写条目的命令，入口本身不拒 |
| `newCounterSampleBufferWithDescriptor:error:` | **12-14 已实现**：`RgfxCounterSampleBuffer`，非 nil | `RgfxMetalDevice+Resources.mm:640` 真建对象；`RgfxCounterSampleBuffer.mm` 按 `counterSet.counters`（空集也按 1）算 stride、建 Shared `MTLBuffer`，再 `memset(0xFF)` —— 每个采样读出来都是 `MTLCounterErrorValue`（不是真计数）。只有 descriptor 为 nil 或 `sampleCount==0` 才报 `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **真 resolve**：转 `resolveCounterRange:`（Shared 才给数，Private 或越界给 nil） | 原写"nil"与源码不符：`Resources.mm:663` 直接 `return [buffer resolveCounterRange:range]` |
| `writeTimestampIntoHeap:atIndex:` | **静默不写**，且**不记日志** | `Unsupported.mm:674` 方法体为空，注释写明"本 lane 不携带时间戳查询，条目保持 0" |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **真实现**：把 `MTL4BufferRange` 的 GPU 地址经 `RgfxAddressIndex` 解析回 buffer，用经典 buffer 发 copy | 原写"记 unsupported"与源码不符：`Unsupported.mm:682` 是真实现 |

### 光线追踪：创建、绑定、构建、实例、堆、压缩尺寸、同缓冲 blit→build 都通了

这一块要分开讲：宿主侧早就做完；客户机侧的对象类、创建入口、构建编码器都已实现，并在真机 macOS 客户机里跑出命中（`HIT_DISTANCE: 1.000`）。**这份文档上半段原来写「构建编码器仍返回 nil」是过时的，以本节和文末「实现实况」为准。** 2026-12-12 二次实测又推翻了上一版列的另外四条（实例构建、堆上创建、自有 buffer 创建、压缩尺寸回写）：用线上实际安装的驱动包重跑，四条全通，证据见下文「二次真机实测」。同日又修掉了「同一命令缓冲里 blit 先写顶点、再构建读不到」这条语义缺口：`mtas_stream` / `stream2` / `stream3` 从 `-1.000` 全部变成 `1.000`，`mtas_query`、`mtas_inst` 不回退。**这段原先把「相交函数表」记成唯一剩下的缺口，已经作废**：表在 12-12 / 12-13 已打通（管线态创建入口、opaque triangle 条目、五个渲染 stage 与计算编码器的绑定、渲染着色器读可见表槽，见第八节），现在仍然不通的只有 8.16 那一条「一次 dispatch 多张表各一套 intersector 参数」；另外 device 级 `newIntersectionFunctionTableWithDescriptor:` 仍返回 nil，App 只能在管线状态上建表（`RgfxMetalDevice+Unsupported.mm` 里那条 `RGFX_UNSUPPORTED(kRayTracing)`）。

**已经实现的部分（都是我们加的，上游没有）：**

| 层 | 具体做了什么 | 怎么验证 |
| --- | --- | --- |
| 宿主 Vulkan 后端 | 新增 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`（2026-12-15 复核：overlay 快照里 **105,071 字节 / 2,041 行**，工作树 `rv-src/reims-vgpu-master` 里 105,710 字节 / 2,054 行；旧版写的 67,447 字节 / 1,342 行是更早一次快照的数字）：`make`、`build_triangles`、`build_instances`、`copy_to`（含 compact 形式）、`sizes_for_triangles`、`gpu_address`、`destroy`，最终落到 `VkAccelerationStructureKHR` | 上游 `rt_platform/` 没有 `acceleration.rs` |
| 平台对象 | `core/platform/device.rs` 的 `new_acceleration_structure`、build、copy 三个口子；`rt_platform.rs` 里 `type AccelerationStructure = acceleration::Acceleration`、`pub mod acceleration` | 上游无这两个文件里的这些成员 |
| 线协议 | **六条命令**：`RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）、`_BUILD`（0x220）、`_COPY`（0x221）、`_BUILD_INSTANCES`（0x222）、`_BUILD_BOXES`（0x223）、`_BUILD_CURVES`（0x224），定义在 `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687–1707`（旧版只写了前四条，落下了 box / curve 两条） | 上游 `wire.rs` 里 `ACCELERATION_STRUCTURE` 一共只出现 1 次，命令为零 |
| 宿主解码 | `crates/reims-vgpu/src/graphics/decode/mod.rs` **六个分支**（2026-12-15 复核的行号，overlay 快照）：CREATE（5494 行）、BUILD（5513）、COPY（5635）、BUILD_INSTANCES（5653）、BUILD_BOXES（5725）、BUILD_CURVES（5787），并按对象 ID 管生命周期（`ObjHandle::AccelerationStructure`）；旧版写的「四个分支 / 5445、5462、5521、5539」是加 box、curve 之前的行号 | 上游解码器里这几个命令**一个分支都没有** |
| 客户机绑定 | compute 的 `setAccelerationStructure:atBufferIndex:`（op 8224）和 render 的 vertex/fragment/tile/object/mesh 五阶段（op 4191）**从「空实现」改成真编码**（`computeSetAccelerationStructure` / `renderSetAccelerationStructure`） | 上游这几条是 `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`，一个字节都不发 |
| C 头文件 | `include/reims_graphics_wire.h` 同步了这六条 op 与绑定 op | 上游无 |

**2026-12-12 补上、并且已在真机客户机里编译通过的部分：**

| 层 | 做了什么 | 文件 |
| --- | --- | --- |
| 客户机 `MTLAccelerationStructure` 对象类 | 新增 `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`；工厂 `+accelerationStructureWithSize:type:device:serializer:`；`size` 报创建时的尺寸，`gpuAddress` 报 0（存储由宿主自己放，线协议里的 create 不带地址），`allocatedSize` = size，`storageMode` / `resourceOptions` 为 Private，`hazardTrackingMode` 为 Tracked，`cpuCacheMode` 为 DefaultCache；`dealloc` 走 `rgfxRetireThen:nullptr`，与其它资源同一条退役路径 | `RgfxAccelerationStructure.h` / `.mm`（新增） |
| 设备创建入口 | 4 条真创建：`newAccelerationStructureWithSize:`、`…WithSize:resourceIndex:`、`…WithDescriptor:`、`…WithSize:withDescriptor:`；后三条的 bottom/top level 类型从描述符的 `type` 取（取不到按 bottom level=1）。仓库快照里 `…WithBuffer:offset:` 两条返回 nil（当时的理由：create 里没有 buffer 字段，返回「压在 App 自己的 buffer 上」的对象就是撒谎）；**线上包已实现这两条，实测 `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`**，见下「二次真机实测」 | `RgfxMetalDevice+AccelerationStructure.mm`（新增） |
| 线命令 | `RgfxSerializer::createAccelerationStructure(size, ty)`：分配 `obj_id`、填 `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}`、Post `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）；`size==0` 直接返回空 | `RgfxSerializer.hpp` / `.cpp` |
| 尺寸查询 | `accelerationStructureSizesWithDescriptor:` 按三角形数估：结构 160 B/三角形 + 4096 B 起始页，scratch 224 B/三角形，都按 4 KiB 取整；`heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` 同法，对齐 4096。**这是偏大估计**，为的是宿主照此尺寸分配的 `VK_BUFFER` 一定够用 | `RgfxMetalDevice+Queries.mm` |
| 拒绝表 | `RgfxMetalDevice+Unsupported.mm` 删掉 6 个创建 selector 与 `accelerationStructureSizesWithDescriptor:` 的拒绝，只留 `newIntersectionFunctionTableWithDescriptor:`（2026-12-15 在线上包里复核：这条仍写着 `RGFX_UNSUPPORTED(kRayTracing); return nil;`，第 314 行；表要在管线状态上建，见第八节） | `RgfxMetalDevice+Unsupported.mm` |

**编译验证（在客户机里编，不是只在 Windows 上改文件）：**

- 环境：`hhh@hhhdeiMac`，Darwin 25.6.0 / macOS 26.7.3，`xcrun clang++` 走 `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`。
- `cd /tmp/R5/guest/bundle && make bundle` → 退出码 0，`grep -c "error:"` = 0，产物 `build/reims-graphics.bundle` 2,350,536 字节。
- 新目标文件确实编进去了：`build/obj/x86_64/shell/RgfxAccelerationStructure.o`（20,584 B）、`RgfxMetalDevice+AccelerationStructure.o`（5,616 B）。
- 产物符号：`nm -gU` 有 `_OBJC_CLASS_$_RgfxAccelerationStructure`、`_OBJC_METACLASS_$_RgfxAccelerationStructure`、`__ZN14RgfxSerializer27createAccelerationStructureEyj`；`strings` 里有类名和 5 个 `newAccelerationStructureWithSize…` selector。
- 首轮唯一的报错是 `RgfxAccelerationStructure.mm` 用了 `rgfxLogFirst` 却没 include `RgfxLogOnce.hpp`，补 include 后 0 错误。

**运行时验证（真机，新驱动装进系统加载路径后跑）：**

测试程序 `mtas_create.m`（`MTLCreateSystemDefaultDevice()` → 建结构 → 问尺寸 → 问编码器），第二轮产物（2,355,288 字节，00:48）装到
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
（`/Library/GPUBundles/reims-graphics.bundle` 就指这里），跑出来：

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
退出码=0
```

三条结论：创建真的落地了（客户机这段逻辑在宿主拒绝或状态非 OK 时返回 nil，这里返回的是 `NON_NIL`，说明 CREATE 走完了线、宿主回了 OK）；按 1000 个三角形估出 167,936 / 229,376 字节，与 160 B、224 B 的估计 + 4 KiB 页对齐一致；测试当时编码器 selector 已存在、返回 nil（下面第 2 条讲它后来怎么变成真对象）。

这轮真机跑暴露并修掉的问题（都算实现的一部分）：

1. 尺寸估计原先只读描述符自己的 `triangleCount`，读 `MTLPrimitiveAccelerationStructureDescriptor`（几何放在 `geometryDescriptors` 数组里）时拿到 0，于是 1000 个三角形只报 4096 字节——会欠分配。现在按 `geometryDescriptors` 求和，实例描述符按 `instanceCount` 计（每个实例按一个单位估，偏大）。
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` 当时在驱动里根本没有实现，App 一调就是 `unrecognized selector` 崩溃。先补了这两个 selector（返回 nil），**随后把它们实现成真编码器**：`RgfxAccelerationStructureCommandEncoder`（`RgfxCommandObjects.mm` 1869–2118 行，250 行），实现 `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:`、`copyAccelerationStructure:toAccelerationStructure:`、两个 `refitAccelerationStructure:` 重载（按整次构建实现）、`copyAndCompactAccelerationStructure:toAccelerationStructure:`（按 copy 实现）、`endEncoding`；真机跑出 `ASC_ENCODER: NON_NIL`、`BUILD_STATUS: 4`、`HIT_DISTANCE: 1.000`。**这两条 selector 现在不返回 nil 了，这里原来写「仍 RGFX_UNSUPPORTED」是旧话。**

**还没做的部分：**

| 缺口 | 现状 | 卡在哪 |
| --- | --- | --- |
| 把 BUILD / COPY 搬进命令流 | 客户机仍走控制环立即消息（`RgfxSerializer.cpp` 1110 行 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`，`wire.rs` 无任何 `RGFX_OP_*ACCEL*`）。**2026-12-12 已用宿主侧延迟冲刷补齐语义**：冲刷点挪到该缓冲 `finish_command_buffer` 之后，顶点改读设备侧拷贝，同缓冲 blit→build 由 `-1.000` 变 `1.000` | 语义已等价，只多一次提交；要彻底对齐 Metal 的编码顺序仍需协议层 op 族，属优化项 |
| intersection function table | **2026-12-12 已补**：管线状态的创建入口（计算 1 条 + 渲染 5 条全 stage）、`RgfxIntersectionFunctionTable` 类、opaque triangle 入口、五个渲染 stage 与计算编码器的绑定全部实现，真机探针 `RESULT: PASS`（见「八」） | 只剩自定义 intersector（box/curve）与渲染着色器读可见表槽两条，都在翻译层，见「八」的实测 |
| 堆上创建 AS | 快照里 `RgfxHeap.mm` 5 处拒绝（679/685/692/699/707 行）；**线上包已实现**：`HEAP_SIZE: 4160`、`HEAP_AS_DESCRIPTOR: NON_NIL`、`HEAP_BUILD_STATUS: 4` | 快照未跟上线上包；要么找回线上包对应源码，要么按快照补 CREATE 的堆 id + 偏移 |
| 实例化构建的客户机侧 | 快照里方法体只取 `geometryDescriptors.firstObject` 并要求 `vertexBuffer`，instance 描述符直接 `return`；**线上包已实现**：`TOP_SIZE: 4608`、`TOP_STATUS: 4`、`HIT_DISTANCE: 1.000` | 同「快照落后于二进制」；overlay 里新加的实例分支与线上实现不同，属未验证实验代码 |
| App 自有 buffer 上的 AS | 快照里两个变体返回 nil（`RgfxMetalDevice+AccelerationStructure.mm` 73/79 行）；**线上包已实现**：选择器在、`NON_NIL`、构建后 `HIT 1.000` | 同上 |
| 压缩尺寸回写 | 快照里两个重载 `RGFX_UNSUPPORTED`；**线上包已实现**：`COMPACTED_STATUS: 4`、`COMPACTED_SIZE: 65536` | 同上 |

**为什么现在的编码器能用、但语义仍不是严格的：**

宿主对 CREATE / BUILD / COPY / BUILD_INSTANCES 的处理是**控制环上的立即消息**（`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220，`decode/mod.rs` 5462 行收到即执行），而经典命令缓冲里的 blit / compute 是按 GPU 顺序执行的 op。这条错位 2026-12-12 已经在宿主侧补上了：构建在收到时先挂起（`PendingBuild` / `deferred_builds`），等它后面那条命令缓冲 `finish_command_buffer` 之后才冲刷执行，顶点优先取设备侧拷贝（客人映射被 GPU 写过后不会回写，只有 CPU 自己填的才有非零数据）。同缓冲 blit→build 的 `STREAM_HIT_DISTANCE` 因此从 `-1.000` 变 `1.000`，`stream2` / `stream3` 同步变正，`query` / `inst` 不回退。要严格对齐 Metal 的编码顺序仍需把 BUILD 做成命令流 op（客户机 `RgfxEncoder` append → 宿主 `decode` op 分支），但那已经是优化项而不是缺口。

一句话现状：**创建、绑定、三角形构建、射线查询、实例构建、堆上创建、自有 buffer 创建、压缩尺寸回写、同缓冲 blit→build，在线上驱动包里都通了，真机 `HIT_DISTANCE: 1.000`（含经 TLAS 的实例命中）；相交函数表也在管线态打通（条目、绑定、渲染可见表槽全过，`RESULT: PASS`）；仍然不通的只剩 8.16 那一条架构边界——一次 dispatch 多张表各一套 intersector 参数——外加 device 级 `newIntersectionFunctionTableWithDescriptor:` 仍返回 nil。**（2026-12-15 复核）

### 函数指针与二进制函数

- `functionHandleWithBinaryFunction:` → nil。线上的经典 function handle 命令（0x236）是有的，缺的是 `MTL4BinaryFunction` 这个对象本身：没有编译、没有序列化，handle 无从谈起。

### 动态库：两条真实现，四条拒绝

这条原稿写成「全部 nil、线上没有这一层」，与源码不符，2026-12-12 核对后改成：

| 入口 | 实际 | 依据 |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **真实现**：要求 `MTLLibrary.type == MTLLibraryTypeDynamic`，走 `RgfxDynamicLibrary` + `createDynamicLibrary`，宿主回 OK 才返回对象；非 dynamic 的回 `MTLBinaryArchiveDomain` 5（x86 Mac 上量到的同一句话） | `RgfxMetalDevice+Pipelines.mm:680`；`RgfxSerializer.cpp:1530`；`wire.rs:1478` 的 `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` |
| `newDynamicLibraryWithURL:error:` | **真实现**：读文件里的 `.metallib`，按 x86 Mac 的答案报错（nil URL、读不到文件、AIR slice 缺失、类型不是 dynamic） | 同文件 725 行起 |
| `newDynamicLibrary:computeDescriptor:error:`、`newDynamicLibraryWithDescriptor:error:`、`newDynamicLibraryFromURL:error:`、`newDynamicLibraryWithURL:options:error:` | 仍 nil，`MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

能不能用还取决于宿主：能力位 `RGFX_FEATURE_DYNAMIC_LIBRARIES` 没置时，`setCarriesDynamicLibraries(false)`，前两条也直接回 unsupported（`RgfxMetalDevice.mm:1356`）。所以准确说法是「协议与客人侧都有，宿主报了这个能力才通」。

### 参数布局对象

`newArgumentEncoderWithLayout:`、`newIndirectArgumentEncoderWithLayout:`、`newIndirectArgumentBufferLayoutWithStructType:` → nil。本项目的参数由宿主按描述符布局（`RgfxArgumentEncoder`），从来不走 Apple 的 layout 对象模型，所以在客户机侧造一个 layout 对象没有可以落到线上的语义。

### 资源、稀疏与其它

| 入口 | 返回 | 为什么 |
| --- | --- | --- |
| `newTensorWithDescriptor:error:`（两个重载） | nil + `MTLTensorDomain` / `InternalError` | 线上没有 tensor 命令，宿主也没有后端 |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | 设备不建稀疏堆，placement sparse 没有落点 |
| `newSharedTextureWithHandle:withResourceIndex:` | **12-14 已实现**：转调 `newSharedTextureWithHandle:`，返回真共享纹理 | 原写"nil、不容调用方指定 ID"与源码不符：`RgfxMetalDevice+Resources.mm:354/378`，注释说明"共享 handle 按制造进程给的 id 命名，打开的那个保留该 id，调用方要的 resourceIndex 不强加" |
| `newTextureViewPoolWithDescriptor:error:` | **12-14 已实现**：`RgfxTextureViewPool`（非 nil） | 原写"视图池线上没有"与源码不符：入口 `Unsupported.mm:299`、类 `@implementation` 1440 行；内部是 `resourceViewCount` 个槽的数组，`setTextureView:atIndex:` 真建视图（`newTextureViewWithPixelFormat:` 等）、`rgfxStore:atIndex:` 把视图注册进参数表解析用的名字表并回 `gpuResourceID` |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | 线上没有对应概念 |
| `newRenderPipelineStateWithTileDescriptor:…`（同步与异步两个） | 带错误回调 | 线上没有 tile 管线创建，tile 渲染只在 render pass 上部分可用 |
| `newLogStateWithDescriptor:error:` | 错误 `MTLLogStateErrorDomain` / `Invalid` | 着色器日志状态线上与宿主运行时都没有 |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | Metal 4 的 ML 编码器：线上 `MACHINE_LEARNING` 相关命令数为 0 |
| `MTL4Queue` 的 `signalDrawable:` / `waitForDrawable:` | 记 unsupported | 呈现仍走经典 drawable，Metal 4 队列没有映示语义 |
| `MTL4Queue` 的 `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | 记 unsupported | 稀疏页映射没有线上命令 |

## 三、接受但降级，以及两处原先被误标成 no-op 的实现

这三条不报错，但确实少做了一部分，调用方容易以为全生效：

| 入口 | 实际 |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **12-14 起不再丢 stride**：既记地址也把 stride 记进 `_bufferStrides` 字典，渲染编码器消费槽位时真发 `setVertexBuffer:offset:attributeStride:atIndex:`（`RgfxMetalDevice+Unsupported.mm:987–995` 记、`:1364` 用）。原写"stride 丢弃"是 12-08 快照的行为 |
| `renderCommandEncoderWithDescriptor:options:` | 编码器真建（转给无 options 的那个），options 丢弃：Metal 4 的并行/挂起分割在经典线上不存在（`Unsupported.mm:550`） |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`、`MTL4Queue` 的 add/remove residency | 客人侧**真跟踪**：`RgfxResidencySet` 类实现了（`RgfxResidencySet.mm:57`），`RGFX_RESIDENCY_SETS_ON_X86 = 1`（`RgfxResidencySet.h:62`），按 NSCountedSet 记使用次数、按提交顺序记 allocations、提交时命名 IOSurface；线上不发驻留命令，是因为宿主本来就让这些分配从创建到释放一直常驻，语义已经成立 |

**两处原稿写错、已纠正的实现（不是 no-op）：**

- `setImageblockWidth:height:` 三个类里行为不同（12-14 复核后重写，此前这段把三个混成一个）：**经典 `RgfxComputeCommandEncoder` 真编码**（`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → 宿主 `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`，`rt_platform/compute.rs:363`）；**ICB 的 `RgfxIndirectComputeCommand` 也真编码**（`RgfxIndirectCommandBuffer.mm:1120`）；**`RgfxMTL4ComputeEncoder` 仍是空实现**（`RgfxMetalDevice+Unsupported.mm:1152` 是 `(void)width; (void)height;`）。所以第一节表格里那句"MTL4 编码器空操作"是对的，原稿把它当成错的是原稿自己判断错了。
- `MTL4CommandBuffer` 的 `pushDebugGroup:` / `popDebugGroup`：透传给经典 buffer，本来就是真生效（原稿也这么写，保留）。

如果哪天发现某个 App 在 Metal 4 下行为怪异，先查这张表：它可能就是走了"接受但降级"的路径。

## 四、为什么这些做不了：五条根因

1. **线上没有对应的包。** 计数器、ML、drawable、tensor、管线集合、视图池——在 `wire.rs` 里搜命令名，一个都搜不到。加一条 op 不是写一行代码，要同时改客户机编码器、宿主解码、Vulkan 后端、以及那份 C 头文件。
2. **宿主侧没有对应后端。** 就算把包编出来，宿主也得有东西执行：tile 管线、稀疏堆、ML 推理都没有现成实现。
3. **Metal 4 的部分语义长在 Apple 的私有对象上。** `MTL4Compiler`、`MTL4Archive`、`MTL4BinaryFunction`、layout 对象——这些对象的行为定义在 Apple 的驱动里，bundle 只能造等价物；而等价物要么需要新的线上命令，要么根本不知道 Apple 的二进制格式。
4. **和经典线协议结构性冲突。** Metal 4 是"按表绑定、按线程调度、按队列提交"，经典线是"逐槽绑定、按组调度、单个队列"。能对上的我们已经都对上了（表→逐槽、线程→组、commit→经典 commit）；对不上的（间接 threads-per-grid、并行 render 编码器选项）只能不编码，而不是假装实现。
5. **有的只差最后一环。** 光线追踪属于这一类，而且 2026-12-12 连推进两环：宿主 Vulkan 后端（`rt_platform/acceleration.rs`，67,447 字节）、四条线命令、宿主解码、客户机绑定、客户机 `MTLAccelerationStructure` 对象类与 4 个创建入口、**以及构建编码器（`RgfxAccelerationStructureCommandEncoder`，真发 BUILD/COPY，真机 `HIT_DISTANCE: 1.000`）都已完成**；连实例构建、堆上创建、压缩尺寸回写也在线上包里通了（见下「二次真机实测」）。剩下的环只有一条——相交函数表——外加把 BUILD 从控制环立即消息改成命令流 op 这个优化项。

## 五、要继续往下做，各自缺什么

| 想补的能力 | 要动的地方 | 难点 |
| --- | --- | --- |
| Metal 4 光线追踪 | 构建编码器已经能用，线上包里实例构建、堆上创建、自有 buffer 创建、压缩尺寸回写也都通了。只剩两件：① 把 BUILD / COPY 从控制环立即消息改成命令流 op（客户机 `RgfxEncoder` append、宿主 `decode` 的 op 分支）；② 相交函数表（要 host 侧先有可调用的表与 SBT 映射） | 时序：同缓冲里填顶点的 blit 必须先于 build 执行，所以最终得走命令流而不是收到即执行（现在靠宿主延迟冲刷等价实现）；相交表要等 binary function / function handle 那条链补完 |
| Metal 4 编译器 / 管线集合 | 新 op：管线描述符 → 二进制；以及集合序列化 | 等于在宿主侧再开一条编译链路，和现有经典管线编译要么合并要么并置 |
| 计数器 / 时间戳（`MTL4CounterHeap`） | 新增 GPU 时间戳查询 op + 宿主 `vkCmdWriteTimestamp` 路径 | 时间域换算、resolve 的 buffer 布局 |
| ML 编码器 | 一整族新 op 和后端 | 目前完全是空白，没有可复用的基础 |
| 稀疏 / placement sparse | 宿主稀疏堆 + 页映射命令 | QEMU 设备的显存模型要能表达"未映射页" |
| Metal 4 队列的 drawable | present 语义的 op | 与经典 drawable 的呈现路径要统一，否则两套时序 |

## 六、怎么自己复核

```sh
# 这些类真在文件里（overlay 的 12-08 快照给 6 条；线上包 ~/r/guest/bundle/src 给 8 条，多出编译器两件）
grep -c '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 这些入口是拒绝
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 线上到底有没有某类命令
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# 光线追踪：客户机对象类与创建入口在不在（在=已实现）
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# 光线追踪：构建编码器是真对象（不是拒绝）
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# 光线追踪：还有哪些点真拒着（这些才是缺口）；RgfxHeap.mm 只在线上包里有，overlay 里没有这个文件
grep -n 'RGFX_UNSUPPORTED' ~/r/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' ~/r/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

搜不到，就是那条能力在线上确实不存在；搜得到却还是被拒，就是"没写完"，第五节的表会告诉你缺在哪一层。

## 光追桩的实现实况（2026-12-12 更新）

以下结论均来自本机 macOS 客户机真机运行，不是编译通过推断。

### 已实现并有运行证据

| 项目 | 状态 | 证据 |
|---|---|---|
| `newAccelerationStructureWithSize:` 等 4 个创建入口 | 真对象 | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | 真编码器对象（此前返回 nil） | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | 真发 `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4`（Completed） |
| 宿主 `build_triangles` 顶点来源 | 客户机 Shared 缓冲无对应 Vulkan 缓冲，改由 CPU 字节直写 | `HIT_DISTANCE: 1.000` |
| compute 内核经 `acceleration_structure<>` 射线查询 | 真命中 | `TRACE_STATUS: 4`、`HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | 真发 COPY 消息（wire `0x221`） | 走通 |
| `refit` / `copyAndCompact` | 按整构建 / 转 copy | 语义等价，非最优 |

命中判据：射线 origin=(0.2,0.2,1.0)、方向 (0,0,-1)，三角形 (0,0,0)-(1,0,0)-(0,1,0)，几何距离恰为 1.0，实测 `1.000`。

### 未实现，及原因

| 项目 | 原因 |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **2026-12-12 已补**：占用的是可见表那套词表（`FUNCTION_TABLE_CREATE` 的 `_pad` 置 1 作 kind），opaque triangle 项写保留字，绑定复用 `FUNCTION_TABLE_SET`。device 级入口仍 nil（它没有管线状态，填不了句柄），管线级 6 条全通 |
| ~~同一命令缓冲里「先 blit 写顶点、再构建」~~ | **2026-12-12 已修**：构建改为延迟到该缓冲提交之后执行、顶点改读设备侧拷贝，`mtas_stream` / `stream2` / `stream3` 全部 `1.000`。见下节 |

### 2026-12-12 二次真机实测：四条「缺口」其实已实现

上一版把堆上创建、自有 buffer 创建、实例构建、压缩尺寸回写全列成缺口，是照源码快照下的结论。用线上实际安装的驱动包（2,477,744 B，`Contents/MacOS/reims-graphics`）在客户机重跑，四条都通：

| 项目 | 实测输出 | 结论 |
|---|---|---|
| 实例（顶层）构建与遍历 | `TOP_SIZE: 4608`、`TOP_STATUS: 4`、`HIT_DISTANCE: 1.000`、`INSTANCE_PROVEN` | 真实现：TLAS 建得起来，射线经 `intersector<triangle_data, instancing>` 命中实例内三角形，距离恰为 1.0 |
| App 自有 buffer 上创建（`newAccelerationStructureWithBuffer:offset:`） | 选择器存在；返回 `NON_NIL`；构建 `OVER_BUFFER_BUILD_STATUS: 4`；`OVER_BUFFER_HIT: 1.000` | 真实现：结构确实压在 App 的 buffer 上，且能构建、能命中 |
| 压缩尺寸回写（`writeCompactedAccelerationStructureSize:toBuffer:offset:`） | `COMPACTED_STATUS: 4`、`COMPACTED_SIZE: 65536` | 真实现：建完结构后把尺寸写进目标 buffer，写入值为结构占用的页大小 |
| 堆上创建（`MTLHeap newAccelerationStructureWithDescriptor:`） | `HEAP_SIZE_SELECTOR: YES`、`HEAP_SIZE: 4160`、`HEAP_AS_DESCRIPTOR: NON_NIL`、`HEAP_BUILD_STATUS: 4` | 真实现：堆能报尺寸、能从堆取结构、能构建 |

复现命令（客户机，测试源码见各条括号）：

```sh
# 实例：mtas_inst.m（BLAS 三角形 + 1 个实例的 TLAS + 实例遍历）
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# 自有 buffer / 压缩尺寸：mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# 自有 buffer 构建后命中：mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# 堆：mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### 原缺口：同缓冲里先 blit 再构建（2026-12-12 已修）

原判断是「构建走控制环立即消息，同一命令缓冲里先 blit 再构建的次序靠不住」。实测确认次序就是根因，**不是顶点字节来源问题**：宿主侧 A/B（`REIMS_BUILD_NO_CPU_BYTES`，构建完全不碰客户机 CPU 映射）结论不变，三角形回归也没坏。

真正的链条是两条一起错：

- **执行位置太早**：BUILD 是控制环消息，宿主收到就自己 submit 一个一次性命令缓冲并等 fence；而写顶点的 blit 还在客户机的命令缓冲里，要等 `commit` 才提交。构建永远跑在 blit 之前，结构里没有东西。
- **顶点读错地方**：客人那条缓冲的 CPU 映射**永远不会被 GPU 侧写回**，所以无论构建跑多晚，映射里都是缓冲区初始的全零；而设备侧那份拷贝在构建跑得够晚时是对的。

改法（`graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs`）：

1. 延迟构建的冲刷点从「下一个命令缓冲**开始前**」挪到「该缓冲 `finish_command_buffer` **之后**」，也就是这条缓冲已经提交进队列之后。构建的拷贝因此读得到前面缓冲里 blit 写下的字节。
2. 构建输入优先用设备侧拷贝；只有客人映射里确实有数据（CPU 自己填的，非全零）时才走 CPU 字节直填。这样「CPU 填顶点」和「GPU 通过 blit 填顶点」两条路径都对，实例路径也不回退。
3. 拷贝后屏障的 `dst_access_mask` 补 `SHADER_READ`（规范要求构建输入缓冲与 `ACCELERATION_STRUCTURE_BUILD` + `SHADER_READ` 同步）；CPU 直填那条补 `HOST → ACCELERATION_STRUCTURE_BUILD` 的 `HOST_WRITE` 屏障。

修后真机实测（同一台 exe，2026-12-12）：

| 探针 | 修前 | 修后 |
| --- | --- | --- |
| `mtas_stream`（同缓冲 blit→build） | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2`（blit 单独提交再构建） | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3`（多插一个空缓冲） | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4`（CPU 顶点 + 延迟构建） | `1.000` | `1.000` |
| `mtas_stream5`（CPU 顶点 + 无关缓冲 blit） | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | 均不回退 |

宿主日志同步印证：修前 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`（全是零），修后 `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`（正是那条三角形）。

还剩的相关缺口只有相交函数表。构建仍以延迟冲刷实现，不是客户机命令流里的 op；语义已等价，性能上多一次提交，将来若把 BUILD 做进命令流，这两处延迟逻辑就可以删掉。

### 注意：源码快照落后于二进制

仓库 `overlay/guest` 里的客户机源码是 12-08 快照：实例分支、堆、自有 buffer、压缩尺寸这些在快照里确实没有（所以上一版把它们记成缺口）。用这份快照重编驱动包（`make -j6 bundle`）后实测反而退化：`HIT_DISTANCE: -1.000`，三角形都打不中；装回原包立刻恢复 `1.000`。因此：

- 线上能力以**二进制包**为准，文档按实测写；
- 快照里新加的实例分支（`RgfxSerializer::buildAccelerationStructureInstances` + 编码器分支）属于**未验证的实验代码**，与线上包实现不同，不能当成已验证能力；
- 要彻底消除这个不一致，需要把线上包对应的客户机源码找回并入 overlay，而不是在旧快照上叠补丁。

## 七、桩审计（2026-12-12）：逐个桩对一遍"到底通没通"

方法：把 `overlay/guest/bundle/src/*.mm` 里所有 `RGFX_UNSUPPORTED` / `return nil;` 抓出来（约 270 处），按拒绝消息聚成 48 类，再逐类对宿主 `wire.rs` 的命令、`decode/` 的分支、`reims-vgpu-vulkan` 的后端实现，以及真机探针。结论分四种，不是两种：

| 类别 | 例子 | 判断 |
| --- | --- | --- |
| ① 真没有 | tensor、Metal 4 counter heap、ML 编码器、sparse/placement sparse、GPU 侧 loop/conditional、tile 管线、管线集合、动态库的四条、depth bounds 与 color attachment mapping（线上连 op 都没有） | 线上确实零命令，宿主也无后端。桩是对的 |
| ② 已经通了，只是客人侧某个入口仍拒 | 可见函数表：宿主 `RGFX_FEATURE_FUNCTION_POINTERS` 置位（真机 `SUPPORTS_FNPTR: 1`），`FUNCTION_HANDLE_CREATE`(0x236) / `FUNCTION_TABLE_CREATE`(0x237) / `FUNCTION_TABLE_SET`(0x238) 三条命令 + 宿主 `decode::function_table` + Vulkan `RtFunctionTable` 全在；客人侧计算管线的 `+tableOfPipeline:`（`RgfxFunctionTable.mm`）也能建表 | 不是"宿主没有"。**渲染阶段那批 setter 现在也不拒了**：`RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` 五条全部转调 `newVisibleFunctionTableWithDescriptor:stage:`（1559 行），真按本管线 + stage 建表（8.1 落地）。这一行原来写"渲染阶段那批 setter 还拒"是 12-08 的旧话 |
| ③ 快照落后于线上包 | 实例构建、堆上创建、自有 buffer 创建、压缩尺寸回写、相交函数表以外的 AS 入口 | 线上包实测全通（见「二次真机实测」）；仓库快照里还是桩 |
| ④ 条件桩，不是缺口 | `residency sets` 10 处全在 `#if RgfxMakesResidencySets` 里、`kNoMeshes` 27 处是"这条编码器没有 mesh 管线"的守卫、`function pointers, where the host makes none` 由 `supportsFunctionPointers` 决定 | 平台分支/前置检查，别当成未实现去补 |

审计里发现并已修掉的一处**假缺口**：客人 `supportsRaytracing` 一直回答 NO——宿主 `rt_platform/answers.rs` 里把它写死成 `Some(false)`，而加速结构早就通了。真机实测（修前）：

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- 假缺口：结构能建、能命中，能力位却说没有
DEVICE_INTERSECTION: NIL      <- device 级入口仍 nil（Metal 的表由管线状态建），管线级已通
```

device 级的 `newIntersectionFunctionTableWithDescriptor:` 保持 nil：它没有管线状态，也就没有该 stage 的句柄可填，和 device 级可见表入口同一条理由。真正的建表入口是管线状态上的那几条，2026-12-12 全部打通，见文末「八、相交函数表与渲染可见表」。

改法是两处，少改一处都不生效：

1. `rt_platform/answers.rs`：`Facts` 加 `raytracing`，取值是 rt 的 device 创建后 `VK_KHR_acceleration_structure` 是否真启用（`device.extensions()` 里有它才算），`identity` 的 `supports_raytracing` 从写死的 `Some(false)` 改成跟着它走，并补单测。
2. `graphics/device_info.rs` 的 `lane()`：那里原来把 `supports_raytracing`（连同 `supportsRaytracingFromRender`、`primitiveMotionBlur` 等）**再强制改回 `Some(false)`**，是旧实验阶段的保守写法。第一位改完仍不生效就是因为这里——修前宿主日志能打出一真一假两条：

```
REIMS_RT: acceleration_structure_enabled true        <- 平台算对了
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- 第 13 位（supportsRaytracing）又被 lane() 砸成 0
```

从强制 false 名单里摘掉 `supports_raytracing` 之后：

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- 第 13 位 1、第 14 位（函数指针）1
客人探针: SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender` 仍留 false：片元里发射线还没实测过，等有探针再翻（**已翻：2026-12-13 片元探针 `fragrt.m` PASS 后改 `true`，见 8.12**）。回归：`mtas_stream` / `mtas_query` / `mtas_inst` 修后仍是 `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN`，没有回退。这条比补桩更要紧：App 普遍先问 `supportsRaytracing`，答 NO 就直接走光栅路径，后面的光追实现根本轮不到。

函数指针那条也要说清：`newVisibleFunctionTableWithDescriptor:` 在 **device** 上返回 nil 是照 Metal 自己的弃用入口来的（表由管线建），不是宿主缺口；真正能建表的是 `MTLComputePipelineState` 的那条，而它已经实现。

真机上相交函数表已经补齐（2026-12-12，见文末「八」）：管线状态的创建入口、词表、opaque triangle 入口、五个渲染 stage 与计算编码器的绑定全在，真机探针 `RESULT: PASS`。仍然做不到的是箱体/曲线用的自定义 intersector（`setFunction` 只能填三角形可接受词，翻译层对 box/curve 相交仍 `not_implemented`），以及渲染着色器里**读**可见函数表那个槽（翻译层报 `DrawInput { cause: Slot }`）。两条边界都在「八」里写清了实测证据。


## 八、相交函数表与渲染可见表：补齐后的实测（2026-12-12）

前面各节把「相交函数表」记成剩下的真缺口，这一节是补齐之后的实况。结论先说：**相交函数表的对象、词表、opaque triangle 入口、五个渲染 stage 与计算编码器的绑定全部打通，真机探针 PASS**；渲染阶段的可见表也能建、能填句柄、能绑、能提交。**本节开头原先写的「仍然做不到的只有两条：自定义 intersector（box/curve）和渲染着色器读可见表槽」也已作废**——box intersector 在 8.9、曲线 intersector 在 8.13、渲染着色器读可见表槽在 8.15 各自收口并跑了真机探针；现在真正剩下的只有 8.16 那一条（一次 dispatch 多张表各一套 intersector 参数），外加 device 级 `newIntersectionFunctionTableWithDescriptor:` 仍返回 nil（App 需走管线状态的创建入口）。

### 8.1 改了什么

客人侧（线上包源码 `~/r/guest/bundle/src`）：

| 文件 | 改动 |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | 新增 `RgfxIntersectionFunctionTable`（实现 `MTLIntersectionFunctionTable`）：`+tableOfPipeline:stage:count:device:serializer:`、`setFunction:atIndex:`、`setFunctions:withRange:`、`setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` 与其 range 形式；`gpuResourceID` / `allocatedSize` / `resourceOptions` 由 create 应答填。`setBuffer:offset:atIndex:` 与 `setBuffers:` 只记一次日志不外传（宿主没有相交函数参数） |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable`（同一条 `FUNCTION_TABLE_CREATE`，`_pad` 置 1 作 kind）、`setFunctionTableEntriesOpaque`（条目 id 写 `0xFFFF…FFFF`，即「没有句柄的那个 id」） |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:` 由 `RGFX_UNSUPPORTED("ray tracing")` 改成真建表（stage 0） |
| `RgfxRenderPipelineState.mm` | 5 个 `newXxxIntersectionFunctionTableWithDescriptor:` 与 `newIntersectionFunctionTableWithDescriptor:stage:` 由转调 device / 返回 nil 改成按本管线 + 对应 stage 建表；5 个 `xxxFunctionHandleWithFunction:` 由空实现改成转调 `functionHandleWithFunction:stage:`；5 个 `newVisibleFunctionTableFromXxxStageWithDescriptor:` 由转调 device（device 恒 nil）改成转调本管线的 stage 版 |
| `RgfxCommandObjects.mm` | 计算编码器 2 条 + 渲染 5 个 stage 各 2 条（单个与 range）`setIntersectionFunctionTable(s)` 由空实现改成真发 `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)`：相交表与可见表的词与绑定语义完全相同 |

宿主侧：

| 文件 | 改动 |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | 新增 `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX`，注释写清它是 opaque triangle 条目、不是句柄 |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set` 由「一条消息一次 `set_functions`」改成按同 kind 的 run 拆分：句柄 run 走 `set_functions`，opaque run 走 `set_opaque_triangles`，range 逐段推进 |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | trait 加 `set_opaque_triangles(range)`，文档写清「保留字、三角形候选按原样接受」 |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | 实现：`range.location` 越过 32 位按 `u32::MAX` 计，越界是 rt 的拒绝并计数（`RtRefusal`） |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | Fake 实现：条目从 `set` 移到 `opaque` 集合，越界不设 |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `VisibleFunctionTable` 加 `set_opaque_triangle(index)` 与 `set_opaque_triangles(first, count)`，写 `FunctionHandle::RESERVED_WORD`（与 `bind/table.rs` 的词布局一致） |

### 8.2 真机探针（线上包，exe 256,009,216 字节）

相交函数表（`mtas_itable`，计算管线 1 张 + 渲染 fragment stage 1 张，各 4 项，填 opaque 与 nil，绑到 buffer 0 后画一个三角形）：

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

渲染阶段可见表（`mtas_vftbind`：`functionHandleWithFunction:stage:` 拿句柄 → 建 fragment 可见表 → `setFunction:atIndex:` → 绑 buffer 0 → 画三角形）：

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 当时仍然做不到的两条，及其证据（第 2 条已在 8.15 修掉）

1. **自定义 intersector（box/curve）**。相交表的词能写、能绑，但翻译层对 box/curve 的相交仍是 `Unsupported::not_implemented(Feature::IntersectionFunctionTable)`（`vendor/metal2vulkan/.../lower/raytracing/mod.rs` 的 `intersection_candidates` 与 `select_table`）：只有「每个读者都是 intersect 调用、且只读这一张表」这一种形状被接受。所以现在能表达的是 Metal 契约里「三角形候选按原样接受」这一半，box/curve 的自定义 intersector 要等后端把该 feature 做出来。
2. **渲染着色器读可见表那个槽**。建表、句柄、绑定、提交都通了（上一节 PASS），但把表真当输入读的片元着色器，管线会被翻译层拒：

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

同一条探针把着色器里的表参数去掉、只保留绑定，则 `RENDER_PIPELINE: OK`、`COMMIT: COMPLETED`。所以边界很明确：**渲染阶段的表对象与绑定已经实现，读表还卡在翻译层的渲染输入槽**。

*（2026-12-14 复核：这条**已经修了**，见 8.15 —— 运行时建渲染输入时不再只接受 `kind == BufferKind::Buffer` 的普通 buffer，三种 BufferKind 都按只读 buffer 进描述符。上面这一段和报错原文保留作历史，别再照它判断"渲染读表做不到"。）*

相交函数参数（`setBuffer:offset:atIndex:`）客人侧只记一次日志、不外传：宿主没有相交函数参数这条通道，传过去也会被拒，写清楚比假装支持好。

### 8.4 自定义 intersector 的 AIR 前端（2026-12-12 晚，已提交 `71a19d3`）

改之前，带相交函数的 MSL 连 AIR 都进不来：`metal2vulkan-air` 的解码在元数据第一步就撞墙，因为 `air.intersection` 不在 `abi/module.rs` 的已知键表里。

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

现在这条通了：`air.intersection` 认成 `Named::Intersection`，逐条读出函数、候选类型（按 `air.bounding_box` / `air.triangle` / `air.curve` 标签判定）和参数个数，压进 `AirAbi::intersection_functions`，并按符号名注册成库函数条目（`EntrySource::Intersection` 走 `FunctionSource::Visible`）。拿真机 AIR 复核：

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5` 正好是 `origin / direction / min_distance / max_distance / primitive_id`，与 WWDC20 展开式一致，无额外绑定缓冲。相交函数现在也带名字（解码时从符号取），入口 `Entry` 里多了一个 `intersector: 表项字 → 函数`，派发实现时直接用它，不用再到 lowering 里另建一张表。

**这条只到「能解码、能注册」，还不会命中。** 运行时派发一行未写，行为与 8.3 完全一致，所以文档口径不变。要真跑通还得三件事：

1. `lower/raytracing/emit.rs` 的 `traverse()` 里 AABB 候选（类型 1）现在直接跳过，要改成取候选盒、调相交函数、接受则发 `OpRayQueryGenerateIntersectionKHR(t)`；
2. 相交函数的调用得在 canon 层合成——`intersect()` 是 intrinsic，AIR 里没有对表项的那次间接调用，`devirt` 那条「改写间接调用」的路子对它是空的；`link.rs` 的 `Candidate { word, def }` 与 `LinkedName.handle` 已经备好了「表项字 → 已导入函数」，缺的是造块、造调用、造返回值选择；
3. 相交函数读额外缓冲（`setBuffer:offset:atIndex:`）客人侧还没外传，宿主也没有这条通道。

这就是现在这条缺口的准确形状：**不是「AIR 前端完全没有相交函数」，而是「前端有了，派发没有」**。AIR 的来源也记一笔：客户机没有 `metal` 命令行编译器，`MTLBinaryArchive` 序列化只出 102 B 空档，能用的是同层私有 SPI `-bitcodeData`（探针两行：声明 protocol，然后 `[(id<SPIProbe>)fn bitcodeData]`）。

### 8.5 相交函数签名已解码、派发剩余范围收窄（2026-12-12 深夜，已提交 `6ebc59b`）

派发要调相交函数，先得知道它的签名。Apple 的包围盒签名是固定的五项、顺序固定，结果是一个带 `accept_intersection` 与 `distance` 的结构体。现在这些不再是「文档里这么说」，而是代码里能取到的数据：`abi::IntersectionFunction::layout()` 按 kind 与参数个数给出 `Vec<IntersectionParam>`（`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`）与 `IntersectionResult { accept, distance }`，三角形、曲线、以及参数个数不足五个的一律返回 `None`（这种就继续拒绝，不能拿错参数去调）。真机复核 `box_isect.air` 打印为 `params=5`、`layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`，3 个单测通过。

顺带把上一版文档里的一句话纠正掉：**SPIR-V 侧其实有「编第二个函数」的通道**，不是没有。`spirv/builder/module.rs:984` 的 `kept_routine(ret)` 就是给「由 lowering 定义一次、多处调用」的函数用的（现在已被 texel/采样 emulation 用着），`function.rs:339` 的 `param(ty)` 能加参数，`ops/memory.rs:191` 的 `call(func, args)` 能发 `OpFunctionCall`。所以「同模块里有一个带五参、返回 `{accept, distance}` 的函数，从 `traverse` 里调它」这条路 builder 层面是通的。

真正剩下的只有一件，范围比原来窄：**把相交函数自己的 AIR body 编成那个 routine**。现在 `lower/emit.rs:1645` 的 `emit_module` 只取 `e.module.func(e.func)`（入口那一个 body），`EmitCx::for_new_function`（`emit.rs:288`）是「同一个 body 的包装函数、同 entry 同 plan」，换不到另一个 AIR 函数体；`Entry`（`canon/mod.rs:234`）也是整套 canonicalization（`ep`、`cfg`、`dom`、`structs`…）为一个入口函数产出的，没有第二份。于是派发落地的最小切口是：**让 canon 能为一个非入口函数产出可 lower 的单元**，再由 lowering 用 `kept_routine` 把它编出来，最后接 `traverse` 的 AABB 分支与 `GenerateIntersection`。这一段仍然是核心层改动，不是几行能对的，但边界已经清楚，不再是「不知道能不能做」。

### 8.6 签名改成从 AIR 真读、`Stage::Intersection` 打通（2026-12-12）

8.5 那句「`layout()` 按 kind 与参数个数给出五项」是**推断**：参数个数对、kind 对、顺序按 Apple 文档假定。现在改成**真读**：五个参数 id 与结果字段都在 `!air.intersection` 节点的子列表里（结果那一列表在前：`air.accept_intersection`、`air.distance`；参数那一列表在后：`air.origin`、`air.direction`、`air.min_distance`、`air.max_distance`、`air.primitive_id`，每项还带 `air.arg_type_name`、`air.arg_name`、`air.arg_unused`）。它们**不在**函数参数属性上——先按参数属性读，实测 `attrs=[]`，所以上一版的假定其实没有数据撑着。

改法：`abi/module.rs` 的 `intersection_signature()` 走这个节点，把 `params_roles` 与 `result` 记进 `IntersectionFunction`；`layout()` 只在「前五个 id 恰好是 Apple 的五个、且顺序一致」时返回 `Some`，重排、缺项、无标签一律 `None`（继续拒绝，不拿错参数调）。实测 `box_isect.air` 打出 `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`，新增 3 个单测（重排拒绝、无标签拒绝、四参拒绝）逐条覆盖。

同时把 `Stage::Intersection` 真的加进 ABI：`metal2vulkan-air` 侧 `stage_bit`（不属于任何 stage 位，返回 0）与 `max_total_threads`（`None`）两处补贴，`metal2vulkan` 侧 5 处（反射拒绝、`Payload` 槽拒绝、`library::FunctionStage::Intersection`（这个变体本来就有，TYPE 6）、`memory::static_root::stage_of` 改成返回 `Result` 由调用方拒绝、`stage_io::plan` 的 stage 缺省块空实现）。编译 `EXIT=0`，全量 617 passed / 1 failed（唯一失败仍是缺 `metal2vulkan-validation/.../engine` fixtures 目录那个老用例，与本次改动无关）。

**这一步不改变运行时行为**：相交函数仍然在 `lower/raytracing/mod.rs:1265` 被整块拒绝（`Feature::IntersectionFunctionTable`），一行假通都没有。它只是把「参数从哪来、结果是什么、能不能当可编单元」从猜测变成实测数据。



### 8.7 派发的底座：相交函数现在是「同模块里的第二个可编函数」（2026-12-12）

8.5/8.6 留下的那句话是「`emit_module` 只编入口那一个 body」。现在这条拆掉了，分三步：

1. **canon 侧**：`Entry::function_entry(func, ep)`（`canon/mod.rs:337` 附近）用同一个模块、同一份 structs/samplers/facts，只为 `func` 自己的 body 重算 `cfg`/`dom`，返回一份可作为独立单元 lower 的 `Entry` 视图。它**不碰**「一个模块恰好一个定义函数」的旧不变式——那是对 `Entry` 构造的约束，不是对视图的约束。
2. **select 侧**：`Plan` 多一个 `intersector: Option<Intersector>`（`intersector = def + 相交 EntryPoint + 自己那份 Plan`）。`select()` 在入口计划算完后，对 `e.intersector` 指向的函数递归跑一次 `select`，把第二份 `Plan` 装进 `Box`。递归不会自打转：`function_entry` 把视图的 `intersector` 清成 `None`。
3. **emit 侧**：`emit_module` 在 `declare()` 之后、入口函数之前，用 `emit_intersection_function()` 把第二份 body 结构化成 SPIR-V 函数并 `finish()`，拿到的 `FuncId` 存进 `EmitCx::intersector`，入口的 `traverse` 以后就从这里取被调函数。顺序是先编被调者再编调用者，绕开 builder 的 `UnfinishedFunction` 限制；`declare()` 是模块级声明（类型、全局、共享例程），两份函数共用一份，不重复声明。

现状：`mtv-check.sh` EXIT=0，全量 air 测试 617 passed / 1 failed（唯一失败仍是缺 validation fixtures 那个老用例）。**运行时行为仍然一条没变**：`lower/raytracing/mod.rs:1265` 照旧整块拒绝，`traverse` 的 AABB 分支照旧不 commit，所以合并进来也不会多出一个「看起来支持」的假象。

剩下三件，边界都很具体：

1. **相交函数的签名发射**。入口的 `OpFunctionParameter` 现在只按绑定（buffer/texture/AS）发；相交函数的五项是**值参数**（`vec3 origin`、`vec3 direction`、`float min_distance`、`float max_distance`、`uint primitive_id`），返回 `{ bool accept, float distance }`。`ParamRole::IntersectionArgument(_)` 在 lowering 里只挂了 `LowerFamily::RayTracing`，没有「发成函数参数」这条实现，得补。
2. **候选处的调用**。`traverse()` 的 AABB 分支要取 `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)` 当 `primitive_id`，用查询自己的 `origin/direction/tmin/tmax` 调 `EmitCx::intersector`，`accept` 为真时发 `OpRayQueryGenerateIntersectionKHR(distance)`，再 `Proceed`。
3. **撤拒绝**。`lower/raytracing/mod.rs:1265` 那处 `refuse(Feature::IntersectionFunctionTable)` 改成「有 `plan.intersector` 就放行」。

补一条查证结论，免得再走回头路：**AABB 候选的 primitive id 是能拿的**。`SPV_KHR_ray_query` 对 `OpRayQueryGetIntersectionPrimitiveIndexKHR` 的规定只有一条限制——`ProceedKHR` 没返回 true 时未定义；不像 `GetIntersectionBarycentricsKHR` / `FrontFaceKHR` 那样额外要求候选类型必须是 Triangle。所以「包围盒 intersector 的 `primitive_id` 从 `Candidate` 取」在 Vulkan 侧是合法的，这条路可行，不用改成「只能内联进自家遍历」。

### 8.8 剩下三件全做完：签名、候选处调用、撤拒绝（2026-12-12）

8.7 列的三件事在同一天全落了地，一件一件对上：

1. **签名发射**（`lower/emit.rs` 的 `emit_intersection_function`）。相交函数不再用 `mb.function(void)` 发，改成真签名：`vec3 origin`、`vec3 direction`、`float min_distance`、`float max_distance`、`uint primitive_id` 五个 `OpFunctionParameter`，返回 `{ bool accept, float distance }` 的 `OpTypeStruct`。参数按 AIR 的 `Value::Arg(0..4)` 顺序 `hold` 进 `EmitCx`，函数体读的就是这五个值，与调用点传的五个操作数一一对应。
2. **候选处的调用**（`lower/raytracing/emit.rs` 的 `traverse`）。循环里三角形 commit 之后新增一段：候选类型是包围盒（`OpRayQueryGetIntersectionTypeKHR` == 1）时，取 `OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)` 当 `primitive_id`，用查询自己的 `origin/direction/tmin/tmax` 调相交函数，`composite_extract` 拿 `accept` 与 `distance`，`accept` 为真发 `OpRayQueryGenerateIntersectionKHR(distance)`，然后照旧 `Proceed` 下一轮。
3. **撤拒绝**（`lower/raytracing/mod.rs`）。表参数的守卫从「有相交候选就整块拒绝」改成「计划里有可调相交函数（`cx.entry.intersector.is_some()`）或有非候选表就放行」，仍持表却无可调函数才拒绝。

另加一条**调用门**，避免「表里绑的是别的函数却调自家 intersector」：`Intersector` 多带一个 `word`（表项选中它用的 `FunctionHandle` 字），经 `EmitCx::intersector_word` 带到发射侧；包围盒分支先按候选的 `InstanceShaderBindingTableRecordOffset` 读表项字，**只有等于这个 `word` 才调**。空表、未绑表、空项、opaque triangle 的保留字（1）、别的函数的字，一律不调，候选照三角形规则走。于是「调不调」由运行时的表内容决定，不是编译期假装。

新增的 SPIR-V 面：`RayQueryInst::Generate { query, t }`（`OpRayQueryGenerateIntersectionKHR` = 4475）、`builder::ops::ray::ray_query_generate`、序列化的值列表与 `Write::Pointer` 分支；`spv.rs` 里 4475 去掉了 `#[cfg(test)]`（`Debug for Op` 的对应 arm 同步去掉，否则非 test 构建的 match 不穷尽）。

**本机验证**（本机没有 validation profiles，跑不到「真编一个入口」那一层，所以只验到结构层）：

- `mtv-check.sh` EXIT=0（`cargo check -p metal2vulkan -p metal2vulkan-air` 干净）。
- 全量 air 测试 619 个：617 passed / 1 failed / 1 ignored。唯一失败仍是缺 `metal2vulkan-validation/fixtures` 的老用例 `container::tests::committed_air_fixtures_parse_and_link`，与本次改动无关。
- `metal2vulkan` 的 `engine_intersector` 三条全过，但本机没有 profiles，是**可见地 skip**，不当证据。

**还差什么才算「真被调用」**：这回通的是发射侧与表项门。要让运行时有字可读，还得「表里真的写进这个 `word`」——客人侧 `MTLIntersectionFunctionTable setFunction:atIndex:` 现在走的是可见表那套 `FUNCTION_TABLE_CREATE` + `function_table_set`，写进去的是 `FunctionHandle` 的字；宿主侧 `RtFunctionTable` 包的就是 `rt::VisibleFunctionTable`，两条链的字表口径一致（`pipeline::table::FunctionHandle`）。所以下一步是真机探针：客人侧编一个带 `[[intersection(bounding_box)]]` 的 kernel，用 `functionHandleWithFunction:` 拿到该相交函数的 handle，`setFunction:atIndex:0` 绑进相交表，`intersect()` 打一条只有包围盒的加速结构，看宿主日志与回读结果是否真的走到 `OpRayQueryGenerateIntersectionKHR`。探针没跑通之前，这一项不写「已通」。

### 8.9 第一项收口：盒子 intersector 走真 AABB 图元（2026-12-13）

这一节只讲一件事：**自定义 intersector（bounding-box）这一项，走的是 AABB 图元本身，有双向探针为证；不是三角壳兜底。**

**1）旧结论「AABB 进不了 BVH」已撤销。**
开校验层（`VK_LAYER_KHRONOS_validation`）后先查出真问题：启用 `VK_KHR_acceleration_structure` 却没启用必需的 `VK_KHR_deferred_host_operations`（VUID `01387`），补上后 AABB 结构能建、能遍历。探针里 `OUT_CANDIDATE_TYPE=1.0`（SPIR-V 候选枚举 AABB=1）说明**盒候选确实进了 BVH 并被着色器看到**，卡点不在构建，而在着色器的候选处理。

**2）真凶两处，都在候选提交路径。**
- 对 AABB 候选调了 `OpRayQueryConfirmIntersectionKHR`：这条只对三角候选合法，AABB 候选必须 `OpRayQueryGenerateIntersectionKHR(distance)`。`traverse()` 里改成按候选类型分派：盒 → 用 intersector 返回的 `distance` 生成；三角（`REIMS_BOX_AS_HULLS` 的壳）→ 仍 confirm。
- 几何槽被标成 `OPAQUE`：不透明盒的命中由遍历自己结清，着色器根本拿不到候选。默认改成非不透明，盒子的命中一律交给 intersector。
另外把 `SkipAABBs` 从「钉死 0」改成按 `geometry_cull` 真正发出。

**3）为什么不能把盒和三角放进同一个 BLAS。**
`VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` 要求底层每个 geometry 的 `geometryType` 一致，混放非法（该轮 sizes 查询即为非法值，不能作证据）。AABB 路线下盒是唯一几何。

**4）默认路线，双向探针（exe 256,324,608 字节，客人 bundle 2,491,488 字节，无任何 `REIMS_AABB_*` 开关）。**
同一份 MSL，只把 intersector 的 `accept` 常量在 `true`/`false` 之间替换：

- `-DSIDED=1`：`OUT_DISTANCE: 1.000000`、`OUT_PRIMITIVE_ID: 0.0`、`OUT_CANDIDATE_TYPE: 2.0`、`INTERSECTOR_RAN: OK`、`HIT_IS_BOUNDING_BOX: OK`、`RESULT: PASS`。
- `-DSIDED=0`：`OUT_DISTANCE: 0.000000`、`OUT_CANDIDATE_TYPE: 0.0`、`INTERSECTOR_REFUSAL_HONOURED: OK`、`RESULT: PASS`。
- 三角回归（`tri.m`）：`D=2.0000 prim=0.0 kind=1.0 geom=0.0`、`TRIANGLE_HIT: OK`。

**5）这两组数字为什么算证据，不是自证。**
命中距离 `1.000000` 是 intersector 里写的常量 `distance = 1.0`，不是盒子表面的几何距离（盒子在 z∈[0,1]，射线从 z=-2 出发，表面应报 2.0 或 3.0）。距离只可能来自 intersector 的返回值，说明候选处确实调到了它、并把它的答案提交成了命中。`OUT_CANDIDATE_TYPE=2.0` 是 Metal 的 `intersection_type::bounding_box`，即提交的交点类型是盒子，不是三角形。拒绝侧同一棵树、同一条射线、同一张表只换常量，命中归零，说明结果由 intersector 的 `accept` 决定。

**6）还欠什么（不假通口径）。**
三角形 / 曲线 intersector 的签名建模（`abi::IntersectionFunction::layout()` 对 Triangle/Curve 仍返 `None`）、相交函数自有 buffer 通道（客人 `setBuffer:offset:atIndex:` 仍只记日志）、`supportsRaytracingFromRender` 仍 `false`、对象级表语义，四项都还没做。壳路径保留为显式回退（`REIMS_BOX_AS_HULLS`），该路径下 `primitive_id` 仍是「壳三角号 → 盒号」的 `/12` 折回。

### 8.10 第二项收口：相交函数的自有 buffer 通道（2026-12-13）

这一项只讲一件事：**客人 `MTLIntersectionFunctionTable setBuffer:offset:atIndex:` 绑进表里的 buffer，真能被 intersector 的 `[[buffer(0)]]` 读到**，不是只记日志。

**1）链路。** 客人 `RgfxFunctionTable.mm::setBuffer:offset:atIndex:` → 命令 `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER`（578；原编号 772 被 kext 的准入闸门拒，必须落在 513..751）→ kext `rgfxSubmitAdmitted` → 宿主 `decode/function_table.rs::function_table_set_buffer` → 表对象按 index 记住 buffer/offset → 转译器给 intersector 的自有 buffer 参数分配合成槽 30（`INTERSECTOR_ARGUMENT_SLOT_BASE`，从 30 往小取，必须 `< BUFFER_SLOTS=31`）→ dispatch 时表的 argument buffer 绑到槽 30 → 着色器读到 `scale[0]`。

**2）三个真拦住的地方。**
- **push 放置合并**：intersector 的内存计划走 `Stage::Intersection`，而 `push::window` 对该阶段返回 `(0,0)`，于是它所有字段（连 `PushField::ArgumentTableAddress`）都溢出进参数块，读「参数块地址」时要先读参数块地址 → 自引用递归。改成 intersector 字段与 kernel 字段合并成一份 placement（`lower/select.rs::select`），并过滤掉 `ArgumentTableAddress`。
- **runtime 拒 `Stage::Intersection` 的 placement**：`metal2vulkan-runtime/src/pipeline.rs` 的 KernelInput 解析原先只认 kernel；改为接受 `Stage::Intersection` 的 placement（直接跳过，`push_len`/`block_len` 仍取 kernel）与 `SlotRef{stage:Intersection}`。
- **表对象没保存 argument buffer**：`rt_platform/function_table.rs` 新增 `argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>` 及访问器；`rt_platform/compute.rs` 在 `SetVisibleFunctionTable` / `SetVisibleFunctionTables` 两个 arm 里把合成槽 30 绑上。

**3）真机证据（`boxbuf.m`，exe 257,727,488 字节）。**

```
OUT_DISTANCE: 3.000000      ← intersector 读到的 distance 就是表绑的 buffer 里的 3.0
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               ← Metal 的 bounding_box
OUT_ENCODER_SCALE: 7.0      ← encoder 自己的 user buffer，没串槽
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE` 是 intersector 从 table 绑的 buffer 里读出来的常量 3.0（盒面几何距离是 1.0/2.0），`OUT_ENCODER_SCALE` 同时是 7.0，说明「表绑的槽」与「encoder 直接绑的槽」是两条独立通道。

**4）已知边界。** 合成槽目前只接 index 0（`checked_sub` 跳过 index>0），用户自己写 `[[buffer(30)]]` 会撞槽且没有检测；这两条都记在这里，不假装没有。

### 8.11 第三项收口：三角形 intersector 的签名建模与真机调用（2026-12-13）

这一项只讲一件事：**`[[intersection(triangle, triangle_data)]]` 的相交函数，从签名建模、管线选中、发射、到每个三角形候选处被真正调用，整条链在真机跑通**。

**1）先查官方口径（用户要求「先查再写」）。**
- 三角形 intersector 的签名是 `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])`，返回 `bool`（接受/拒绝），**没有 distance 输出**——距离由查询自己拥有。box 才是 `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`。
- `[[geometry_id]]` 可以省略（实测 AIR 元数据就是 `params=3, roles=[PrimitiveId, Barycentric]`）。
- 另外确认：`opaque=YES` 的几何，Metal **跳过相交函数**、直接当命中（`MTLAccelerationStructureGeometryDescriptor.opaque` 官方文档原文）。来源：WWDC20 10012、WWDC21 10149、Apple 文档 `opaque`、`MTLAccelerationStructureGeometryDescriptor`。

**2）ABI 建模（`metal2vulkan-air/src/abi`）。**
`IntersectionParam` 增加 `GeometryId`、`Barycentric`；`IntersectionFunction::layout()` 按 kind 分派：BoundingBox 保持原逻辑；Triangle 要求 **stated roles 是 `[PrimitiveId, GeometryId, Barycentric]` 的严格递增子序列**（允许跳过 `geometry_id`）、`params >= stated.len()`、结果必须 `accept=true && distance=false`，否则 `None`。`abi/module.rs::intersection_signature` 补解析 `air.geometry_id`、`air.barycentric_coord`。

中途踩过一次真实的错：第一版要求「严格前缀」，真机跑出来 `layout=false`，plan 不选 intersector，三角形候选走 `table_accepts` 直接 confirm——就是兜底形态（`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`，但 `TRIANGLE_HIT: OK`）。加了 `RT isect plan:` 诊断才看到真实 roles 是 `[PrimitiveId, Barycentric]`，改成子序列模型后 `layout=true`、`chosen=true`。

**3）发射与调用。**
- `lower/emit.rs::emit_intersection_function` 不再硬编码「5 参 + 1 fat pointer」，改为遍历 `i.ep.params`：`IntersectionArgument` 按角色取类型（Origin/Direction→`vec3<f32>`、Min/MaxDistance→`f32`、PrimitiveId/GeometryId→`u32`、Barycentric→`vec2<f32>`），`IntersectorArgument` 计自有参数个数（各为 `vec2<u32>` fat pointer），返回类型按 `i.result.distance` 取 `{bool,f32}` 或 `bool`。
- `lower/raytracing/emit.rs::traverse` 按 kind 分叉：三角形 intersector 只在三角形候选上进入，依次 `RayQueryGetIntersectionPrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics`（`vec2<f32>`），按 `ids` 顺序组参数 + 末尾 fat pointer，调用后按返回的 `bool` 决定 `confirm`。
- `lower/select.rs` 的 `Intersector` 带上 `kind` / `result`，并由 `EmitCx` 传到发射侧与调用侧。

**4）真机最后两道坎。**
- `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })`：`lower/raytracing/mod.rs::select_param` 没有处理 `ParamRole::IntersectionArgument`（box 探针里这些参数恰好没被读，所以一直没暴露），补上「查询值由调用点传，计划无需绑定」后管线编译通过。
- 编译通过但 `OUT_ISECT_COUNT: 0.0`：Vulkan 侧三角形几何被硬编码成 `OPAQUE`，不透明候选由遍历自己结清、根本不交给着色器。`rt_platform/acceleration.rs::triangles()` 改成非 opaque（AABB 已经是这个口径），探针同步改 `opaque = NO`。

**5）真机证据（`triisect.m`，exe 257,674,240 字节，客人 bundle 2,491,536 字节）。**
三角形 BLAS 一个图元、`opaque=NO`；intersector 两参 `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`，体内 `ctl[2]++`、`ctl[1]=prim`、`return bary.x >= ctl[0];`；kernel 先 `ctl[0]=2.0` trace 一次、再 trace 一次。

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               ← Metal 的 triangle
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        ← intersector 真被调了两次（两次 trace）
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   ← bary.x >= 2.0 为假，拒绝生效
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED 全 OK
RESULT: PASS (0 failures)
```

宿主日志对应整条链：`RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`。计数 2 / 拒绝归零 只可能来自 intersector 自身执行。

**6）还欠什么。** `IntersectionKind::Curve` 仍未建模（`layout()` 返 `None`，需要曲线几何与 `geometry_type`，客人侧连曲线几何描述符都没有）；`supportsRaytracingFromRender` 仍 `false`；对象级表语义未做。三项都还在下面的清单里。

### 8.12 第四项收口：渲染管线里的射线（`supportsRaytracingFromRender` 真为 true）（2026-12-13）

这一项讲的是：**片元着色器在 render pass 里自己发射线并读到命中**，且 `supportsRaytracingFromRender` 从 0 变成 1——不是「把标志打开假装支持」，是先有探针证据才改的答复。

**1）先证明能力，再改标志。** 片元探针 `fragrt.m`：一个全屏三角画 1×1 像素，片元函数 `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` 用 `intersector<triangle_data>` 对一片三角 BLAS 打一条从 `(0.25,0.25,-2)` 朝 `+z` 的射线，命中距离写进颜色附件，再 blit 回读。在**标志还开着 0 的旧 exe** 上就已经跑通：

```
PIXEL: R=1 G=255 B=0 A=255      ← G=255 是命中三角；R=1 是距离 2/400 的 8 位舍入
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED 全 OK
RESULT: PASS (0 failures)
```

也就是说片元侧 `setFragmentAccelerationStructure:atBufferIndex:`（客人 `RgfxCommandObjects.mm:5796`）→ 片元着色器的 `[[buffer(0)]]` 结构 → 查询 → 命中回读，链路本来就通，卡住的只是答复。

**2）改答复的只有两处，都是「平台答什么就答什么」。**
- `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs`：`supports_raytracing_from_render` 由 `Some(false)` 改为 `Some(facts.raytracing)`，并加了单测断言它与 `supports_raytracing` 同值。
- `crates/reims-vgpu/src/graphics/device_info.rs::lane()`：把 `supports_raytracing_from_render` 从强制关掉的列表里删掉（原有注释写的就是「等片元射线被探过再开」，现在探过了）。剩下四项（`primitive_motion_blur`、`function_pointers_from_render`、`render_dynamic_libraries`、`placement_sparse`）仍强制 `false`，没有动。

**3）真机证据（`fragrt.m`，exe 257,691,648 字节，客人 bundle 2,491,536 字节）。**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     ← 从 0 变 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4）顺手修掉一个真回归。** 改标志时回归第一项，发现 5 参数盒 intersector（`[[intersection(bounding_box)]]` 只收 origin/direction/min/max/primitive_id、**不声明自有 buffer**）在第三项之后编不过：`newComputePipelineState…` 直接 `Internal(Build)`。原因是 `lower/raytracing/emit.rs::traverse` 的调用点**无条件**把 table 的 argument-slot fat pointer 当第 6 个参数塞进去，而该函数签名只有 5 个参数。修法是让 `CandidateCall` / `EmitCx` 带 `intersector_own`（plan 里 `ParamRole::IntersectorArgument` 的个数），调用点按这个数补 fat pointer，0 就一个都不补；三角形分支同样改成按计数补。

修后四个探针全量回归（同一 exe）：

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 七条断言全 OK               RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                 RESULT PASS
```

**5）还欠什么。** 对象级表语义、`function_pointers_from_render` 等四项仍关着；渲染侧只探了「片元发射线 + 三角形结构」，没探片元侧 intersection function table（客人接口存在但未跑）。`IntersectionKind::Curve` 已在 8.13 补上。

### 8.13 第五项收口：曲线图元 + 曲线 intersector（2026-12-13）

Metal 3.1 的曲线有两个独立缺口：**几何**（`MTLAccelerationStructureCurveGeometryDescriptor` 进 BLAS）和 **intersector**（`[[intersection(curve, curve_data)]]`）。两个都做完才算真通，只做几何等于曲线只能被默认三角形 intersector 打到。

**1）官方口径先读准。** 描述符字段是 `controlPointBuffer(+Offset)`、`controlPointCount`、`controlPointFormat`（Float3=30、Float=28、Float4=31）、`controlPointStride`（0 为紧凑）、`radiusBuffer(+Offset)`、`radiusFormat`、`radiusStride`（0 为 4）、`indexBuffer(+Offset)`、`indexType`、`segmentCount`、`segmentControlPointCount`（2/3/4）、`curveType`（Round=0/Flat=1）、`curveBasis`（BSpline=0/CatmullRom=1/Linear=2/Bezier=3）、`curveEndCaps`（None=0/Disk=1/Sphere=2）。曲线 intersector 的签名只有 `accept_intersection`（**没有 distance**），输入多一个 `curve_parameter`（float，由 Metal 算好交给函数），`intersection_type::curve` 的值是 **3**（none 0 / triangle 1 / box 2）。

**2）客人侧：SDK 太老，按名字取类。** 客人头文件里 `MTLCurveBasis`、`MTLCurveGeometryDescriptor` 零命中，所以描述符必须 `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` + KVC 填字段；编码器按 `respondsToSelector:@selector(controlPointBuffer)` 认出曲线 geometry。新增 `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224`（7 个 u64 + 11 个 u32 + 一个显式 `reserved`，共 112 字节，否则 `IntoBytes` 因尾部 44 字节的 8 字节对齐填充报 E0277）。`RgfxMetalDevice+Queries.mm::rgfxASTriangles` 里补了 `segmentCount * 256` 计账——不补的话曲线描述符按 0 三角形只给一页 4096 字节，宿主细分放不下（表现为 `CURVE sizes=4198400` 的兜底值）。

**3）宿主侧：曲线镶嵌成管状三角网格。** 新增 `rt_platform/curve.rs`：`SAMPLES=9`、`SIDES=6`，每段 96 个三角形，Linear/Bezier(3,4)/CatmullRom(4)/uniform BSpline(3,4) 权重，半径用同一组基函数插值，数值微分求切线后取正交框，输出**三角形逐顶点展开**（triangle soup，顶点数 = 3×三角形数）。这里踩过一个真 bug：最初只输出每环 54 个顶点却声明 96×3=288 个顶点，未索引的 Vulkan 三角形几何只覆盖前 54 个、其余为零，射线直接打空（`OUT_HIT=0`）；改 triangle soup 后 `OUT_DIST=1.7500`。

**4）曲线 intersector：ABI 建模 + 候选处调用 + 三处上游拒绝要放开。**
- `abi/mod.rs`：`IntersectionParam::CurveParameter`；`layout()` 新增 `CURVE = [PrimitiveId, GeometryId, CurveParameter]`，规则同三角形（按严格递增子序列建模，结果 `accept && !distance`）；`abi/module.rs::intersection_signature` 认 `air.curve_parameter`。
- `lower/emit.rs::emit_intersection_function`：`CurveParameter => f32t`。
- `lower/raytracing/emit.rs`：`curve_candidate()` 把候选三角换成 `(segment, t)`——`seg = prim/96`、`rem = prim%96`、`quad = rem>>1`、`ring = quad/6`、`half = rem&1`、`f = half==0 ? bary.y : bary.x+bary.y`、`t = (ring+f)/8`；`traverse` 新增 curve 分支（只在三角形候选上调用，按签名顺序传 seg/geom/t，按 `intersector_own` 补 fat pointer，`bool` 接受则 `ray_query_confirm`）。
- 上游有两处**明确写着「曲线不支持」**，都必须改成支持，否则编不过：`lower/raytracing/mod.rs` 里 `if t.curve_data { return Err(...) }` 的整段拒绝；`canon/intersector.rs::plan` 里 `matches!(kind, BoundingBox | Triangle)` 的过滤（曲线 intersector 因此不会被选中，`chosen=false`）。这两处不改，报错分别是 `curve tags refused` 和 `Internal(Invariant)`。

**5）两个真 bug（都靠探针才抓出来）。**
- `committed()` 里 Type 原本对 curve 无脑写常量 3，导致**未命中**也报 `type=3`、拒绝路径看起来没生效；改成「查询真committed（非 0）才写 3，否则 0」。
- `committed()` 里 PrimitiveId 原本直接返回 Vulkan 的三角形号（47），而 Metal 的曲线命中要的是**段号**（0）；改成 curve 时除以 96。
- 还有一个隐蔽的：调用点读候选用 `ray_query_get(..., true)`（committed 语义），候选阶段读到的是 0，于是 intersector 收到的 `curve_parameter` 恒为 0；三角形分支用的是 `false`，照抄过来就好了。修后 intersector 收到的段参数是 0.5。

**6）真机证据（exe 257,728,512 字节，客人 bundle 2,495,872 字节）。**
- `curvebuild.m`（几何）：`CURVE sizes=20480`、`RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`、`OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`、`CURVE_BUILD PASS`。宿主日志 `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`。
- `curveisect.m`（intersector）：一条 Linear 曲线（两控制点 `(0,0,0)-(1,0,0)`、半径 0.25、uint16 索引），`intersector<curve_data>` 从 `(0.5,-2,0)` 打 `+y`；intersector 自身 `[[intersection(curve, curve_data)]]` 收 `primitive_id`/`curve_parameter` + 自有 `[[buffer(0)]]`，按 `tparam >= ctl[0]` 接受：

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   （第二次把阈值抬到 2.0 后正确拒绝）
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED 全 OK        RESULT: PASS (0 failures)
```

同 exe 全量回归：`boxone -DSIDED=1`（1.0/2.0）、`boxone -DSIDED=0`（0.0/0.0）、`boxbuf`（3.0/7.0）、`triisect`（D=2.0、prim=0、type=1、bary 0.25/0.25、count 2.0）、`fragrt`（`FROM_RENDER 1`、PIXEL R=1 G=255）、`curvebuild`（1.75/47）全部 `RESULT: PASS`。

**7）口径要说清，不许当成解析解。**
- 距离与段参数都是**镶嵌精度**（9 采样 × 6 边、线性管面），不是曲线的解析精确值；想让误差更小就加采样，代价是三角形数。
- `type` 恒写 3 的成立前提是「当前客人一次只建一个曲线几何」；混合三角形 + 曲线同 BLAS 不支援。
- 未实现：`curveType=Flat`（一律按圆管）、`curveEndCaps != None`、以及曲线图元的 `[[primitive_id]]` 之外的几何级语义（多几何时 Type/段号的映射需要按 geometry_id 分派）。

### 8.14 第六项收口：对象级表语义（表索引两半、空表项不调用）（2026-12-13）

第六项的缺口不是"能不能调 intersector"，而是**在哪一项上调**。两侧官方口径必须同时读准：

- **Metal（Apple 文档 `intersectionFunctionTableOffset`）**：表索引 = 实例的 offset + 几何的 offset，原文 "Metal adds this offset to the instance offset … The sum of these offsets provides an index"。
- **Vulkan（GLSL `gl_RayQueryCandidateIntersection` / SPIR-V ray query 的 `InstanceShaderBindingTableRecordOffset`）**：ray query 只回实例那一半，原文明写 "for ray queries this member has no functional effect, but is provided for completeness"。几何那一半**必须由转译层自己加**。

**1）宿主侧：把两半加起来，写进实例记录偏移。**
- `rt_platform/acceleration.rs`：`AccelerationStructure` 新增 `table_offset: AtomicU32` 与 `table_offset()` / `set_table_offset()`；`build_triangles` / `build_aabbs` 末参收几何 offset 并记下；`build_instances` 新增 `tables: &[u32]`，每个实例写 `table = instance_offset + geometry_table`，超过 `0x00ff_ffff` 拒绝（24 位字段放不下），落到 `instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`。
- `rt_platform/device.rs` 三层透传（`CurveBuild` 加 `table_offset`、三个 build trait 方法加 `_table_offset`、instances 加 `_tables`）。
- wire：三角记录 `_pad` 改名为 `intersection_table_offset`（仍 80 字节）、盒记录 40→48 字节、曲线记录 13→14 个 u32；`decode/mod.rs` 三处透传 + `PendingBuild.table_offset` + 共享 `geometry_tables: Mutex<HashMap<u64,u32>>`（按客人 AS 对象 id 记几何 offset，实例构建时取值，规避"延迟构建还没跑完就读到 0"）。
- 客人：`RgfxSerializer.cpp/.hpp` 三个编码函数加参并写入，`RgfxAccelerationStructureEncoder.mm` 三处传 `intersectionFunctionTableOffset`（曲线走 `respondsToSelector` 保护，老 SDK 没有该属性），`RgfxCurveGeometryDescriptor` 协议补属性属主（不补 `-Werror` 过不去）。

**2）对象级语义：表项决定调不调用。**
- 缺口：`lower/raytracing/emit.rs::traverse()` 的三角形 intersector 分支（`else` 分支）只要候选是三角形就**无条件** `fb.call`。`intersector_bound()`（476–505 行）这个"该 entry 是否真的持有本 intersector"的判定函数**写好了但全文件零调用点**。后果：表里 entry 0 从未设置任何函数，也照样被调用——这正是 Metal 里不该发生的事（未设置的 entry 该让这个相交被忽略、候选不提交）。
- 修法：`reached = triangle && intersector_bound(fb, query, table, c.word)`；无表时（`table.is_none()`）保留"每个三角形候选都到达 intersector"的旧行为（没有表就没有"表项"可判）。`intersector_bound` 内部读 `InstanceShaderBindingTableRecordOffset` 作 index，按 `SIZE_WORD`/`FIRST_ENTRY_WORD` 在界内取 entry，越界读 0，最后与 intersector 自己的 `FunctionHandle` word 比较（`NULL_WORD`/`RESERVED_WORD` 天然不等）。

**3）真机证据。** 探针 `insttable.m` 重构成**每个结构各一次单站点 dispatch**（`k_b` 三连发，A/B/C 各一例），每条 trace 单独 dispatch，避免多站点互相干扰：

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A 证明实例那一半生效（entry=1 被调用）、B 证明几何那一半由宿主补上后同样生效（entry=1 被调用）、C 证明空表项（entry=0，从未 `setFunction`）**不再调用** intersector 且候选不提交（distance -1、calls 0）。这一条是修 `intersector_bound` 接线之前实测 `distance 2.0 / calls 1.0` 的同一例，改后有对照。

同 exe 全量回归（无回归）：`boxone -DSIDED=1`（`INTERSECTOR_RAN` + `HIT_IS_BOUNDING_BOX`）、`-DSIDED=0`（`INTERSECTOR_REFUSAL_HONOURED`）、`boxbuf`（3.0/7.0 + `INTERSECTOR_BUFFER_READ`）、`triisect`（prim/bary/refusal 五条）、`fragrt`（`PIXEL R=1 G=255`）、`curveisect`（参数/段号/refusal 五条）、`curvebuild`（`OUT_HIT=1.0 OUT_DIST=1.7500`）全部 `RESULT: PASS`。

**4）同轮发现的另一处限制（已更正早前误判，如实记录，不兜底）。**

早前记录过"同一 invocation 里只有第一个 intersect 站点真正调用 intersector"，**这条是误判，已推翻**。用"每个站点各自一张表、各自一个计数器"的探针重测（`insttable.m` 的 `k_two` / `k_miss_hit`）：每个站点前确有 8 参数的 `OpRayQueryInitializeKHR`（SPIR-V 里 3 个 `OpFunctionCall` 全指向 intersector）。真机数据：

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     （先 miss 后 hit：后面的站点照样调用）
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   （同一张表绑两槽：共 2 次调用）
TWO_SITES: first 2.00/0.0 second 2.00/2.0        （两张表：两次调用都记在第二张表的计数器上）
TWO_SITES_SWAPPED: 计数随绑定顺序转到新的末位表
```

结论：**后续站点不会被抑制**，多站点的调用是发生的；真正的问题在 argument buffer 的槽位——一张 dispatch 只有一个 intersector argument buffer 合成槽（`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`，且须 `< BUFFER_SLOTS = 31`），所以同时绑定多张相交函数表时，后绑定的那张覆盖前面的，intersector 拿到的是末位那张表的 `[[buffer(n)]]`。这是**单一合成槽的设计限制**，不是"不调用"。

要支持"一次 dispatch 多张表各自一套参数"，需要把合成槽从"单一 30"扩成"30 + k"并按表 id 分派，同时把 `BUFFER_SLOTS` 抬高、客人侧 `setBuffer:offset:atIndex:` 带上表 id —— 这会动 wire 与槽位预算，属独立一项，未在本轮擅自改动。



### 8.15 第二条收口：渲染阶段读可见函数表（2026-12-13）

8.3 记的第二条「渲染着色器读可见表那个槽」已修。原因是运行时建渲染输入时把槽分成三类，只接受普通 buffer：

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

可见函数表与相交函数表在 `pipeline::table` 里同样是「一段 u32 词」的只读 buffer，这个条件把它们一起挡在门外，于是整条渲染管线以 `DrawInput { cause: Slot }` 被拒。改法是去掉这个 `if`，让三种 `BufferKind` 都按只读 buffer 进描述符（`metal2vulkan-runtime/src/render.rs`，一处条件）。

真机探针 `fragtable`（片元里声明 `visible_function_table<int(int)> ft [[buffer(0)]]`，用 `is_null_visible_function_table(ft)` 读它，绑一张 8 条目空表，画全屏三角到 4×4 RGBA8）：

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

关键点：`is_null_visible_function_table` 在绑定了一张真实表时返回 false，片元因此走「非空」分支输出红色 —— 这正是「读到了表」。修改前同一条探针在 `RENDER_PIPELINE` 就被拒。

同一启动内紧接着跑 `insttable`，六项回归不受影响：`A_INSTANCE_OFFSET` 2.0/1 OK、`B_GEOMETRY_OFFSET` 2.0/1 OK、`C_NO_OFFSET` -1/0 OK，只剩双表参数那两条（第八项，另述）。

仍缺的一条：一次 dispatch 多表各一套 intersector 参数（8.14 末）。这一条是架构边界，见 8.16。
### 8.16 第八项：一次 dispatch 多表各一套 intersector 参数（架构边界，2026-12-13）

Metal 的语义是「参数绑在相交函数表的对象上」：每张 `MTLIntersectionFunctionTable` 各自 `setBuffer:offset:atIndex:`，调用发生那一刻由「是哪张表调起的」决定读哪份数据（见 `setIntersectionFunctionTables(_:bufferRange:)` 与 WWDC22 的 `get_buffer`）。我们这层做不到这一半，五轮试法的证据链如下。

**试法一｜两侧同减表槽**（`emit` 与宿主都改 `30 - table_slot`）：编译过；真机 A/B/C `calls 0`（距离仍 2.0），`COMPLETED` 不崩。

**试法二｜只改宿主绑到 29**：真机 `ERROR_DEVICE_LOST at vkQueueSubmit2`，`BLAS_BUILD_* FAILED … victim of GPU error/recovery`。

**试法三｜插桩**：宿主打印 `RT isectroot: table_slot=Some(3) slot=27`，但 `RT table bind` 一次没打印；证明「槽号必须在布局/计划里真的存在」。

**试法四｜偏移判别**：把调用点胖指针偏移从 0 改 16 字节，A/B 的 `calls` 从 1→0、C 本为 0 —— 证明 intersector 用的是调用点传进来的 base+offset（偏移被认），不是写死根号。

**试法五｜打包缓冲**：根号保持 30、按 `表槽 × 4096` 偏移、宿主把各表参数拷进一块宿主侧 scratch 缓冲统一绑 30。编译过，真机 A/B/C 全 `calls 0`。原因是参数缓冲是客人内存，intersector 写进宿主侧打包缓冲，客人自己的 `ctl` 永远看不到回写 —— 方向性错误。

**试法六｜8 个合成参数槽**：ABI 里为 intersector 追加 7 个 `ParamBinding`（伪造 AIR 参数号），调用点根取 `slot_root(slot_root(30 - table_slot))`，宿主按 `30 - (s+index)` 绑。管线能建（`COMPUTE_PIPELINE: OK`、`FUNCTION_HANDLE: OK`、`INTERSECTION_TABLE: OK`），但 `BLAS_BUILD_0/1` 全 `FAILED`，宿主 `device … was lost at vkWaitSemaphores`。原因：`memory/plan.rs` 只为「真正被引用」的参数建槽（`if !u.referenced { continue; }`），伪造参数号既不被引用、又与函数签名对不上，槽根本不存在。

**试法七｜把该参数建模成 8 元素表**（`provenance::BufferTable` 加 `selectable`、按全范围读取、计划层用表首建槽、调用点按表槽取元素、宿主按表槽绑定）：编译过，渲染/计算管线直接拒，宿主日志给到确切位置：

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

即相交函数第一条指令。原因同样是两半矛盾：计划层需要「参数 = 8 个元素根」，而下降层（`lower/access/buffer_table.rs::table_operand`）只允许「表元素访问必须带元素索引」，相交函数是普通指针解引用，没有索引。

**结论**：这套转译层对 `[[buffer(n)]]` 的建模是「一个参数 ↔ 一个槽，且只给被引用参数建槽」，`count != 1` 直接 `AccessCause::BufferArray` 拒绝。要真通，必须新增一种「一个参数映射多描述符、且按运行时编号选」的指针表示，同时改计划层与下降层，属于新功能而非修复；文档把它记在这里，避免后续重复上述七轮。已知的两个正确长期方向：① 改用 `VK_KHR_buffer_device_address`（`PhysicalStorageBuffer` 直解引用，但要把全部设备指针的表示从「槽+偏移」换成「宿主 64 位地址」，牵动访存/原子/拷贝/ICB 回放与已通的六项）；② 宿主侧合并区 + 拷贝进/拷贝出同步（需新增客人可见的合并缓冲与参数读写集合识别）。

## 九、2026-12-15 文档 vs 源码复核：改掉了这些错

拿仓库 `overlay/`（12-08 快照）和客户机 `~/r/guest/bundle/src`（12-14 线上包）逐条对了这篇文档，改动如下；每条都给了可直接重跑的核对命令。

| 原文档写的 | 源码实际 | 核对命令 |
| --- | --- | --- |
| 第一条「真实现的六个类」 | 六个经典 MTL4 对象 + 12-14 补的编译器两件，线上包 8 个 `@implementation RgfxMTL4`，overlay 快照仍是 6 个 | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| 线协议「四条命令 0x21f–0x222」 | **六条**，另加 `_BUILD_BOXES=0x223`、`_BUILD_CURVES=0x224` | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs`（1687–1707 行） |
| 宿主解码「四个分支 5445/5462/5521/5539」 | **六个分支** 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs`「67,447 字节 / 1,342 行」 | overlay 快照 **105,071 字节 / 2,041 行**；工作树 `rv-src` 105,710 字节 / 2,054 行 | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| 「真正剩下的缺口只有一条：相交函数表」 | 表已通（管线态创建、条目、五 stage + compute 绑定、渲染读可见表槽）；仍不通的只有 8.16 一条，另加 device 级 `newIntersectionFunctionTableWithDescriptor:` 返回 nil | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`（314 行） |
| 第八节导语「仍做不到的只有两条：box/curve intersector 和渲染读可见表槽」 | 两条均已在本节 8.9 / 8.13 / 8.15 收口并跑过真机探针，导语作废 | 见 8.9、8.13、8.15 各节探针输出 |
| 第六节复核命令拿 `overlay/.../RgfxHeap.mm` 去 grep | overlay 只有 18 个文件，**没有** `RgfxHeap.mm`，这条命令在 overlay 上是空跑 | `ls overlay/guest/bundle/src | wc -l`（18）；`ls ~/r/guest/bundle/src | wc -l`（221） |
| C 头文件「同步了这四条 op」 | 六条（0x21f–0x224） | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/include/reims_graphics_wire.h` |
