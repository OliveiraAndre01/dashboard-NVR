# ============================================================
#  Timelapse - transmissao no YouTube Live (servico TimelapseYouTube)
#  Nao abre nenhuma conexao nova na camera:
#   - no horario de captura, envia o video ao vivo que o capture.ps1
#     ja gera (live\live.m3u8, H.264 720p), sem converter de novo;
#   - fora do horario ($YouTubeForaDoHorario = 'foto'), envia a ultima
#     foto capturada, para a transmissao (e o link) continuar no ar.
#  Reinicia sozinho se a internet ou o YouTube cair.
# ============================================================
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')
if (-not $YouTubeUrl)           { $YouTubeUrl = 'rtmps://a.rtmps.youtube.com/live2' }
if (-not $YouTubeForaDoHorario) { $YouTubeForaDoHorario = 'foto' }   # 'foto' ou 'parar'

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogFile  = Join-Path $LogDir 'youtube.log'
$FfLog    = Join-Path $LogDir 'ffmpeg-youtube.log'
$Playlist = Join-Path $LiveDir 'live.m3u8'
$Slate    = Join-Path $BaseDir 'youtube-foto.jpg'

function Hide([string]$s) { $s = $s -replace '://[^/@\s]+@', '://****@'; if ($YouTubeKey) { $s.Replace($YouTubeKey, '****') } else { $s } }
function Write-Log([string]$msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), (Hide $msg)
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}

if (-not $YouTubeKey -or $YouTubeKey -match 'COLE') { Write-Log 'ERRO: falta a chave de transmissao ($YouTubeKey) no config.ps1.'; Start-Sleep 60; exit 1 }
if (-not (Test-Path $FfmpegExe)) { Write-Log "ERRO: nao encontrei $FfmpegExe"; Start-Sleep 60; exit 1 }
$Target = "$($YouTubeUrl.TrimEnd('/'))/$YouTubeKey"
# mata FFmpeg do YouTube que tenha sobrado de uma execucao anterior
Get-CimInstance Win32_Process -Filter "Name='ffmpeg.exe'" | Where-Object { $_.CommandLine -match 'youtube\.com' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

# Audio mudo: o YouTube reclama de transmissao sem audio
$Silence = '-f lavfi -i anullsrc=channel_layout=stereo:sample_rate=44100'
$Out     = "-map 0:v -map 1:a -c:a aac -b:a 128k -ar 44100 -f flv `"$Target`""

function Get-MediaSeq {
    return -1   # nao abrir a playlist: travaria o rename do FFmpeg da captura
    $m = Select-String -Path $Playlist -Pattern '#EXT-X-MEDIA-SEQUENCE:(\d+)' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($m) { return [int64]$m.Matches[0].Groups[1].Value } else { return -1 }
}
function Test-LiveFresh {
    $f = Get-ChildItem -Path $LiveDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'wanted.txt' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    return ($f -and ((Get-Date) - $f.LastWriteTime).TotalSeconds -lt 30)
}
function Get-LastPhoto {
    $day = Get-ChildItem -Path $FramesDir -Directory -ErrorAction SilentlyContinue |
           Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}$' } | Sort-Object Name -Descending
    foreach ($d in $day) {
        $f = Get-ChildItem -Path $d.FullName -Filter '*.jpg' -File -ErrorAction SilentlyContinue |
             Sort-Object Name -Descending | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
    return $null
}
function Get-WantedMode {
    if ($YouTubeRtspUrl) { return 'rtsp' }
    if (Test-LiveFresh) { $script:liveMiss = 0; return 'live' }; $script:liveMiss++; if ($mode -eq 'live' -and $script:liveMiss -lt 6) { return 'live' }
    if ($YouTubeForaDoHorario -eq 'foto' -and (Get-LastPhoto)) { return 'foto' }
    return 'parado'
}
function Start-Ff([string]$mode) {
    if ($mode -eq 'rtsp') {
        $a = "-hide_banner -loglevel warning -rtsp_transport tcp -timeout 15000000 -i `"$YouTubeRtspUrl`" $Silence -c:v libx264 -preset veryfast -tune zerolatency -threads 4 -pix_fmt yuv420p -r 30 -g 60 -keyint_min 60 -sc_threshold 0 -b:v 4000k -maxrate 4500k -bufsize 9000k $Out"
    } elseif ($mode -eq 'live') {
        $a = "-hide_banner -loglevel warning -i `"udp://127.0.0.1:23000?fifo_size=100000&overrun_nonfatal=1&timeout=10000000`" $Silence -c:v copy $Out"
    } else {
        Copy-Item -LiteralPath (Get-LastPhoto) -Destination $Slate -Force
        $a = "-hide_banner -loglevel warning -re -loop 1 -framerate 15 -i `"$Slate`" $Silence " +
             "-vf scale=-2:720,format=yuv420p -c:v libx264 -preset veryfast -tune stillimage -threads 1 " +
             "-g 30 -keyint_min 30 -b:v 800k -maxrate 1000k -bufsize 2000k $Out"
    }
    $p = Start-Process -FilePath $FfmpegExe -ArgumentList $a -NoNewWindow -PassThru -RedirectStandardError $FfLog
    $null = $p.Handle
    return $p
}
function Stop-Ff($p) {
    if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; $p.WaitForExit() }
}
function Dump-FfLog {
    if (Test-Path $FfLog) { Get-Content $FfLog -Tail 5 | ForEach-Object { if ($_) { Write-Log "  ffmpeg: $_" } } }
}

Write-Log "Servico YouTube iniciado (fora do horario: $YouTubeForaDoHorario)."
$p = $null; $mode = 'parado'; $seq0 = -1; $fotoAt = Get-Date
while ($true) {
    $want = Get-WantedMode
    $restart = $false
    if ($p -and $p.HasExited) {
        Write-Log "FFmpeg do YouTube encerrou (codigo $($p.ExitCode))."; Dump-FfLog
        $p = $null; Start-Sleep -Seconds 10; continue
    }
    if ($want -ne $mode) { $restart = $true }
    elseif ($mode -eq 'live') {
        # a captura reiniciou (playlist recriada): recomeca a leitura
        $seq = Get-MediaSeq
        if ($seq -ge 0 -and $seq -lt $seq0) { Write-Log 'Video ao vivo da captura reiniciou.'; $restart = $true }
    }
    elseif ($mode -eq 'foto' -and ((Get-Date) - $fotoAt).TotalMinutes -gt 60) {
        $restart = ((Get-LastPhoto) -and ((Get-Item (Get-LastPhoto)).LastWriteTime -gt (Get-Item $Slate).LastWriteTime))
        $fotoAt = Get-Date
    }
    if ($restart -or ($want -ne 'parado' -and -not $p)) {
        Stop-Ff $p; $p = $null
        $mode = $want
        if ($mode -ne 'parado') {
            Write-Log ("Enviando ao YouTube: {0}" -f $(if ($mode -eq 'live') { 'video ao vivo' } elseif ($mode -eq 'rtsp') { 'camera da transmissao (RTSP)' } else { 'ultima foto (fora do horario)' }))
            $seq0 = Get-MediaSeq; $fotoAt = Get-Date
            $p = Start-Ff $mode
        } else { Write-Log 'Sem video ao vivo: transmissao parada.' }
    }
    Start-Sleep -Seconds 5
}
