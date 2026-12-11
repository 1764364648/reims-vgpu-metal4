# 走 QEMU unix socket 的 QMP 驱动：截图、注入按键，以及两次之间的停顿。
# QMP socket 路径由 -Socket（或 $env:QVMSOCK）传入；客户机里的密码不会出现在这个文件里。
#
#   .\qmpseq.ps1 -Socket <qmp.sock> -Shot out.ppm            # 截图
#   .\qmpseq.ps1 -Socket <qmp.sock> -Mode keys -Keys ret,esc # 按 qcode 逐键发送
#   .\qmpseq.ps1 -Socket <qmp.sock> -Mode type -Text "<pw>"  # 输入 ASCII 文本
param(
    [string]$Mode = 'shot',
    [string]$Shot = "$env:TEMP\q.ppm",
    [string]$Text = '',
    [string]$Keys = 'esc',
    [string]$Socket = $env:QVMSOCK
)

if (-not $Socket) { throw '请用 -Socket <QEMU 的 QMP unix socket 路径> 传入，或设置 $env:QVMSOCK。' }
if (-not (Test-Path -LiteralPath $Socket)) { throw "找不到 QMP socket：$Socket" }

$ep = [System.Net.Sockets.UnixDomainSocketEndPoint]::new($Socket)
$s = [System.Net.Sockets.Socket]::new([System.Net.Sockets.AddressFamily]::Unix, [System.Net.Sockets.SocketType]::Stream, [System.Net.Sockets.ProtocolType]::Unspecified)
$s.Connect($ep)

function Recv([int]$ms = 1500) {
    $s.ReceiveTimeout = $ms
    $tmp = New-Object byte[] 65536
    $out = ''
    try {
        while ($true) {
            $n = $s.Receive($tmp)
            if ($n -le 0) { break }
            $out += [Text.Encoding]::UTF8.GetString($tmp, 0, $n)
            if ($out -match '}\s*$') { break }
        }
    } catch { }
    return $out
}

function Send-Raw([string]$json) {
    $s.Send([Text.Encoding]::UTF8.GetBytes($json + "`r`n")) | Out-Null
    Start-Sleep -Milliseconds 200
    return Recv 2000
}

Recv 3000 | Out-Null
Send-Raw '{"execute":"qmp_capabilities"}' | Out-Null

# 一次只发一个键，间隔 120ms：一次塞 30 个以上会丢键。
function Key([string]$k) {
    $ev = @{ execute = 'input-send-event'; arguments = @{ events = @(
        @{ type = 'key'; data = @{ down = $true; key = @{ type = 'qcode'; data = $k } } },
        @{ type = 'key'; data = @{ down = $false; key = @{ type = 'qcode'; data = $k } } }
    ) } }
    $j = $ev | ConvertTo-Json -Depth 8 -Compress
    Send-Raw $j | Out-Null
    Start-Sleep -Milliseconds 120
}

switch ($Mode) {
    'clear' { 1..16 | ForEach-Object { Key 'backspace' } }
    'type' { foreach ($c in $Text.ToCharArray()) { Key ([string]$c).ToLower() } }
    'ret' { Key 'ret' }
    'keys' { foreach ($k in $Keys.Split(',')) { Key $k } }
}

Start-Sleep -Seconds 2
$shotCmd = '{"execute":"screendump","arguments":{"filename":"' + $Shot + '"}}'
Send-Raw $shotCmd | Out-Null
$s.Close()
Write-Output "MODE=$Mode OK"
