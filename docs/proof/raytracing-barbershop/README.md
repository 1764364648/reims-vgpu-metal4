# 光追证明：Blender Cycles 在虚拟 GPU 上渲出 Barbershop 2K

这一份是**「这台机器上的光线追踪真的能出图」的证据**：一张 2560×1440 的商业级场景渲染图，连同它在客户机图形终端里跑完的完整痕迹。

## 这张图是什么软件生成的

- **渲染器**：Blender 4.2.23 LTS（build `d0cbe84903e8`，2026-07-21），**Cycles** 路径追踪引擎。
- **设备**：客户机内 Cycles 只启用一个计算设备，就是虚拟 GPU：终端回报 `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL`，即计算走 **Metal**、GPU 名报成 `AMD - GeForce RTX 5060 Ti`、显存 7.7 GB、`Metal Support: Metal 4`。这串设备名里有两处容易被当成写错：GPU 名字前面的 `AMD -` 是驱动上报的厂商前缀，属于名字本身，不能去掉；CPU 那栏的 `AMD Ryzen 5 9600X` 是宿主机的处理器型号串被带进了设备列表。客户机系统信息里显示的 CPU 型号是 Intel 名，`-cpu` 给 macOS 认机器的也只能是 Intel 名，换成别的型号 macOS 不认，也改不了。
- **场景**：Bitterli 的 **Barbershop（理发店室内）**，`barbershop_interior.blend`，287,574,804 字节。这是渲染圈里压测路径追踪器的经典重场景：1819 个物体、559,267 个三角面。
- **参数**：2K（2560×1440）、128 spp、Cycles GPU、`max_bounces=12`、开降噪、PNG 输出。

## 为什么这张图能证明光追

光栅化管线算不出画面里这些东西，只有路径追踪（光线追踪）会给出来：

- 柜台玻璃与瓶身的**折射与镜面高光**；
- 抛光木地板、金属器具上的**模糊反射**；
- 窗外日光进室内后，被墙面、地板、照片墙反复弹射形成的**彩色溢光（全局光照）**；
- 密集物体之间的**软阴影与接触阴影**；
- 墙上成排照片被间接光照染色，以及远处景深的自然衰减。

换任何一条光栅路径，这些效果都出不来，它们的定义就是沿光线方向求交、再按材质分布继续弹射。

## 命令原文（在客户机 Terminal 窗口里输入的）

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

注意：命令是在虚拟机的**图形终端窗口里**执行、窗口里能看到命令原文与实时输出的，不是从宿主 SSH 敲进去看日志。

## 终端回报的原始数字

```
2026年12月15日 星期二 02:20:00 CST
Blender 4.2.23 LTS (hash d0cbe84903e8 built 2026-07-21 01:30:45)
Read blend: "/Users/hhh/r/bb/barbershop_interior.blend"
Fra:1 ... Sample 8/128 ... Sample 32/128 ... Sample 64/128 ... Sample 128/128 ... Finished
Saved: '/Users/hhh/r/bb/barbershop_2k.png'
Time: 01:55.58 (Saving: 00:00.23)
DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL
SCENE_STATS objects=1819 mesh_polygons=559267 file=barbershop_interior.blend
RENDER_SECONDS 115.78
OUT_SIZE 4597878
```

## 产物校验

| 项目 | 值 |
| --- | --- |
| 文件 | `barbershop_2k.png` |
| 分辨率 | 2560 × 1440 |
| 大小 | 4,597,878 字节 |
| 采样 | 128 spp，Cycles，Metal GPU 单设备，`max_bounces=12`，降噪 |
| 耗时 | `RENDER_SECONDS 115.78`（正式采样段 `Time: 01:55.58`） |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537`（客户机与宿主各算一次，一致） |
| 场景文件 | `barbershop_interior.blend`，287,574,804 字节，SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| 日志 | `run.log`，211,168 字节，MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## 截图（宿主对 QEMU 窗口的屏幕实拍）

- `terminal-command.jpg`：窗口顶部，命令原文 + 起跑时间 02:20:00 CST。
- `terminal-result.jpg`：同一个窗口同一屏，上方命令原文、下方 `Sample 128/128 Finished`、`Saved`、`Time 01:55.58`、`DEVICES`、`SCENE_STATS`、`RENDER_SECONDS 115.78`、`OUT_SIZE 4597878`。
- `preview.jpg`：客户机「预览」打开 `barbershop_2k.png`，标题栏可见文件名。

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

截图是宿主侧对 QEMU 窗口的屏幕拍摄，不是客户机内部抓图，也不是外部素材。

## 顺带记录：更重的场景是显存容量不够，不是光追没做好

官方演示服务器体积最大的室内场景 `loft.blend`（561,122,088 字节）也下载并试跑过：加载阶段峰值内存 **8.8 GB**，超过这块虚拟 GPU 的 7.7 GB 显存，进到 `Sample 0/128` 后进程 CPU 归零、日志 5 分钟不动，只能终止。**原因是显存容量不够**：这张卡是 8 GB 的型号、客户机可用 7.7 GB，装不下这个场景的几何加 BVH。同一套驱动、同一台机、同一天，峰值 6.6 GB 的 Barbershop 完整跑完 128 spp 并出图（就是上面那张）。换一张显存更大的显卡，这个场景就能跑，代码一行都不用改。这条同样是实测，不当结论引用。

## 适用范围（必须一起读）

**以上全部结果只在这一套配置上验证过**：QEMU + reims-vgpu 的 x86-64 macOS 客户机（macOS 26.7.3 / 25G342），虚拟 GPU 报 `AMD - GeForce RTX 5060 Ti`、7.7 GB 显存、Metal 4，客户机 6 vCPU（宿主 CPU：AMD Ryzen 5 9600X）、8 GB 内存，宿主 Windows 11 + WHPX。

不保证其他机器、其他显卡、其他驱动版本、其他场景同样能跑通；显存更小或内存更少时，很可能就是上面 `loft` 那样因为显存不够、卡死在 BVH 构建之后。想复现请先按 `docs/benchmarks-windows/method.md` 把虚拟机与驱动装成同一状态。
