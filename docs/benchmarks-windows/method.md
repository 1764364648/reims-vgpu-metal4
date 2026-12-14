Languages: **中文** · [English](method.en.md) · [日本語](method.ja.md) · [한국어](method.ko.md) · [Deutsch](method.de.md) · [Español](method.es.md) · [Français](method.fr.md)

# 安装、启动与测试方法

这份文档写给「拿到这个仓库、想自己装一台跑一遍」的人。装的部分只写最短路径，细节在 `docs/build.md`；跑的部分以 Geekbench 为例，给出可复现的命令。

## 0. 这套东西由三块组成

1. **宿主库** `libreims_vgpu.dll` / `libreims_vgpu.a` + 头文件 `reims_vgpu.h`：图形设备与 Vulkan 后端都在这里。
2. **QEMU**：源码零改动，只是链接上面那个库，认 `reims-graphics-pci` 这个设备。
3. **客户机驱动 bundle** `reims-graphics.bundle`：装进 macOS 客户机的系统路径，替换掉 Apple 的图形驱动。

三块必须成对：库和 QEMU 用同一份 `reims_vgpu.h` 编，bundle 用同一套 wire 协议，其中任何一块换了版本，另外两块都要跟着换（`docs/build.md` 第三节讲的 `struct_size` 版本守卫就是这件事）。

## 1. 安装：三步

### 1.1 编宿主库和 QEMU（宿主上做）

```powershell
# 宿主库：产物在 target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <你的 reims-vgpu 源码目录>
```

```bash
# QEMU：链接刚编出来的库，只编 exe
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

两个脚本会自己设 PATH、检查 ABI 面、校验产物大小。手写命令与踩过的坑（`--disable-werror` 是必须的）见 `docs/build.md` 第一、二节。

### 1.2 装客户机驱动（客户机里做）

```bash
cd <仓库>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s` 必须回 `SAME`。这个路径上 `codesign` 会报 `Operation not permitted`，unsigned 也能加载，不用管。

### 1.3 确认装好了

重启客户机后，宿主窗口里能出桌面、`系统信息` 里显卡不再是 Apple 的型号，就说明三块接上了。出不来时先看宿主日志（`qemu-launch.log`，路径见启动脚本里的重定向），再用 `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` 拉一次带信息的日志。

## 2. 启动虚拟机

启动参数已经固化在 `scripts/launch-qemu.cmd`，关键几项：

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**关于 CPU（重要）：**

- `-cpu` 里的型号名必须是 Intel 的（这里用 `Skylake-Client-noTSX-IBRS` 加一串特性位），macOS 才认这台机。**但这只是给系统看的型号，跟你自己的物理 CPU 无关**，别把自己的型号往这里填。
- **不要加 `model-id=…`**。加了以后客户机「关于本机」和跑分结果页会原样显示那串字符串，看起来像「这台虚拟机的 CPU 是 XX」，读起来会误导；原来那份启动脚本加过，现在已删掉。要写就写你自己机器的真名，别抄别人的。
- `-smp 6` 是「给客户机几个 vCPU」，按你的物理核心数改；这条会影响跑分，改了就重新测，别混着比。

其余参数（OVMF、OpenCore、盘、SMBIOS）都是让 macOS 能起来的最小集合，换成你自己的路径即可。当前参数里**没有共享目录**（无 virtiofs / 9p），客户机与宿主之间只能用网络交换文件。

## 3. 在客户机里装 Geekbench

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# 期望 Content-Length = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

官方站点 `geekbench.com/download/mac/` 在部分网络环境下返回 403，走上面的 CDN 直链更稳。装 Geekbench 7 同理，换链接里的版本号即可。

## 4. 绕过首次启动的两个框

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # 应能看到 AgreedToEULA = 1
```

仍有欢迎/许可窗口时，点 **Later** 使用免费版即可，不影响出分。

## 5. 怎么用：跑一次分

界面方式：

1. 进入 GPU 页，`GPU API` 从 `OpenCL` 切成 `Metal`。
2. 点 `Run GPU Benchmark`。

命令行等价方式：

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

单次约 60 秒，结束日志形如：

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. 结果怎么看，怎么拿出来

- **只认本机同一次构建、同一套启动参数下的数字**。换 vCPU 数、换 macOS 版本、换驱动版本都算换条件，不能混在一张表里比。
- **上传出来的结果页不能当硬件证据**：页面上的机型、CPU 名是按提交时客户机自己报的信息显示的，跟宿主真实硬件没有关系；公开引用时给分数和条件就够了。
- 客户机里没有共享目录，把图或日志取出来走网络（客户机开 ssh 或 scp），或者直接在宿主窗口截图。
- 一次跑完至少记录四样东西：分数、`-smp` 的值、驱动/QEMU 的版本、macOS 版本。
