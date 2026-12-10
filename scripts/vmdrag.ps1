param([int]$X1 = 50, [int]$Y1 = 35, [int]$X2 = 600, [int]$Y2 = 100, [int]$Gw = 992, [int]$Gh = 608)

$src = @'
using System;
using System.Runtime.InteropServices;
public class W32D {
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);
  [DllImport("user32.dll")] public static extern IntPtr PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
'@
Add-Type -TypeDefinition $src

$p = Get-Process | Where-Object { $_.ProcessName -like '*qemu*' -and $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output 'NO_QEMU_WINDOW'; exit 1 }
$h = $p.MainWindowHandle
$r = New-Object W32D+RECT
[void][W32D]::GetClientRect($h, [ref]$r)
$cw = $r.Right - $r.Left
$ch = $r.Bottom - $r.Top

function Lp([int]$gx, [int]$gy) {
  $px = [int]($gx * $cw / $Gw)
  $py = [int]($gy * $ch / $Gh)
  return [IntPtr](($py -shl 16) -bor ($px -band 0xFFFF))
}

[void][W32D]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 300
[void][W32D]::PostMessage($h, 0x0200, [IntPtr]0, (Lp $X1 $Y1))
Start-Sleep -Milliseconds 200
[void][W32D]::PostMessage($h, 0x0201, [IntPtr]1, (Lp $X1 $Y1))
Start-Sleep -Milliseconds 150
for ($i = 1; $i -le 8; $i++) {
  $gx = [int]($X1 + ($X2 - $X1) * $i / 8)
  $gy = [int]($Y1 + ($Y2 - $Y1) * $i / 8)
  [void][W32D]::PostMessage($h, 0x0200, [IntPtr]1, (Lp $gx $gy))
  Start-Sleep -Milliseconds 120
}
[void][W32D]::PostMessage($h, 0x0202, [IntPtr]0, (Lp $X2 $Y2))
Write-Output ("DRAG " + $X1 + "," + $Y1 + " -> " + $X2 + "," + $Y2)
