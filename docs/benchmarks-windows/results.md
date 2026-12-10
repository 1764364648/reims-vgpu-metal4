# 跑分明细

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
