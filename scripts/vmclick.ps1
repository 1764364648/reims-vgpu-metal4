param([int]$Gx = 495, [int]$Gy = 445, [int]$Gw = 992, [int]$Gh = 608)

Add-Type -AssemblyName System.Windows.Forms

$src = @'
using System;
using System.Runtime.InteropServices;
public class W32 {
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT lpPoint);
  [DllImport("user32.dll")] public static extern IntPtr PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
}
'@
Add-Type -TypeDefinition $src

$p = Get-Process | Where-Object { $_.ProcessName -like '*qemu*' -and $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output 'NO_QEMU_WINDOW'; exit 1 }
$h = $p.MainWindowHandle
Write-Output ("PID=" + $p.Id + " TITLE=" + $p.MainWindowTitle)

$r = New-Object W32+RECT
[void][W32]::GetClientRect($h, [ref]$r)
$cw = $r.Right - $r.Left
$ch = $r.Bottom - $r.Top
Write-Output ("CLIENT=" + $cw + "x" + $ch)

$pt = New-Object W32+POINT
$pt.X = 0; $pt.Y = 0
[void][W32]::ClientToScreen($h, [ref]$pt)
Write-Output ("SCREEN_ORIGIN=" + $pt.X + "," + $pt.Y)

$px = [int]($Gx * $cw / $Gw)
$py = [int]($Gy * $ch / $Gh)
$lp = [IntPtr](($py -shl 16) -bor ($px -band 0xFFFF))
Write-Output ("CLICK_CLIENT=" + $px + "," + $py)

[void][W32]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 400
[void][W32]::PostMessage($h, 0x0200, [IntPtr]0, $lp)
Start-Sleep -Milliseconds 300
[void][W32]::PostMessage($h, 0x0201, [IntPtr]1, $lp)
Start-Sleep -Milliseconds 150
[void][W32]::PostMessage($h, 0x0202, [IntPtr]0, $lp)
Write-Output 'POSTED'
