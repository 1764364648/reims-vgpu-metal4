# 重启虚拟机并保留编译缓存。
# 路径按自己机器改：$bin、$exePath、$ocPath、$cacheBak。
$ErrorActionPreference = 'Continue'
Get-Process qemu-system-x86_64 -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 9

$rt = Join-Path $env:LOCALAPPDATA 'reims-vgpu\reims-vgpu-rt'
$cacheBak = 'D:\ReimsGo\gwork\rt-cache-backup'
$stampFile = Join-Path $env:LOCALAPPDATA 'reims-vgpu\rt-stamp.txt'
$exePath = 'D:\ReimsGo\rv-src\reims-vgpu-master\build\qemu\qemu-system-x86_64.exe'
$ocPath = 'D:\ReimsVMs\mac\opencore.qcow2'
$stampNow = ((Get-Item $ocPath).LastWriteTimeUtc.ToString('o'))
$stampOld = if (Test-Path $stampFile) { (Get-Content $stampFile -Raw).Trim() } else ''

# 版本没变：保留 rt 目录，顺手刷新备份。
if ((Test-Path $rt) -and ($stampOld -eq $stampNow)) {
    Write-Output "keep-rt-cache"
    New-Item -ItemType Directory -Force -Path (Join-Path $cacheBak 'stages') | Out-Null
    Copy-Item (Join-Path $rt 'stages\*') (Join-Path $cacheBak 'stages') -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem $rt -Filter 'pipelines-*' -File -ErrorAction SilentlyContinue | Copy-Item -Destination $cacheBak -Force
    Write-Output "backed-up-cache"
} elseif (Test-Path $rt) {
    # 版本变了：旧目录挪开，缓存从备份恢复。
    $dest = Join-Path $env:LOCALAPPDATA 'reims-vgpu\rt-old-75'
    if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
    Move-Item $rt $dest -Force
    Write-Output "moved-rt"
    if (Test-Path (Join-Path $cacheBak 'stages')) {
        New-Item -ItemType Directory -Force -Path (Join-Path $rt 'stages') | Out-Null
        Copy-Item (Join-Path $cacheBak 'stages\*') (Join-Path $rt 'stages') -Recurse -Force -ErrorAction SilentlyContinue
        Get-ChildItem $cacheBak -Filter 'pipelines-*' -File -ErrorAction SilentlyContinue | Copy-Item -Destination $rt -Force
        Write-Output "restored-cache"
    }
} else {
    Write-Output "no-rt-dir"
    if (Test-Path (Join-Path $cacheBak 'stages')) {
        New-Item -ItemType Directory -Force -Path (Join-Path $rt 'stages') | Out-Null
        Copy-Item (Join-Path $cacheBak 'stages\*') (Join-Path $rt 'stages') -Recurse -Force -ErrorAction SilentlyContinue
        Get-ChildItem $cacheBak -Filter 'pipelines-*' -File -ErrorAction SilentlyContinue | Copy-Item -Destination $rt -Force
        Write-Output "restored-cache-from-none"
    }
}
Set-Content -NoNewline -Path $stampFile -Value $stampNow

# 替换 exe 与 helper，再启动。
$bin = 'C:\Users\Admin\.local\share\reims-ctl\qemu\20261211-1140-retry2\bin'
Copy-Item $exePath (Join-Path $bin 'qemu-system-x86_64.exe') -Force
Copy-Item 'D:\ReimsGo\rv-src\reims-vgpu-master\target\dist-vulkan\bin\reims-vgpu-compile.exe' (Join-Path $bin 'reims-vgpu-compile.exe') -Force
Write-Output "copied"
Start-Process cmd.exe -ArgumentList '/c','D:\ReimsGo\launch-qemu-defer.cmd'
Start-Sleep 105
Get-Process qemu-system-x86_64 | Select-Object Id, StartTime | Format-List
