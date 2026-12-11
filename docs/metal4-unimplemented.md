# Metal 4 的桩：我们真做了哪些类，哪些还是空的，为什么

这份文件回答三件事：客户机 bundle 里哪几个 `MTL4` 类是真实现、哪些入口直接拒绝、哪些"接受但不做事"，以及每条到底卡在哪。所有结论都对应代码：`overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`（行号指这份 overlay 的）。

## 一、真实现的六个类

Metal 4 的 `MTL4` 对象里，我们实现了这六个，它们都工作在同一套经典线协议之上：

| 类 | 实现的协议 | 真做了什么 | 已知局限 |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | 只是一个令牌：分配不占内存，`allocatedSize` 返回 0，`reset` 不做任何事 | 线上没有 per-allocator 的内存可回收，内存其实来自经典 command buffer |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | 每次 `beginCommandBuffer…` 从设备唯一的经典队列取一个 `MTLCommandBuffer`；`renderCommandEncoderWithDescriptor:` 与 `computeCommandEncoder` 真建编码器；`endCommandBuffer` 记账；提交时 `rgfxSubmit` 把经典 buffer `commit`；debug group 透传 | 没有 Metal 4 的 GPU 侧依赖解析，录制顺序就是提交顺序 |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` 逐个调 `rgfxSubmit`；`signalEvent:value:` / `waitForEvent:value:` 用一个只装这一条 op 的经典 buffer 实现，保证与编码顺序一致 | 没有 drawable，没有稀疏映射 |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | 按槽位记四种名字：buffer 的 GPU 地址、buffer 的 resource ID、纹理 ID、采样器 ID | `setAddress:attributeStride:atIndex:` 的 stride 丢弃；表本身不产生绑定，绑定发生在 `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | 设管线、`setArgumentTable:` 按槽解析并绑定、线程组内存、`dispatchThreadgroups:…`、`dispatchThreads:…`（把线程换算成组，向上取整）、按 GPU 地址的间接 dispatch（先解析回 buffer + offset）、`endEncoding` | `setImageblockWidth:height:` 空操作；`dispatchThreadsWithIndirectBuffer:…` 不编码 |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | 把 `MTL4RenderPassDescriptor` 整份复制成经典 pass（附件、清除值、load/store、尺寸、`visibilityResultBuffer` 都在），`setArgumentTable:atStages:` 按 vertex/fragment/tile 三个阶段拆成经典逐槽调用，`endEncoding` 收尾 | 其余选择器靠 `forwardingTargetForSelector:` 转发给经典编码器，转发不到的没有独立实现 |

还有一个容易看错的地方：文件开头那段注释（约 471–485 行）写着"Metal 4 的编码器还不在这里，`renderCommandEncoderWithDescriptor:` 和 `computeCommandEncoder` 仍返回 nil"——**那段是更早写的，已经过时**。这两个入口现在都返回真编码器。

另外两个私有选择器也接了：`newCommandQueue4` 返回普通 `MTL4CommandQueue`，`newDevicePoolAliasedCommandAllocator` 返回普通分配器（因为这个分配器本来就不占内存，别名等于不别名）。

## 二、直接拒绝的入口：返回 nil，带错误或一条 unsupported 日志

### 编译器与管线数据

| 入口 | 返回 | 错误域 / 码 | 为什么 |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | nil | `MTLDeviceErrorDomain` 的那条通用拒绝 | Metal 4 的编译入口（`MTL4Compiler`）在 bundle 里没有实现类，线上也没有编译命令；本项目的编译仍走经典管线描述符 |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1（`MTLDeviceErrorNotSupported`），"Device does not support Metal 4." | 没有归档/反归档链路，任何 URL（包括 nil）都拒绝 |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | 日志 | 管线集合的序列化没有线上命令 |
| `newPipelineLibraryWithFilePath:error:` | nil | 日志 | 管线库文件格式是 Apple 私有的 |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 时 `MTLBinaryArchiveDomain` 2 "At least one option must be set."；options≠0 时走 unsupported | 二进制库需要编译产物序列化，线上没有 |

### 计数器与时间戳

