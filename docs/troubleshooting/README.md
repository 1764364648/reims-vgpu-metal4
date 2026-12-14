# 出问题了怎么问：先把日志抓下来（最快三步）

**不用先描述现象，先给日志。** 有日志一眼能定位到哪一层（宿主 Vulkan 后端 / 线上协议 / 客户机驱动 / App 本身）；没有日志只能靠猜。下面三条按「最快」排，能全给就给全。

## 第一步：宿主侧日志（Windows，一条命令）

启动脚本本来就把 QEMU 的 stdout/stderr 重定向进 `D:\ReimsGo\qemu-launch.log`，所以日志一直在。要更细的驱动日志，启动前加一个环境变量再跑：

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 换成 trace 最全，但很大
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

把 `host-tail.log` 附上即可；如果从复现到出问题时间很短，直接给整个 `qemu-launch.log` 更好。

## 第二步：客户机侧日志（macOS，两条里选一条）

最省事、一个文件就能发的（需要管理员密码）：

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

只想看文字、不想打包：

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` 是单个文件，直接当附件发；`rgfx-client.log` 是纯文本，方便贴进正文。

## 第三步：跑的那条命令本身

任何渲染、探针、App 的复现命令，都在末尾加 `2>&1 | tee run.log`，日志和命令原文一起留下。像本仓库光追证明那样，一条命令就能同时给出「命令是什么」和「结果是什么」：

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## 发之前请顺手带上这四样，基本不用再追问

1. 配置：客户机里 `system_profiler SPDisplaysDataType` 的输出（GPU 名、Metal 版本、显存），宿主 CPU / 内存 / Windows 版本；
2. `host-tail.log` 或整个 `qemu-launch.log`；
3. `rgfx.logarchive` 或 `rgfx-client.log`；
4. 复现步骤：从开机到出问题的每一步命令，能缩到最小场景就缩（场景越小定位越快）。

有了这四样，绝大多数问题一次就能定位；缺了日志，只能靠反复试探，那是双方都最慢的路。
