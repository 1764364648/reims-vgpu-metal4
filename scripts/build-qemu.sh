#!/usr/bin/env bash
# 构建带 reims-vgpu 的 QEMU（Windows / MSYS2 CLANG64）。
# 用法（在 MSYS2 bash 里跑）：
#   /c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
# 可选环境变量：
#   QEMU_SRC     默认 /d/ReimsGo/_upstream/qemu-src
#   RV_DIST      默认 /d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan
#   QEMU_BUILD   默认 $QEMU_SRC/build-reims
#
# 说明：QEMU 源码不需要任何补丁。它通过 pkg-config 找 reims-vgpu，
# 用 dist 目录里的 reims_vgpu.h 编译，用 libreims_vgpu.a 静态链接。
set -euo pipefail

QEMU_SRC="${QEMU_SRC:-/d/ReimsGo/_upstream/qemu-src}"
RV_DIST="${RV_DIST:-/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan}"
QEMU_BUILD="${QEMU_BUILD:-$QEMU_SRC/build-reims}"

export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH="$RV_DIST/lib/pkgconfig"

[ -d "$QEMU_SRC" ] || { echo "找不到 QEMU 源码: $QEMU_SRC" >&2; exit 1; }
[ -f "$RV_DIST/lib/pkgconfig/reims-vgpu.pc" ] || {
    echo "找不到 pkgconfig: $RV_DIST/lib/pkgconfig/reims-vgpu.pc" >&2
    echo "先跑 scripts/build-lib.ps1 出 dist。" >&2
    exit 1
}
[ -f "$RV_DIST/include/reims_vgpu.h" ] || { echo "找不到 reims_vgpu.h" >&2; exit 1; }

# 头里必须有这一版新增的三个 API 面，否则 hw/display/reims-graphics-pci.c 会报未声明。
for needle in RVG_WINDOW_RATIO_STEP_MAX ratio_width scanout_written; do
    grep -q "$needle" "$RV_DIST/include/reims_vgpu.h" || {
        echo "头文件缺 API 面: $needle" >&2
        exit 1
    }
done
echo "ABI 检查通过：三个新增 API 面齐全"

if [ ! -f "$QEMU_BUILD/build.ninja" ]; then
    echo "配置 QEMU（$QEMU_BUILD）"
    mkdir -p "$QEMU_BUILD"
    cd "$QEMU_BUILD"
    # --disable-werror: util/rcu.c 的 atfork_depth 未使用会被 -Werror 拦死
    # --disable-docs / --disable-guest-agent: 少编无关目标
    ../configure \
        --target-list=x86_64-softmmu \
        -Dreims_vgpu=enabled \
        --disable-docs \
        --disable-guest-agent \
        --disable-werror
else
    cd "$QEMU_BUILD"
fi

# 只编主程序。全量 ninja 会停在 tests/qtest/pflash-cfi01-test.c 的 Windows pread 未声明。
ninja qemu-system-x86_64.exe

ls -l "$QEMU_BUILD/qemu-system-x86_64.exe"
echo "完成：$QEMU_BUILD/qemu-system-x86_64.exe"