| 入口 | 返回 | 为什么 |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | nil | 线上没有 Metal 4 counter heap 命令 |
| `newCounterSampleBufferWithDescriptor:error:` | nil + `MTLCounterErrorDomain` / `Invalid` | 经典计数器采样在宿主侧也没有接 |
| `resolveCounters:withRange:` | nil | 同上 |
| `MTL4CommandBuffer` 的 `writeTimestampIntoHeap:atIndex:` / `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | 记 unsupported | 同上；这两个是"静默不做事"的反面，会记一条日志 |

### 光线追踪：宿主到客户机对象类都通了，只差构建编码器

这一块要分开讲：宿主侧早就做完；客户机侧的对象类和创建入口是 2026-12-12 补上、并在真机 macOS 客户机里编译通过的；剩下的是 build 编码器，它卡在协议层，不是差一个类。

**已经实现的部分（都是我们加的，上游没有）：**

| 层 | 具体做了什么 | 怎么验证 |
| --- | --- | --- |
| 宿主 Vulkan 后端 | 新增 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`（66,036 字节）：`make`、`build_triangles`、`build_instances`、`copy_to`（含 compact 形式）、`sizes_for_triangles`、`gpu_address`、`destroy`，最终落到 `VkAccelerationStructureKHR` | 上游 `rt_platform/` 只有 7 个文件，**没有 acceleration.rs** |
| 平台对象 | `core/platform/device.rs` 的 `new_acceleration_structure`、build、copy 三个口子；`rt_platform.rs` 里 `type AccelerationStructure = acceleration::Acceleration`、`pub mod acceleration` | 上游无这两个文件里的这些成员 |
| 线协议 | 四条命令：`RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）、`_BUILD`（0x220）、`_COPY`（0x221）、`_BUILD_INSTANCES`（0x222） | 上游 `wire.rs` 里 `ACCELERATION_STRUCTURE` 总共只出现 1 次，命令为零 |
| 宿主解码 | `crates/reims-vgpu/src/graphics/decode/mod.rs` 四个分支：CREATE（5444 行）、BUILD（5461）、COPY（5502）、BUILD_INSTANCES（5520），并按对象 ID 管生命周期（`ObjHandle::AccelerationStructure`） | 上游解码器里这几个命令**一个分支都没有** |
| 客户机绑定 | compute 的 `setAccelerationStructure:atBufferIndex:`（op 8224）和 render 的 vertex/fragment/tile/object/mesh 五阶段（op 4191）**从「空实现」改成真编码**（`computeSetAccelerationStructure` / `renderSetAccelerationStructure`） | 上游这几条是 `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`，一个字节都不发 |
| C 头文件 | `include/reims_graphics_wire.h` 同步了这四条 op 与绑定 op | 上游无 |

**2026-12-12 补上、并且已在真机客户机里编译通过的部分：**

| 层 | 做了什么 | 文件 |
| --- | --- | --- |
| 客户机 `MTLAccelerationStructure` 对象类 | 新增 `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`；工厂 `+accelerationStructureWithSize:type:device:serializer:`；`size` 报创建时的尺寸，`gpuAddress` 报 0（存储由宿主自己放，线协议里的 create 不带地址），`allocatedSize` = size，`storageMode` / `resourceOptions` 为 Private，`hazardTrackingMode` 为 Tracked，`cpuCacheMode` 为 DefaultCache；`dealloc` 走 `rgfxRetireThen:nullptr`，与其它资源同一条退役路径 | `RgfxAccelerationStructure.h` / `.mm`（新增） |
| 设备创建入口 | 4 条真创建：`newAccelerationStructureWithSize:`、`…WithSize:resourceIndex:`、`…WithDescriptor:`、`…WithSize:withDescriptor:`；后三条的 bottom/top level 类型从描述符的 `type` 取（取不到按 bottom level=1）。2 条明确返回 nil：`…WithBuffer:offset:`、`…WithBuffer:offset:resourceIndex:` —— 结构存储由宿主放，create 里没有 buffer 字段，返回一个「压在 App 自己的 buffer 上」的对象就是撒谎 | `RgfxMetalDevice+AccelerationStructure.mm`（新增） |
| 线命令 | `RgfxSerializer::createAccelerationStructure(size, ty)`：分配 `obj_id`、填 `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}`、Post `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）；`size==0` 直接返回空 | `RgfxSerializer.hpp` / `.cpp` |
| 尺寸查询 | `accelerationStructureSizesWithDescriptor:` 按三角形数估：结构 160 B/三角形 + 4096 B 起始页，scratch 224 B/三角形，都按 4 KiB 取整；`heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` 同法，对齐 4096。**这是偏大估计**，为的是宿主照此尺寸分配的 `VK_BUFFER` 一定够用 | `RgfxMetalDevice+Queries.mm` |
| 拒绝表 | `RgfxMetalDevice+Unsupported.mm` 删掉 6 个创建 selector 与 `accelerationStructureSizesWithDescriptor:` 的拒绝，只留 `newIntersectionFunctionTableWithDescriptor:` | `RgfxMetalDevice+Unsupported.mm` |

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

