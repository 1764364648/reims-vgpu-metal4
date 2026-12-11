# 构建与发布方法

本仓库只放源码补丁与文档。二进制不进 git：单个产物 179 MB 到 295 MB，git 不适合承载。

## 工具链（本机验证过）

- Rust `nightly-2026-11-03`，Windows 出货目标 `x86_64-pc-windows-gnullvm`（见 `rust-toolchain.toml`）
- `C:\msys64\clang64\bin` 必须在 PATH，提供 `clang`、`lld`、`ninja`、`meson`
- 默认 msvc 工具链不行，报 `linker link.exe not found`

## 一、编宿主库

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

产物在 `target\dist-vulkan\`：`lib\libreims_vgpu.a`（295,011,564 B）、`lib\libreims_vgpu.dll`（179,436,544 B）、`include\reims_vgpu.h`、`lib\pkgconfig\reims-vgpu.pc`。

## 二、编 QEMU（源码零改动）

QEMU 侧不用改代码：`hw/display/reims-graphics-pci.c` 用的就是 pkg-config 指向的 `reims_vgpu.h`。库头带上窗口比例与 scanout 回调这几个面，它就编得过。

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

两个坑：

- `-Werror` 会在 `util/rcu.c` 的 `atfork_depth set but not used` 卒，必须 `--disable-werror`
- 全量 `ninja` 会停在 `tests/qtest/pflash-cfi01-test.c` 的 Windows `pread` 未声明，与主程序无关；只编 exe 目标即可

## 三、ABI 注意（重要）

`RvgGraphicsCallbacks` 与 `RvgWindowConfig` 都用 `struct_size` 作版本守卫。本版新增三个面：

- `RVG_WINDOW_RATIO_STEP_MAX`（256）
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written`（`RvgGraphicsScanoutWrittenFn`）

所以库与 QEMU 必须用同一份 `reims_vgpu.h` 成对替换，否则尺寸不一致会在创建时被拒。

## 四、二进制发布

走 GitHub Release 附件，不进 git：`libreims_vgpu.a`（静态链接 QEMU 用）、`libreims_vgpu.dll`、`qemu-system-x86_64.exe`（255,746,048 B）。

## 五、客户机驱动安装

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

装完 `cmp -s` 校验。unsigned 也能加载（对该系统路径 `codesign` 报 `Operation not permitted`）。
## 六、一键脚本

上面两节固化成脚本，已在本机实跑验证：

- `scripts/build-lib.ps1` —— 设 PATH、`xtask dist`、校验四个产物、检查头里三个新增 API 面
- `scripts/build-qemu.sh` —— 检查 ABI、配 configure（带 `--disable-werror`）、只编 exe 目标

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

验证输出：库 `OK lib\libreims_vgpu.a 295011564 B` 等四行；QEMU `ABI 检查通过`、`ninja: no work to do`、`255746048 B` exe。

## 七、2026-12-12 取入上游的窗口比例实现

上游有两条我们只抄了声明、没有实现的东西，这次把真实现拿了进来：

- 窗口按整步比例保留：上游 `de3b20bd`（32 个文件、+2,879 行）。取入的是该提交那一刻的树，共 38 个文件；`crates/reims-vgpu-window` 的几何、原生各后端、`shape_checks` 都换了。
- 启动扫描按脏写重画：上游 `ddf1b04f` 的实现在 `de3b20bd` 的树里**不存在**（两条分支，后者没合进前者）。所以这次只保留了 `scanout_written` 的声明（`reims_vgpu.h` 397 行、`graphics.rs` 333 行），供 QEMU 编译与建回调用，宿主侧的重画逻辑仍是空的。

取入时踩到的两处：

1. `reims-vgpu-window/src/lib.rs` 里 `mod icon;` 找不到文件——图标模块是上游 12-08 晚上才加的，配套取了 `src/icon.rs` 与 `icon/*.png`。
2. `crates/reims-vgpu/src/graphics.rs` 若直接取 `de3b20bd` 版，会引用我们树里还没有的 `refused::Cause`、`limit_host_memory`、`Pool::new(guest_ram)`（那是 12-08 22:31 之后的内存改动），编不过。最终取 `8b6ad7bb`（12-07 17:13）那一版：`copy_counts` 已有、内存改动还没来，编得过。`graphics/tests.rs` 同版。

验证（换掉运行目录的 exe 后，在同一台 macOS 客户机重编并跑）：

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

库产物：`libreims_vgpu.a` 295,267,008 B、`libreims_vgpu.dll` 179,622,400 B、`reims_vgpu.h` 76,896 B；QEMU 重链 255,936,512 B。
