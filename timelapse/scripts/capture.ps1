# ============================================================
#  Timelapse - captura continua
#  Roda o FFmpeg salvando 1 JPEG a cada $IntervalSeconds em
#  frames\AAAA-MM-DD\AAAA-MM-DD_HH-MM-SS.jpg
#  - reinicia o FFmpeg se ele sair (queda de rede, camera reiniciada)
#  - mata e reinicia se ficar travado sem gravar quadros
#  - so grava dentro da janela $CaptureStart-$CaptureEnd, nos dias $CaptureDays (config.ps1)
# ============================================================
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')

New-Item -ItemType Directory -Force -Path $FramesDir, $LogDir | Out-Null
$LogFile    = Join-Path $LogDir 'capture.log'
$FfmpegLog  = Join-Path $LogDir 'ffmpeg-last.log'

function Write-Log([string]$msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}

# O FFmpeg nao cria pastas sozinho: garantimos a de hoje e a de amanha
function Ensure-DayFolders {
    foreach ($d in @((Get-Date), (Get-Date).AddDays(1))) {
        $p = Join-Path $FramesDir $d.ToString('yyyy-MM-dd')
        if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p | Out-Null }
    }
}

# Horario do quadro mais recente (olha so hoje e ontem, para ser rapido)
function Get-LastFrameTime {
    $latest = $null
    foreach ($d in @((Get-Date), (Get-Date).AddDays(-1))) {
        $p = Join-Path $FramesDir $d.ToString('yyyy-MM-dd')
        if (Test-Path $p) {
            $f = Get-ChildItem -Path $p -Filter '*.jpg' -File |
                 Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($f -and (-not $latest -or $f.LastWriteTime -gt $latest)) { $latest = $f.LastWriteTime }
        }
    }
    return $latest
}

# Inicio e fim da janela de captura no dia informado
function Get-Window([datetime]$day) {
    $s = $day.Date.Add([TimeSpan]::Parse($CaptureStart))
    $e = $day.Date.Add([TimeSpan]::Parse($CaptureEnd))
    return @($s, $e)
}
function Test-CaptureDay([datetime]$day) {
    return ($CaptureDays -contains $day.DayOfWeek.ToString())
}
function Test-InWindow {
    $now = Get-Date
    if (-not (Test-CaptureDay $now)) { return $false }
    $w = Get-Window $now
    return ($now -ge $w[0] -and $now -lt $w[1])
}
# Proximo inicio de janela a partir de agora
function Get-NextStart {
    $now = Get-Date
    for ($i = 0; $i -le 7; $i++) {
        $d = $now.Date.AddDays($i)
        $s = (Get-Window $d)[0]
        if ((Test-CaptureDay $d) -and $s -gt $now) { return $s }
    }
    return $null
}

if (-not (Test-Path $FfmpegExe)) { Write-Log "ERRO: nao encontrei $FfmpegExe"; exit 1 }

$pattern = Join-Path $FramesDir '%Y-%m-%d\%Y-%m-%d_%H-%M-%S.jpg'
$ffArgs  = "-hide_banner -loglevel warning -rtsp_transport tcp -timeout 15000000 " +
           "-i `"$RtspUrl`" -map 0:v -an -vf fps=1/$IntervalSeconds -qmin 1 -q:v $JpegQuality " +
           "-f image2 -strftime 1 `"$pattern`""

# Ao vivo na pagina reaproveitando esta mesma conexao (segunda saida do FFmpeg, em HLS)
$LiveFromCapture = ($LiveEnabled -and $LiveSource -eq 'captura')
function Clear-Live {
    if (-not $LiveFromCapture) { return }
    Get-ChildItem -Path $LiveDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne 'wanted.txt' } | Remove-Item -Force -ErrorAction SilentlyContinue
}
if ($LiveFromCapture) {
    New-Item -ItemType Directory -Force -Path $LiveDir | Out-Null
    $liveVideo = if ($LiveTranscode) {
        '-c:v libx264 -preset veryfast -tune zerolatency -threads 2 -pix_fmt yuv420p -vf fps=15,scale=-2:720 -g 30 -keyint_min 30 -sc_threshold 0 -b:v 1500k -maxrate 2000k -bufsize 3000k'
    } else { '-c:v copy' }
    $ffArgs += " -map 0:v -an $liveVideo -f hls -hls_time 2 -hls_list_size 6 " +
               "-hls_flags delete_segments+omit_endlist " +
               "-hls_segment_filename `"$(Join-Path $LiveDir 'seg_%05d.ts')`" `"$(Join-Path $LiveDir 'live.m3u8')`""
}

