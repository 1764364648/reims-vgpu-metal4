# 测试方法与宿主清理

## 1. 启动虚拟机

宿主执行 `launch-qemu.cmd`，关键参数：

```
-machine q35,accel=whpx
-cpu Skylake-Client-noTSX-IBRS,... model-id="AMD Ryzen 5 9600X 6-Core Processor"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0 -device virtio-net-pci,mac=52:54:00:23:fc:59
```

> 注意：当前启动参数里**没有任何共享目录**（无 virtiofs / 9p），guest 与宿主之间只能用网络交换文件。

## 2. 准备 Geekbench

```bash
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# 期望 Content-Length = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

官方站点 `geekbench.com/download/mac/` 在部分网络环境下返回 403，走 CDN 直链更稳。

## 3. 绕过首次启动的两个框

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # 应能看到 AgreedToEULA = 1
```

仍有欢迎/许可窗口时，点 **Later** 使用免费版即可，不影响出分。

## 4. 切 Metal 并跑分

1. 在界面里进入 GPU 页，`GPU API` 从 `OpenCL` 切成 `Metal`。
2. 点 `Run GPU Benchmark`。
3. 命令行等价方式：

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

单次约 60 秒，结束日志形如：

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 5. 宿主清理（第二次跑分前）

```powershell
# 桌面安卓子系统
sc.exe stop DsaHost
sc.exe config DsaHost start= demand

# MuMu 远程服务（需管理员上下文）
sc.exe stop MuMuRemoteService
sc.exe config MuMuRemoteService start= demand
```

普通权限对 LocalSystem 服务会报 `Cannot access dependent services`，必须以管理员身份执行。清理后 `vmmemDSA` 进程应消失，`Get-Process *MuMu*` 应为空。

其他条件：

- 不运行浏览器、游戏、视频播放
- 电源计划切高性能
- 虚拟机启动后空转 1–2 分钟降温

## 6. 界面操作的已知坑

| 现象 | 处理 |
| --- | --- |
| QMP `screendump` 只截到壁纸 | guest 处于锁屏，先解锁（`CGSSessionScreenIsLocked` 查状态） |
| QMP `input-send-event` 鼠标（绝对/相对/按键）返回 success 但界面无反应 | 改用宿主窗口 `PostMessage` 注入 `WM_MOUSEMOVE` / `WM_LBUTTONDOWN` / `WM_LBUTTONUP`，lParam = (y<<16)\|x，客户区坐标与 guest 帧缓冲 1:1 |
| QMP 键盘一次发 30 个键会丢失 | 逐键发送，间隔约 120ms |
| Geekbench 许可框 `esc`/`tab` 关不掉 | 必须用鼠标点 `Later` |
