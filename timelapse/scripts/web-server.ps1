# ============================================================
#  Timelapse - servidor web (HttpListener, sem instalar nada)
#  Abre em http://<ip-da-maquina>:$WebPort/
#  Precisa rodar como Administrador ou como servico (install-web.ps1)
# ============================================================
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')

New-Item -ItemType Directory -Force -Path $VideosDir, $JobsDir, $LogDir, $FramesDir, $LiveDir | Out-Null
$LiveWanted = Join-Path $LiveDir 'wanted.txt'
$LogFile  = Join-Path $LogDir 'web.log'
$IndexHtml = Join-Path $Root 'web\index.html'
$ChunkBytes = 4MB   # tamanho maximo de cada pedaco de video enviado

function Write-Log([string]$msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}

# ---------- respostas ----------
function Send-Bytes($ctx, [byte[]]$bytes, [string]$type, [int]$status = 200) {
    $res = $ctx.Response
    $res.StatusCode = $status
    $res.ContentType = $type
    $res.Headers.Add('Cache-Control', 'no-store')
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
}
function Send-Text($ctx, [string]$text, [string]$type = 'text/plain; charset=utf-8', [int]$status = 200) {
    Send-Bytes $ctx ([Text.Encoding]::UTF8.GetBytes($text)) $type $status
}
function Send-Json($ctx, $obj, [int]$status = 200) {
    $json = ConvertTo-Json -InputObject $obj -Depth 6 -Compress
    Send-Text $ctx $json 'application/json; charset=utf-8' $status
}
function Send-File($ctx, [string]$path, [string]$type, [bool]$download = $false) {
    $res = $ctx.Response
    $len = (Get-Item -LiteralPath $path).Length
    $res.ContentType = $type
    $res.Headers.Add('Accept-Ranges', 'bytes')
    if ($download) {
        $res.Headers.Add('Content-Disposition', 'attachment; filename="' + [IO.Path]::GetFileName($path) + '"')
    }
    $start = [int64]0; $end = [int64]($len - 1)
    $range = $ctx.Request.Headers['Range']
    if ($range -and $range -match '^bytes=(\d*)-(\d*)$') {
        if ($Matches[1] -ne '') {
            $start = [int64]$Matches[1]
            if ($Matches[2] -ne '') { $end = [int64]$Matches[2] }
        } elseif ($Matches[2] -ne '') {
            $start = [math]::Max([int64]0, $len - [int64]$Matches[2])
        }
        if ($end -ge $len) { $end = $len - 1 }
        if ($start -gt $end) {
            $res.StatusCode = 416
            $res.Headers.Add('Content-Range', "bytes */$len")
            return
        }
        # pedacos limitados para nao travar o servidor enquanto um video toca
        if (($end - $start + 1) -gt $ChunkBytes) { $end = $start + $ChunkBytes - 1 }
        $res.StatusCode = 206
        $res.Headers.Add('Content-Range', "bytes $start-$end/$len")
    } else {
        $res.StatusCode = 200
    }
    $count = $end - $start + 1
    $res.ContentLength64 = $count
    # ReadWrite + Delete: o FFmpeg do ao vivo pode apagar/renomear enquanto o arquivo e enviado
    $fs = New-Object IO.FileStream($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
        [void]$fs.Seek($start, 'Begin')
        $buf = New-Object byte[] 262144
        $left = $count
        while ($left -gt 0) {
            $n = $fs.Read($buf, 0, [int][math]::Min($buf.Length, $left))
            if ($n -le 0) { break }
            $res.OutputStream.Write($buf, 0, $n)
            $left -= $n
        }
    } finally { $fs.Dispose() }
}

# ---------- dados ----------
function Get-DayNames {
    if (-not (Test-Path $FramesDir)) { return @() }
    return @(Get-ChildItem -Path $FramesDir -Directory |
             Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}$' } |
             Sort-Object Name -Descending | ForEach-Object { $_.Name })
}
function Get-Latest {
    foreach ($day in (Get-DayNames)) {
        $f = Get-ChildItem -Path (Join-Path $FramesDir $day) -Filter '*.jpg' -File |
             Sort-Object Name -Descending | Select-Object -First 1
        if ($f) { return $f }
    }
    return $null
}
function Get-Jobs {
    if (-not (Test-Path $JobsDir)) { return @() }
    return @(Get-ChildItem -Path $JobsDir -Filter '*.json' -File |
             Sort-Object Name -Descending | Select-Object -First 15 |
             ForEach-Object { try { Get-Content -Raw -Path $_.FullName | ConvertFrom-Json } catch { } })
}