# Sem quadro novo por este tempo => FFmpeg considerado travado
# (com intervalos longos, limita a 2 intervalos + 2 min; se o ao vivo sai da captura,
#  a playlist do ao vivo e atualizada a cada 2 s e serve de sinal mais rapido)
# Saida extra para o YouTube (UDP local; nao trava arquivos)
if ($LiveFromCapture -and $YouTubeKey -and -not $YouTubeRtspUrl) {
    $ffArgs += " -map 0:v -an $liveVideo -f mpegts udp://127.0.0.1:23000?pkt_size=1316"
}
$StallSeconds = [math]::Max(120, [math]::Min($IntervalSeconds * 6, $IntervalSeconds * 2 + 120))
$LiveStallSeconds = 60
$RetryDelay   = 10

Write-Log "Servico iniciado. Intervalo=${IntervalSeconds}s, qualidade=$JpegQuality, janela=$CaptureStart-$CaptureEnd, dias=$($CaptureDays -join ','), ao vivo pela captura=$LiveFromCapture"

while ($true) {
    if (-not (Test-InWindow)) {
        $next = Get-NextStart
        Write-Log ("Fora da janela de captura. Aguardando ate {0:yyyy-MM-dd HH:mm}." -f $next)
        while (-not (Test-InWindow)) { Start-Sleep -Seconds 20 }
        continue
    }

    Ensure-DayFolders
    Clear-Live
    Write-Log 'Iniciando FFmpeg'
    $p = Start-Process -FilePath $FfmpegExe -ArgumentList $ffArgs -NoNewWindow -PassThru `
                       -RedirectStandardError $FfmpegLog
    $null = $p.Handle          # necessario para ler o ExitCode depois
    $startedAt = Get-Date
    $windowEnded = $false

    while (-not $p.HasExited) {
        Start-Sleep -Seconds 10
        if (-not (Test-InWindow)) {
            Write-Log 'Fim da janela de captura. Parando FFmpeg.'
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            $windowEnded = $true
            break
        }
        Ensure-DayFolders
        $last = Get-LastFrameTime
        $ref  = if ($last -and $last -gt $startedAt) { $last } else { $startedAt }
        if ($LiveFromCapture -and ((Get-Date) - $startedAt).TotalSeconds -gt $LiveStallSeconds) {
            $pl = Join-Path $LiveDir 'live.m3u8'
            $plTime = if (Test-Path $pl) { (Get-Item $pl).LastWriteTime } else { $startedAt }
            if (((Get-Date) - $plTime).TotalSeconds -gt $LiveStallSeconds) {
                Write-Log "Video parado ha mais de ${LiveStallSeconds}s. Reiniciando FFmpeg."
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
                break
            }
        }
        if (((Get-Date) - $ref).TotalSeconds -gt $StallSeconds) {
            Write-Log "Nenhum quadro novo ha mais de ${StallSeconds}s. Reiniciando FFmpeg."
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            break
        }
    }

    $p.WaitForExit()
    Clear-Live
    Write-Log "FFmpeg encerrou (codigo $($p.ExitCode))."
    if (Test-Path $FfmpegLog) {
        Get-Content $FfmpegLog -Tail 5 | ForEach-Object { if ($_) { Write-Log "  ffmpeg: $_" } }
    }
    if (-not $windowEnded) { Start-Sleep -Seconds $RetryDelay }
}
