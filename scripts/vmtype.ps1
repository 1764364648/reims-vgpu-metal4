param([string]$Text = '', [string]$Shot = 'C:/Users/Admin/AppData/Local/Temp/ty.ppm')
$Socket = 'C:\Users\Admin\AppData\Local\Temp\reims-ctl\be13bdc70179c841.qmp'
$ep = [System.Net.Sockets.UnixDomainSocketEndPoint]::new($Socket)
$s = [System.Net.Sockets.Socket]::new([System.Net.Sockets.AddressFamily]::Unix, [System.Net.Sockets.SocketType]::Stream, [System.Net.Sockets.ProtocolType]::Unspecified)
$s.Connect($ep)

function Recv([int]$ms = 1200) {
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
    Start-Sleep -Milliseconds 150
    return Recv 1500
}

Recv 3000 | Out-Null
Send-Raw '{"execute":"qmp_capabilities"}' | Out-Null

$map = @{
    ' ' = @('spc'); '/' = @('slash'); '.' = @('dot'); '-' = @('minus'); '_' = @('shift','minus');
    ':' = @('shift','semicolon'); '~' = @('shift','grave'); '\' = @('backslash'); "'" = @('apostrophe');
    '(' = @('shift','parenleft'); ')' = @('shift','parenright'); '*' = @('shift','8'); '?' = @('shift','slash');
    '!' = @('shift','1'); '"' = @('shift','apostrophe'); ',' = @('comma'); ';' = @('semicolon'); '=' = @('equal');
}

function KeySeq([string[]]$keys) {
    $evs = @()
    if ($keys.Count -eq 1) {
        $evs += @{ type = 'key'; data = @{ down = $true; key = @{ type = 'qcode'; data = $keys[0] } } }
        $evs += @{ type = 'key'; data = @{ down = $false; key = @{ type = 'qcode'; data = $keys[0] } } }
    } else {
        $mod = $keys[0]
        $k = $keys[1]
        $evs += @{ type = 'key'; data = @{ down = $true; key = @{ type = 'qcode'; data = $mod } } }
        $evs += @{ type = 'key'; data = @{ down = $true; key = @{ type = 'qcode'; data = $k } } }
        $evs += @{ type = 'key'; data = @{ down = $false; key = @{ type = 'qcode'; data = $k } } }
        $evs += @{ type = 'key'; data = @{ down = $false; key = @{ type = 'qcode'; data = $mod } } }
    }
    $j = (@{ execute = 'input-send-event'; arguments = @{ events = $evs } } | ConvertTo-Json -Depth 8 -Compress)
    Send-Raw $j | Out-Null
    Start-Sleep -Milliseconds 130
}

foreach ($c in $Text.ToCharArray()) {
    $ch = [string]$c
    if ($ch -cmatch '^[a-z0-9]$') { KeySeq @($ch) }
    elseif ($ch -cmatch '^[A-Z]$') { KeySeq @('shift', $ch.ToLower()) }
    elseif ($map.ContainsKey($ch)) { KeySeq $map[$ch] }
    else { }
}

Start-Sleep -Seconds 1
Send-Raw ('{"execute":"screendump","arguments":{"filename":"' + $Shot + '"}}') | Out-Null
$s.Close()
Write-Output "TYPED=$Text"