$expectedPerDay = [math]::Floor((([TimeSpan]::Parse($CaptureEnd) - [TimeSpan]::Parse($CaptureStart)).TotalSeconds) / $IntervalSeconds)

# ---------- rotas ----------
function Handle-Request($ctx) {
    $req  = $ctx.Request
    $path = [Uri]::UnescapeDataString($req.Url.AbsolutePath)
    $q    = $req.QueryString

    if ($path -eq '/' -or $path -eq '/index.html') {
        Send-Bytes $ctx ([IO.File]::ReadAllBytes($IndexHtml)) 'text/html; charset=utf-8'; return
    }
    if ($path -eq '/api/status') {
        $f = Get-Latest
        $drive = (Get-Item $BaseDir).PSDrive
        $svc = Get-Service -Name 'TimelapseCapture' -ErrorAction SilentlyContinue
        $lDay = $null; $lFile = $null; $lTime = $null; $svcState = 'NaoInstalado'
        if ($f) { $lDay = $f.Directory.Name; $lFile = $f.Name; $lTime = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') }
        if ($svc) { $svcState = $svc.Status.ToString() }
        # no modo 'captura', o ao vivo existe quando a playlist foi atualizada ha poucos segundos
        $liveOk = $false
        $pl = Join-Path $LiveDir 'live.m3u8'
        if ($LiveEnabled) {
            if ($LiveSource -eq 'rtsp') { $liveOk = $true }
            elseif (Test-Path $pl) { $liveOk = (((Get-Date) - (Get-Item $pl).LastWriteTime).TotalSeconds -lt 20) }
        }
        Send-Json $ctx ([ordered]@{
            now            = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            latestDay      = $lDay
            latestFile     = $lFile
            latestTime     = $lTime
            captureService = $svcState
            window         = "$CaptureStart-$CaptureEnd"
            days           = @($CaptureDays)
            interval       = $IntervalSeconds
            expectedPerDay = $expectedPerDay
            videoFps       = $VideoFps
            diskFreeGB     = [math]::Round($drive.Free / 1GB, 1)
            budgetGB       = $StorageBudgetGB
            retentionDays  = $RetentionDays
            liveEnabled    = [bool]$LiveEnabled
            liveSource     = $LiveSource
            liveAvailable  = $liveOk
        }); return
    }
    if ($path -eq '/latest.jpg') {
        $f = Get-Latest
        if ($f) { Send-File $ctx $f.FullName 'image/jpeg' } else { Send-Text $ctx 'sem fotos' 'text/plain' 404 }
        return
    }
    if ($path -eq '/live/live.m3u8') {
        if (-not $LiveEnabled) { Send-Text $ctx 'ao vivo desligado' 'text/plain' 404; return }
        # avisa o servico TimelapseLive que tem alguem assistindo
        try { [IO.File]::WriteAllText($LiveWanted, (Get-Date).ToString('o')) } catch { }
        $pl = Join-Path $LiveDir 'live.m3u8'
        if (Test-Path -LiteralPath $pl) {
            $ctx.Response.Headers.Add('Cache-Control', 'no-store')
            Send-File $ctx $pl 'application/vnd.apple.mpegurl'
        } else { Send-Text $ctx 'iniciando' 'text/plain' 503 }
        return
    }
    if ($path -match '^/live/(seg_\d+\.ts)$') {
        $file = Join-Path $LiveDir $Matches[1]
        if (Test-Path -LiteralPath $file) { Send-File $ctx $file 'video/mp2t' } else { Send-Text $ctx 'nao encontrado' 'text/plain' 404 }
        return
    }
    if ($path -eq '/hls.min.js') {
        $js = Join-Path $Root 'web\hls.min.js'
        if (Test-Path -LiteralPath $js) { Send-File $ctx $js 'application/javascript' } else { Send-Text $ctx 'nao encontrado' 'text/plain' 404 }
        return
    }
    if ($path -eq '/api/days') { Send-Json $ctx @(Get-DayNames); return }
    if ($path -eq '/api/frames') {
        $day = $q['day']
        if ($day -notmatch '^\d{4}-\d{2}-\d{2}$') { Send-Json $ctx @{ error = 'dia invalido' } 400; return }
        $dir = Join-Path $FramesDir $day
        $names = @()
        if (Test-Path $dir) { $names = @(Get-ChildItem -Path $dir -Filter '*.jpg' -File | Sort-Object Name | ForEach-Object { $_.Name }) }
        Send-Json $ctx $names; return
    }
    if ($path -match '^/frames/(\d{4}-\d{2}-\d{2})/([\w\-]+\.jpg)$') {
        $file = Join-Path (Join-Path $FramesDir $Matches[1]) $Matches[2]
        if (Test-Path -LiteralPath $file) { Send-File $ctx $file 'image/jpeg' } else { Send-Text $ctx 'nao encontrado' 'text/plain' 404 }
        return
    }
    if ($path -eq '/api/videos') {
        $vids = @()
        if (Test-Path $VideosDir) {
            $vids = @(Get-ChildItem -Path $VideosDir -Filter '*.mp4' -File | Sort-Object LastWriteTime -Descending | ForEach-Object {
                [ordered]@{ name = $_.Name; sizeMB = [math]::Round($_.Length / 1MB, 1); modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm') }
            })
        }
        Send-Json $ctx $vids; return
    }
    if ($path -match '^/videos/([\w\-\.]+\.mp4)$' -and $Matches[1] -notmatch '\.\.') {
        $file = Join-Path $VideosDir $Matches[1]
        if (Test-Path -LiteralPath $file) { Send-File $ctx $file 'video/mp4' ($q['download'] -eq '1') }
        else { Send-Text $ctx 'nao encontrado' 'text/plain' 404 }
        return
    }
    if ($path -eq '/api/jobs') { Send-Json $ctx @(Get-Jobs); return }
    if ($path -eq '/api/generate' -and $req.HttpMethod -eq 'POST') {
        $from = $q['from']; $to = $q['to']
        $fps = 0; [void][int]::TryParse([string]$q['fps'], [ref]$fps)
        $step = 1; [void][int]::TryParse([string]$q['step'], [ref]$step)
        if ($from -notmatch '^\d{4}-\d{2}-\d{2}$' -or $to -notmatch '^\d{4}-\d{2}-\d{2}$') {
            Send-Json $ctx @{ error = 'Datas invalidas.' } 400; return
        }
        if ($fps -lt 1 -or $fps -gt 120) { $fps = $VideoFps }
        if ($step -lt 1 -or $step -gt 1000) { $step = 1 }
        $busy = @(Get-Jobs | Where-Object { $_.state -eq 'running' -or $_.state -eq 'queued' } |
                  Where-Object { ((Get-Date) - [datetime]$_.updated).TotalHours -lt 6 })
        if ($busy.Count -gt 0) { Send-Json $ctx @{ error = 'Ja existe um video sendo gerado. Aguarde terminar.' } 409; return }

        $id = (Get-Date).ToString('yyyyMMdd-HHmmss')
        $o = [ordered]@{ id = $id; state = 'queued'; message = 'Na fila...'; from = $from; to = $to; fps = $fps; step = $step; frames = 0; output = ''; updated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
        [IO.File]::WriteAllText((Join-Path $JobsDir "$id.json"), (ConvertTo-Json -InputObject $o -Compress))
        $ps     = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $psArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$Root\make-timelapse.ps1`" -From $from -To $to -Fps $fps -Step $step -JobId $id"
        Start-Process -FilePath $ps -ArgumentList $psArgs -WindowStyle Hidden | Out-Null
        Write-Log "Geracao pedida por $($req.RemoteEndPoint): $from a $to, $fps fps, passo $step (job $id)"
        Send-Json $ctx @{ id = $id }; return
    }
    Send-Text $ctx 'nao encontrado' 'text/plain' 404
}

# ---------- loop principal ----------
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://+:$WebPort/")
try { $listener.Start() } catch {
    Write-Log "ERRO ao abrir a porta ${WebPort}: $($_.Exception.Message). Rode como Administrador ou como servico."
    exit 1
}
Write-Log "Servidor web no ar: http://localhost:$WebPort/"

while ($listener.IsListening) {
    $ctx = $null
    try {
        $ctx = $listener.GetContext()
        Handle-Request $ctx
    } catch {
        $m = $_.Exception.Message
        # navegador cancelou o download/streaming: normal, nao e erro
        if ($m -notmatch 'network name is no longer available|forcibly closed|nome da rede|anulada|cancel') {
            Write-Log "Erro em $($ctx.Request.Url.AbsolutePath): $m"
            try { Send-Text $ctx 'erro interno' 'text/plain' 500 } catch { }
        }
    } finally {
        if ($ctx) { try { $ctx.Response.Close() } catch { } }
    }
}