三条结论：创建真的落地了（客户机这段逻辑在宿主拒绝或状态非 OK 时返回 nil，这里返回的是 `NON_NIL`，说明 CREATE 走完了线、宿主回了 OK）；按 1000 个三角形估出 167,936 / 229,376 字节，与 160 B、224 B 的估计 + 4 KiB 页对齐一致；编码器 selector 存在、返回 nil，不再抛 unrecognized selector。

这轮真机跑还暴露并修掉两个问题（都算实现的一部分）：

1. 尺寸估计原先只读描述符自己的 `triangleCount`，读 `MTLPrimitiveAccelerationStructureDescriptor`（几何放在 `geometryDescriptors` 数组里）时拿到 0，于是 1000 个三角形只报 4096 字节——会欠分配。现在按 `geometryDescriptors` 求和，实例描述符按 `instanceCount` 计（每个实例按一个单位估，偏大）。
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` 在驱动里**根本没有实现**，App 一调就是 `unrecognized selector` 崩溃。现在补上这两个 selector，返回 nil 并记一条日志（真实的 build 编码器要等下一节那条协议改动）。

**还没做的部分：**

| 缺口 | 现状 | 卡在哪 |
| --- | --- | --- |
| build / refit / copy / writeCompacted 的编码器 | `accelerationStructureCommandEncoder` 与 `…WithDescriptor:` 仍 `RGFX_UNSUPPORTED("ray tracing")` 返回 nil | 见下一条：BUILD 现在是控制环上的立即消息，不是命令流 op，照现在这样发会在错误的时机构建 |
| 把 BUILD 搬进命令流 | 客户机没有任何 BUILD 类 op，只有绑定 op（compute 8224 / render 4191） | 要新增 `RGFX_OP_ACCELERATION_STRUCTURE_BUILD` 一族 op、客户机 `RgfxEncoder` 的 append 封装、宿主 `decode` 的 op 分支；这是协议层改动，不是补一个类 |
| 堆上创建 AS | `RgfxHeap.mm` 5 处仍 `RGFX_UNSUPPORTED`（679/685/692/699/707 行） | 堆的分配器还没接 AS：尺寸对齐已经能给，但「从堆上切一段给结构」没有落点 |
| 实例化构建的客户机侧 | 没有对应 selector | 宿主能收 `BUILD_INSTANCES`（0x222），客户机发不出来 |
| intersection function table | `newIntersectionFunctionTableWithDescriptor:` 仍拒绝 | 函数表要等 binary function / function handle 那条链，`functionHandleWithBinaryFunction:` 现在也返回 nil |

**为什么 build 编码器不能「顺手」写掉：**

宿主对 CREATE / BUILD / COPY / BUILD_INSTANCES 的处理是**控制环上的立即消息**（`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220，`decode/mod.rs` 收到即执行，5461 行起），而经典命令缓冲里的 blit / compute 是按 GPU 顺序执行的 op。若在 `endEncoding` 时就发控制环消息，宿主可能在同缓冲里「填顶点」的 blit 还没跑的时候就去构建 BLAS，读到旧顶点数据。正确做法是把 BUILD 做成命令流 op：客户机 `RgfxEncoder` 新增 append → 宿主 `decode` 的 op 通道新增分支 → 再调 `build_triangles` / `build_instances`。这条改动跨客户机与服务端，属数小时量级，做完才能让 `accelerationStructureCommandEncoder` 从 nil 变成真对象。

