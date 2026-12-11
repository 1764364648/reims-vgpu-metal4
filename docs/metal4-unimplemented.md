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

### 光线追踪：主机侧我们已经做了，客户机侧还没开门

这一块要分开讲，因为它**不是「没做」**，而是「做完了后三段，缺了最前面一个对象」。

**已经实现的部分（都是我们加的，上游没有）：**

| 层 | 具体做了什么 | 怎么验证 |
| --- | --- | --- |
| 宿主 Vulkan 后端 | 新增 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`（66,036 字节）：`make`、`build_triangles`、`build_instances`、`copy_to`（含 compact 形式）、`sizes_for_triangles`、`gpu_address`、`destroy`，最终落到 `VkAccelerationStructureKHR` | 上游 `rt_platform/` 只有 7 个文件，**没有 acceleration.rs** |
| 平台对象 | `core/platform/device.rs` 的 `new_acceleration_structure`、build、copy 三个口子；`rt_platform.rs` 里 `type AccelerationStructure = acceleration::Acceleration`、`pub mod acceleration` | 上游无这两个文件里的这些成员 |
| 线协议 | 四条命令：`RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）、`_BUILD`（0x220）、`_COPY`（0x221）、`_BUILD_INSTANCES`（0x222） | 上游 `wire.rs` 里 `ACCELERATION_STRUCTURE` 总共只出现 1 次，命令为零 |
| 宿主解码 | `crates/reims-vgpu/src/graphics/decode/mod.rs` 四个分支：CREATE（5444 行）、BUILD（5461）、COPY（5502）、BUILD_INSTANCES（5520），并按对象 ID 管生命周期（`ObjHandle::AccelerationStructure`） | 上游解码器里这几个命令**一个分支都没有** |
| 客户机绑定 | compute 的 `setAccelerationStructure:atBufferIndex:`（op 8224）和 render 的 vertex/fragment/tile/object/mesh 五阶段（op 4191）**从「空实现」改成真编码**（`computeSetAccelerationStructure` / `renderSetAccelerationStructure`） | 上游这几条是 `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`，一个字节都不发 |
| C 头文件 | `include/reims_graphics_wire.h` 同步了这四条 op 与绑定 op | 上游无 |

**还没做的部分（所以现在还跑不通一条完整的 RT 帧）：**

| 缺口 | 现状 | 后果 |
| --- | --- | --- |
| 客户机侧 `MTLAccelerationStructure` 对象类 | `newAccelerationStructureWithSize:`、`…WithDescriptor:`、`…WithBuffer:offset:`、`…WithBuffer:offset:resourceIndex:`、`…WithSize:resourceIndex:`、堆上的三个创建变体、`accelerationStructureSizesWithDescriptor:`、`heapAccelerationStructureSizeAndAlign…`，全部仍 `RGFX_UNSUPPORTED("ray tracing")` 返回 nil / 零值 | App 连结构对象都拿不到，前面那四条命令没有入口被发出 |
| 客户机侧构建入口 | `accelerationStructureCommandEncoder` / `…WithDescriptor:` 仍返回 nil | 经典的 build / refit / copy 编码器没开 |
| 实例化构建的客户机侧 | 没有对应 selector | 宿主能收 `BUILD_INSTANCES`，客户机发不出来 |

一句话：**管道铺好了，阀门没装。** 补上客户机那一个 AS 对象类加一个 build 编码器，创建、构建、复制、实例化就直接落到已有的四条命令上，宿主与协议不用再动。

剩下这几条创建入口的返回值列在这里备查：七条创建（含 `newIntersectionFunctionTableWithDescriptor:`）返回 nil，`accelerationStructureSizesWithDescriptor:` 返回 `{0,0,0}`，堆上的两个 size/align 返回 `{0,0}`。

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
5. **有的只差最后一环。** 光线追踪属于这一类：宿主 Vulkan 后端（新增的 `rt_platform/acceleration.rs`）、四条线命令、宿主解码、客户机绑定，这四段都做完了；只差客户机侧一个 AS 对象类和 build 编码器，创建入口才不是 nil。

## 五、要继续往下做，各自缺什么

| 想补的能力 | 要动的地方 | 难点 |
| --- | --- | --- |
| Metal 4 光线追踪 | 只剩客户机侧：写 `MTLAccelerationStructure` 对象类 + `accelerationStructureCommandEncoder`（宿主 Vulkan 后端、四条线命令、解码、绑定都已完成） | 对象的 size/offset 语义要和 Vulkan 的 buffer 布局对齐；`MTLAccelerationStructureDescriptor` 的三角形/实例几何要翻译成 `build_triangles` / `build_instances` 的载荷 |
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
```

搜不到，就是那条能力在线上确实不存在；搜得到却还是被拒，就是"没写完"，第五节的表会告诉你缺在哪一层。
