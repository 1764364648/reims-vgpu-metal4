# QMP driver over QEMU's unix socket: screendump, key injection, and the pause
# between them. QEMU's QMP socket path comes from -Socket (or $env:QVMSOCK); the
# guest's own password is never in this file.
#
#   .\qmpseq.ps1 -Socket <qmp.sock> -Shot out.ppm            # a screenshot
#   .\qmpseq.ps1 -Socket <qmp.sock> -Mode keys -Keys ret,esc # keys by qcode
#   .\qmpseq.ps1 -Socket <qmp.sock> -Mode type -Text "<pw>"  # type ASCII text
param(
    [string]$Mode = 'shot',
    [string]$Shot = "$env:TEMP\q.ppm",
    [string]$Text = '',
    [string]$Keys = 'esc',
    [string]$Socket = $env:QVMSOCK
)

if (-not $Socket) { throw 'Pass -Socket <path to QEMU''s QMP unix socket>, or set $env:QVMSOCK.' }
if (-not (Test-Path -LiteralPath $Socket)) { throw "QMP socket not found: $Socket" }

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

# One key at a time, 120 ms apart: batching 30 or more loses keys.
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
