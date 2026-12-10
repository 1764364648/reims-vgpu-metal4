param([string]$Cmd = 'query-status', [string]$Socket = 'C:\Users\Admin\AppData\Local\Temp\reims-ctl\be13bdc70179c841.qmp')

$ep = [System.Net.Sockets.UnixDomainSocketEndPoint]::new($Socket)
$s = [System.Net.Sockets.Socket]::new([System.Net.Sockets.AddressFamily]::Unix, [System.Net.Sockets.SocketType]::Stream, [System.Net.Sockets.ProtocolType]::Unspecified)
$s.ReceiveTimeout = 15000
$s.Connect($ep)

$buf = ''
$deadline = (Get-Date).AddSeconds(15)
function Pump {
    param($sock, [ref]$acc)
    $tmp = New-Object byte[] 65536
    while ((Get-Date) -lt $deadline) {
        try { $n = $sock.Receive($tmp) } catch { return $false }
        if ($n -le 0) { return $false }
        $acc.Value += [Text.Encoding]::UTF8.GetString($tmp, 0, $n)
        return $true
    }
    return $false
}

# drain greeting
Pump $s ([ref]$buf) | Out-Null
while ($buf -notmatch '"QMP".*\}\s*$' -and $buf.TrimEnd() -notmatch '\}$') {
    if (-not (Pump $s ([ref]$buf))) { break }
}
Write-Output "GREETING: $buf"

$s.Send([Text.Encoding]::UTF8.GetBytes("{`"execute`":`"qmp_capabilities`"}`r`n")) | Out-Null
Start-Sleep -Milliseconds 300
$buf = ''
Pump $s ([ref]$buf) | Out-Null
Write-Output "CAPS: $buf"

$s.Send([Text.Encoding]::UTF8.GetBytes($Cmd + "`r`n")) | Out-Null
$buf = ''
1..8 | ForEach-Object {
    if (Pump $s ([ref]$buf)) { Start-Sleep -Milliseconds 200 }
}
Write-Output "RESP: $buf"
$s.Close()
