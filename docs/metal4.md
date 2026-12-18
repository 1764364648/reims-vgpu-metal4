Languages: **中文** · [English](metal4.en.md) · [日本語](metal4.ja.md) · [한국어](metal4.ko.md) · [Deutsch](metal4.de.md) · [Español](metal4.es.md) · [Français](metal4.fr.md)

# 这台设备上的 Metal 4

客户机现在报 `Metal Support: Metal 4`，Geekbench 6 的 Metal 计算项也能跑。上游的设备对 `MTLGPUFamilyMetal4`（5002）和它那套 `MTL4` API 都回答"不支持"，所以 Metal 自己的支持行只会显示 Metal 3。把它打开动了三处，每处在源码里都有注释写明怎么撤回。

## 1. 宿主的家族表

`crates/reims-vgpu/src/graphics/device_info.rs` 的 `lane()`：

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` 就是 5002，常量定义在 `lane()` 上方三行处。这是客户机创建设备时读的那份 device-info blob：客户机问宿主这台设备声称支持哪些家族，这里改的就是宿主的回答。

## 2. 客户机的 `supportsFamily:`

`guest/bundle/src/RgfxMetalDevice.mm` 的 `-supportsFamily:`：

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

其他家族一律沿用宿主的回答。

## 3. Metal 4 的那几个对象本身

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` 在本设备已有的线协议之上实现了 `MTL4` 的几个类，目的是让"先申请 Metal 4、随后真的拿来用"的客户端拿到能工作的对象，而不是 nil：

| Metal 4 类 | 背后靠什么实现 |
| --- | --- |
| `RgfxMTL4Allocator` | 命令分配器，架在经典 command buffer 的内存之上 |
| `RgfxMTL4CommandBuffer` | 录制进一个经典 `MTLCommandBuffer`（`-rgfxClassicBuffer`），再由它提交（`-rgfxSubmit`） |
| `RgfxMTL4Queue` | 驱动这些 buffer 的队列 |
| `RgfxMTL4ArgumentTable` | 把 Metal 4 的绑定按"名字"保存（一个 GPU 地址、一个资源 ID），编码器再把名字解析回线协议实际绑定的对象 |
| `RgfxMTL4ComputeEncoder` | 驱动经典 compute 编码器（`RgfxEncoder` 的 op 流） |
| `RgfxMTL4RenderEncoder` | 按 Metal 4 pass 描述符的附件搭一个 pass，交给经典 render 编码器执行 |

包（bundle）里仍然拒绝的部分，走 `metal4Refusal()`：`MTLDeviceErrorDomain`、code 1（`MTLDeviceErrorNotSupported`），文案 "Device does not support Metal 4."

- 光线追踪的构建编码器（`accelerationStructureCommandEncoder`；创建入口与 `MTLAccelerationStructure` 对象类已实现）
- 函数指针
- 布局对象形式的参数缓冲（`kArgumentLayouts`）

**读注释时注意。** `RgfxMetalDevice.mm` 里那段注释还写着 Metal 4 的成员"仍是包里的桩（nil 或一个 NSError，只记一次日志）"；但紧挨着它的另一个文件已经用经典编码器实现了真正的适配层。**以代码为准，那句注释是更早写的。** 如果 Metal 4 出问题，该查的是上面这些适配层，而不是某个返回 nil 的桩。

哪几个类是"真实现"、哪些入口直接返回 nil、哪些接受但不做事，以及每条为什么做不到（是线上没有命令、宿主没有后端，还是 Apple 的私有对象才有的语义），见 [metal4-unimplemented.md](metal4-unimplemented.md)。

## 4. 真四代执行路径（不只是门面）

上面三处让"支持"成立、让 `MTL4` 的类不再是 nil。真正让"四代语义"成立的是 wire 上的四个 op：宿主不是把 selector 翻译回三代 API，而是按四代语义执行。

| 四代 op | 客机发什么 | 宿主怎么做 |
| --- | --- | --- |
| allocator reset | `RGFX_OP_MTL4_ALLOCATOR_RESET` | 回收这一代的命令池，生命周期显式化 |
| `setArgumentTable:atIndex:`（compute） | `RGFX_OP_MTL4_SET_ARGUMENT_TABLE`，stage=Compute | `compute::bind_table_slot`：resource_id → 地址 → 地址区间（带 delta）→ 对象，四级解回对象后落成经典 compute 绑定 |
| `setArgumentTable:atStages:`（render） | 同一个 op，stage=Render，`length` 字段里放 `MTLRenderStages` 位掩码（Vertex=1 / Fragment=2） | `render::bind_table_slot`：按位掩码逐阶段合成经典 vertex / fragment 的 buffer、texture、sampler 绑定 |
| timeline signal / wait | `RGFX_OP_MTL4_TIMELINE_SIGNAL` / `_WAIT` | 映射成 event signal / wait，真按时序同步 |

按地址反查对象靠宿主新加的区间表：四个 buffer 创建分支（`BUFFER_CREATE`、`BUFFER_OVER_HOST_MEMORY`、`BUFFER_OVER_PAGES`、`BUFFER_AT_OFFSET`）统一登记 `base → (end, obj_id)`。所以"在 heap 里开个小 buffer，再把它的地址塞进 argument table"这种用法也能解出对象——这正是纯按 resource_id 查表做不到的情况。

两道 A/B 探针在干净宿主 + 客机 bundle 重装后实测：

```
compute:  A/B status=4  first=1 second=2 mismatch=0
          SUMMARY classic=OK table=OK
render :  A encoder=y classic-render on MTL4 status=4
          centre BGRA=0,0,200,255 red=200 want=200 OK
          B table=y encoder=y status=4 red=200 want=200 OK
          SUMMARY render-classic=OK render-table=OK
```

render 探针的颜色不是写死的：fragment 从 argument table 绑的 buffer 里读 `v[1]&0xFF`，所以 `red=200` 说明表槽位真的落到了 GPU 绑定上，而不是走了一条空转发。
## 怎么确认生效

客户机里执行：

```sh
system_profiler SPDisplaysDataType          # Metal Support: Metal 4
./mtl4family                                # supportsFamily Metal4 (5002) = YES
./mtl4probe3                                # compute: SUMMARY classic=OK table=OK
./mtl4render                                # render:  SUMMARY render-classic=OK render-table=OK
```

`Metal Support: Metal 4` 就说明开关生效了。只要客户机的 Metal 起来了，Geekbench 6 的 GPU 页就会在 GPU API 列表里列出 `Metal`。这台机器在 Metal 4 下跑出的分数见 [benchmarks-windows/results.md](benchmarks-windows/results.md)。

## 怎么撤回

把上面两处编辑撤掉（`Some(true)` 改回 `Some(false)`，删掉判断 `5002` 的那段），设备就回到上游的回答：Metal 3，Metal 4 的那几个类也恢复成原来的拒绝。对于从没申请过 Metal 4 的客户端，`RgfxMetalDevice+Unsupported.mm` 里的适配层等于闲置。

## 这不是什么

这不是给 Apple 的驱动打补丁，也不是绕开许可：设备是虚拟的，宿主管了能力查询，客户机的 Metal 框架就信了。改动落在设备自己的代码里，客户机那几个 `MTL4` 类是本项目自己的 ObjC++。