一句话现状：**创建这条路已经通了（对象类 + 4 个入口 + 线命令 + 尺寸查询，编译验证过），构建这条路卡在协议层。** 现在一个 App 能拿到 AS 对象、能把它绑进编码器（绑定 op 早就是真编码），但还 build 不了。

### 函数指针与二进制函数

- `functionHandleWithBinaryFunction:` → nil。线上的经典 function handle 命令（0x236）是有的，缺的是 `MTL4BinaryFunction` 这个对象本身：没有编译、没有序列化，handle 无从谈起。

### 动态库

`newDynamicLibrary:computeDescriptor:error:`、`newDynamicLibraryWithDescriptor:error:`、`newDynamicLibraryFromURL:error:`、`newDynamicLibraryWithURL:options:error:` → nil，`MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported`。动态库要求把编译产物当资源加载并重定位，线上没有这一层。

### 参数布局对象

`newArgumentEncoderWithLayout:`、`newIndirectArgumentEncoderWithLayout:`、`newIndirectArgumentBufferLayoutWithStructType:` → nil。本项目的参数由宿主按描述符布局（`RgfxArgumentEncoder`），从来不走 Apple 的 layout 对象模型，所以在客户机侧造一个 layout 对象没有可以落到线上的语义。

### 资源、稀疏与其它

| 入口 | 返回 | 为什么 |
| --- | --- | --- |
| `newTensorWithDescriptor:error:`（两个重载） | nil + `MTLTensorDomain` / `InternalError` | 线上没有 tensor 命令，宿主也没有后端 |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | 设备不建稀疏堆，placement sparse 没有落点 |
| `newSharedTextureWithHandle:withResourceIndex:` | nil | 资源 ID 由设备自己分配，不容调用方指定 |
| `newTextureViewPoolWithDescriptor:error:` | nil | 视图池是 Metal 4 的对象，线上没有 |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | 线上没有对应概念 |
| `newRenderPipelineStateWithTileDescriptor:…`（同步与异步两个） | 带错误回调 | 线上没有 tile 管线创建，tile 渲染只在 render pass 上部分可用 |
| `newLogStateWithDescriptor:error:` | 错误 `MTLLogStateErrorDomain` / `Invalid` | 着色器日志状态线上与宿主运行时都没有 |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | Metal 4 的 ML 编码器：线上 `MACHINE_LEARNING` 相关命令数为 0 |
| `MTL4Queue` 的 `signalDrawable:` / `waitForDrawable:` | 记 unsupported | 呈现仍走经典 drawable，Metal 4 队列没有映示语义 |
| `MTL4Queue` 的 `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | 记 unsupported | 稀疏页映射没有线上命令 |

## 三、接受但不做事：静默 no-op

这几个入口不报错、不干预，调用方会以为生效了：

| 入口 | 实际 |
| --- | --- |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:` | 空实现。资源常驻由宿主统一管，线上没有驻留集命令（wire 里 `RESIDENCY` 只有 buffer 的 escape 标记） |
| `MTL4Queue.addResidencySet:` / `addResidencySets:count:` / `removeResidencySet:` / `removeResidencySets:count:` | 空实现，同上 |
| `MTL4CommandBuffer` 的 `pushDebugGroup:` / `popDebugGroup` | 透传给经典 buffer（这一条是真的生效） |
| `RgfxMTL4ComputeEncoder.setImageblockWidth:height:` | 空实现：经典 compute 编码器没有 imageblock 概念 |
| `setAddress:attributeStride:atIndex:` | 记下地址，stride 丢弃：经典逐槽绑定没有 stride 参数 |
| `renderCommandEncoderWithDescriptor:options:` | options 丢弃：Metal 4 的并行/挂起分割在经典线上不存在，两个编码器各自独立录制 |

如果哪天发现某个 App 在 Metal 4 下行为怪异，先查这张表：它可能就是走了"接受但不做事"的路径。

## 四、为什么这些做不了：五条根因

