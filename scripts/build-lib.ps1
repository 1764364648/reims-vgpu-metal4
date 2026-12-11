# 构建 reims-vgpu 宿主库（Windows，gnullvm 目标）。
# 用法：pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
param(
    [Parameter(Mandatory = $true)][string]$SrcDir,
    [string]$Msys = 'C:\msys64\clang64\bin',
    [string]$Cargo = 'C:\Users\Admin\.cargo\bin',
    [string]$Toolchain = 'nightly-2026-11-03-x86_64-pc-windows-gnullvm'
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $SrcDir)) { throw "源码目录不存在: $SrcDir" }
if (-not (Test-Path -LiteralPath $Msys)) { throw "找不到 MSYS2 clang64: $Msys" }
if (-not (Test-Path -LiteralPath $Cargo)) { throw "找不到 cargo 目录: $Cargo" }

# 默认 msvc 工具链会报 linker link.exe not found；必须是 gnullvm + MSYS2 的 lld。
$env:PATH = "$Msys;$Cargo;" + $env:PATH

Push-Location $SrcDir
try {
    & cargo "+$Toolchain" xtask dist
    if ($LASTEXITCODE -ne 0) { throw "构建失败，退出码 $LASTEXITCODE" }
}
finally {
    Pop-Location
}

$dist = Join-Path $SrcDir 'target\dist-vulkan'
$keep = @(
    'lib\libreims_vgpu.a',
    'lib\libreims_vgpu.dll',
    'lib\pkgconfig\reims-vgpu.pc',
    'include\reims_vgpu.h'
)
foreach ($f in $keep) {
    $p = Join-Path $dist $f
    if (-not (Test-Path -LiteralPath $p)) { throw "产物缺失: $p" }
    $len = (Get-Item -LiteralPath $p).Length
    Write-Output ("OK  {0}  {1} B" -f $f, $len)
}

# ABI 自检：新的窗口比例与 scanout 回调面必须都在，否则 QEMU 编不过。
$h = Join-Path $dist 'include\reims_vgpu.h'
foreach ($needle in @('RVG_WINDOW_RATIO_STEP_MAX', 'ratio_width;', 'scanout_written;')) {
    if (-not (Select-String -LiteralPath $h -Pattern $needle -Quiet)) {
        throw "头文件缺 API 面: $needle（QEMU 会编不过）"
    }
}
Write-Output "ABI 检查通过：三个新增 API 面齐全"
