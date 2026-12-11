# 跑分明细

公开口径只用 **Geekbench 7**（理由见文末「为什么公开数字只用 Geekbench 7」）。
下面的 Geekbench 6 段落保留为当时的记录，不与 GB7 混用。

## 本机两次实测

| 轮次 | 日期 | 条件 | Metal 分数 | 结果页 |
| --- | --- | --- | --- | --- |
| 1 | 2026-12-10 | 宿主日常负载 | 109,598 | https://browser.geekbench.com/v6/compute/7011772 |
| 2 | 2026-12-10 | 宿主重启后仅运行虚拟机 | 133,342 | https://browser.geekbench.com/v6/compute/7011889 |

增幅：`(133342 - 109598) / 109598 ≈ 21.7%`

## 结果页上的系统信息（第 2 次）

| 字段 | 值 |
| --- | --- |
| 分数类型 | Geekbench 6.5.0 for macOS AVX2 · Metal Score |
| Operating System | macOS 26.7.3 (Build 25G342) |
| Model | iMac (27-inch Retina Mid 2020) |
| Model ID | iMac20,1 |
| Motherboard | Acidanthera Mac-CFF7D910A743CAAF iMac20,1 |
| CPU | AMD Ryzen 5 9600X，1 Processor / 6 Cores，3.90 GHz |
| Cluster 1 | 6 Cores |
| L1 Instruction Cache | 32.0 KB × 6 |
| L1 Data Cache | 32.0 KB × 6 |
| 上传时间 | December 10 2026 02:20 PM |

## 苹果阵营对照（Geekbench 6 Metal）

| 芯片 | GPU 核心 | 分数 | 来源 |
| --- | --- | --- | --- |
| M5 | 10 | 78,872 / 78,113；Notebookcheck 均值 75,932（区间 74,568–77,007） | Geekbench 结果页 / Notebookcheck |
| M6 | 12 | 94,273（MacNerd，GB6.7.1）；96,729（Geekbench 库，GB6.5.0） | macnerd.xyz / browser.geekbench.com |
| M5 Pro | 20 | 135,924（官方均值）；137,187（Notebookcheck） | Geekbench / Notebookcheck |
| M5 Max | 32 | 193,938–195,085 | Geekbench 结果页 |
| M5 Max | 40 | 222,275 / 219,787 | Geekbench 结果页 |

## 不要混用的数据

- **Geekbench 7**：M6 GPU Metal 80,624 / 89,613；M5 Pro 137,117；M6 OpenCL 57,560。版本不同，不能和 GB6 放同一张表。
- **OpenCL vs Metal**：原生 Windows 上 5060 Ti 的 GB6 OpenCL 为 146,658 / 165,722 / 162,519（16GB 均值约 148,626，8GB 均值约 141,028）。同一张卡、不同 API，仅作量级参考。
- 首发媒体片段里的 Vulkan 140,147 / OpenCL 146,234 同样不可直接对标。

## 已知缺口

- 第 2 次结果的完整硬件/GPU 子项尚未逐项抄录。
- 未跑 CPU 单项（Geekbench CPU 与 Metal 是两条独立流水线）。

## Geekbench 7 Metal（2026-12-11）

同一台机（Ryzen 5 9600X，WHPX，macOS 26.7.3 25G342 / iMac20,1，8 GB，6 vCPU，2560×1440），同一构建，`-M q35,sata=off,pic=off`：

| 条件 | Metal 分数 |
| --- | --- |
| 基线（原始启动参数） | 109,846（[结果页](https://browser.geekbench.com/v7/gpu/488899)） |
| 基线 + `REIMS_MAC_SINGLE_ROUND=1` | 111,130 / 110,372 / 110,107 |
| 基线 + 同上重跑 | 108,852 |
| `pic=off` | 110,309 / 111,043 / 111,029 / 111,201 / 111,420 / 111,486（均值 111,081） |
| `pic=off` + 8 vCPU | 111,504 / 109,912 |

同代码全部样本 108,852–111,504，噪声带约 ±1.1%。

苹果阵营对照（Geekbench 7 Metal）：M5 Pro 20 核 141,336；MBP16（18 核）138,052；MBP14（15 核）125,833；M6 80,624；M4 10 核 54,630；M5 Max 235,302。GB7 的 100,000 分约等于原生 RTX 4060。

跑分窗口内的运行时数据（判定瓶颈用）：GPU 只忙 10–11%，`presents` 3.7–7.1/s，`waits ≥ 5 ms` 一条都没有，客户机 vCPU 39–64%，我们自己的代码只占 4–14%。即分数受限于客户机里 macOS 的 Metal 栈（PSO/着色器编译与命令编码），不是宿主侧的退出、中断或呈现路径。

## 当天收尾的四个数

同一构建、同一启动参数，从早到晚：

| 条件 | Metal 分数 | 说明 |
| --- | --- | --- |
| 基线（`-M q35,sata=off,pic=off`，6 vCPU，`REIMS_MAC_SINGLE_ROUND=1`） | 113,939 | 当天的工作基线 |
| 配置层终态（同上） | 114,914 | 停止继续调参时的最高值 |
| 同一构建，不绑核 | **117,956** | 本机历史最高 |
| 全进程绑核 0x555 | 101,215 | 比不绑低 14.2%；掩码已还原为 4095 |

最后一行是反面证据，不是优化项：把 QEMU 全进程钉在 0x555 上，分数掉 14.2%，
说明这台机上绑核是净损失。117,956 是在**不绑核**的条件下测到的，
绑核只作为一次对照实验留在表里。

## 为什么公开数字只用 Geekbench 7

前一天跑过两次 Geekbench 6.5.0：宿主日常负载下 109,598，
宿主重启后只跑虚拟机 133,342。两次之间**没有任何代码改动**，
21.7% 的差距全部来自宿主当时的状态。这种数字读者无法复现，
拿它当发布成绩等于让结论依赖我这台机当天的运气。

Geekbench 7 换了个性质：同一构建、同一参数下，同代码样本落在
108,852–111,504，噪声带约 ±1.1%，可复现；当天的收尾样本
113,939 / 114,914 / 117,956 也都在这套构建上测出。所以这里只报 GB7，
把 GB6 的两个数留在文中并写明不能与 GB7 同表比较。