1. **线上没有对应的包。** 计数器、ML、drawable、tensor、管线集合、视图池——在 `wire.rs` 里搜命令名，一个都搜不到。加一条 op 不是写一行代码，要同时改客户机编码器、宿主解码、Vulkan 后端、以及那份 C 头文件。
2. **宿主侧没有对应后端。** 就算把包编出来，宿主也得有东西执行：tile 管线、稀疏堆、ML 推理都没有现成实现。
3. **Metal 4 的部分语义长在 Apple 的私有对象上。** `MTL4Compiler`、`MTL4Archive`、`MTL4BinaryFunction`、layout 对象——这些对象的行为定义在 Apple 的驱动里，bundle 只能造等价物；而等价物要么需要新的线上命令，要么根本不知道 Apple 的二进制格式。
4. **和经典线协议结构性冲突。** Metal 4 是"按表绑定、按线程调度、按队列提交"，经典线是"逐槽绑定、按组调度、单个队列"。能对上的我们已经都对上了（表→逐槽、线程→组、commit→经典 commit）；对不上的（间接 threads-per-grid、并行 render 编码器选项）只能不编码，而不是假装实现。
5. **有的只差最后一环。** 光线追踪属于这一类，而且 2026-12-12 又推进了一环：宿主 Vulkan 后端（`rt_platform/acceleration.rs`）、四条线命令、宿主解码、客户机绑定、客户机 `MTLAccelerationStructure` 对象类与 4 个创建入口都已完成并在真机客户机编译通过；只剩 `accelerationStructureCommandEncoder` 与那族 BUILD op。

## 五、要继续往下做，各自缺什么

| 想补的能力 | 要动的地方 | 难点 |
| --- | --- | --- |
| Metal 4 光线追踪 | 只剩构建这一段：把 BUILD / COPY / BUILD_INSTANCES 从控制环立即消息改成命令流 op（客户机 `RgfxEncoder` append、宿主 `decode` 的 op 分支），再开 `accelerationStructureCommandEncoder`；顺带把 `RgfxHeap.mm` 的 5 处拒绝接上 | 时序：同缓冲里填顶点的 blit 必须先于 build 执行，所以才必须走命令流而不是收到即执行 |
| Metal 4 编译器 / 管线集合 | 新 op：管线描述符 → 二进制；以及集合序列化 | 等于在宿主侧再开一条编译链路，和现有经典管线编译要么合并要么并置 |
| 计数器 / 时间戳（`MTL4CounterHeap`） | 新增 GPU 时间戳查询 op + 宿主 `vkCmdWriteTimestamp` 路径 | 时间域换算、resolve 的 buffer 布局 |
| ML 编码器 | 一整族新 op 和后端 | 目前完全是空白，没有可复用的基础 |
| 稀疏 / placement sparse | 宿主稀疏堆 + 页映射命令 | QEMU 设备的显存模型要能表达"未映射页" |
| Metal 4 队列的 drawable | present 语义的 op | 与经典 drawable 的呈现路径要统一，否则两套时序 |

## 六、怎么自己复核

```sh
# 这些类真在文件里
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 这些入口是拒绝
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 线上到底有没有某类命令
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# 光线追踪：客户机对象类与创建入口在不在（在=已实现）
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# 光线追踪：还有哪些点拒着（这些才是真缺口）
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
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
| 堆上 `MTLHeap` 创建 AS（`RgfxHeap.mm` 5 处） | wire 只有独立对象加尺寸一种形态，无压在堆某偏移的 payload；支持需扩 CREATE 带堆 id 与偏移 |
| `newAccelerationStructureWithBuffer:offset:` 两变体 | 同上，wire 无压在 App 自有 buffer 上的形态，按设计返回 nil |
| `newIntersectionFunctionTableWithDescriptor:` | 宿主无对应 Vulkan 管线表与 SBT 映射，一条消息建不出可调用表 |
| `writeCompactedSize` / 压缩后写回 | wire 只回构建完成，没有 compacted size 返回通道 |
| instance 顶层结构的 guest 入口 | 宿主 `build_acceleration_structure_instances` 与 `0x222` 解码已实现，guest 侧未接 MTL 入口，属未接线而非缺实现 |

### 一处已知语义缺口

构建编码器走控制环立即消息，未录制进命令流，因此同一命令缓冲里先 blit 写顶点再构建的次序依赖不成立。本轮以 CPU 直写顶点字节绕过（客户机 Shared 缓冲本身可读），严格 Metal 语义仍需把构建做成 `ComputeCmd` op 并录制 `vkCmdBuildAccelerationStructuresKHR`。
