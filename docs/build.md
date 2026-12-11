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
