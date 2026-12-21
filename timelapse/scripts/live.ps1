# ============================================================
#  Timelapse - video ao vivo para a pagina web (servico TimelapseLive)
#  Converte o RTSP do canal $LiveChannel em HLS (live\live.m3u8).
#  O FFmpeg so roda enquanto alguem esta assistindo: a pagina web
#  atualiza live\wanted.txt a cada poucos segundos; sem isso por
#  $LiveIdleSeconds, o FFmpeg e parado.
# ============================================================
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')

New-Item -ItemType Directory -Force -Path $LiveDir, $LogDir | Out-Null
$LogFile  = Join-Path $LogDir 'live.log'
$FfLog    = Join-Path $LogDir 'ffmpeg-live.log'
$Wanted   = Join-Path $LiveDir 'wanted.txt'
$Playlist = Join-Path $LiveDir 'live.m3u8'
$Segments = Join-Path $LiveDir 'seg_%05d.ts'

function Write-Log([string]$msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}
function Clear-Live {
    Get-ChildItem -Path $LiveDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne 'wanted.txt' } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}
function Test-Wanted {
    if (-not (Test-Path $Wanted)) { return $false }
    return (((Get-Date) - (Get-Item $Wanted).LastWriteTime).TotalSeconds -lt $LiveIdleSeconds)
}

if (-not $LiveEnabled -or $LiveSource -ne 'rtsp') { Write-Log "Nada a fazer: ao vivo desligado ou vindo da captura (`$LiveSource = '$LiveSource')."; while ($true) { Start-Sleep -Seconds 3600 } }
if (-not (Test-Path $FfmpegExe)) { Write-Log "ERRO: nao encontrei $FfmpegExe"; exit 1 }

if ($LiveTranscode) {
    $video = '-c:v libx264 -preset veryfast -tune zerolatency -threads 2 -pix_fmt yuv420p -vf fps=15,scale=-2:720 -g 30 -keyint_min 30 -sc_threshold 0 -b:v 1500k -maxrate 2000k -bufsize 3000k'
} else {
    $video = '-c:v copy'
}
$ffArgs = "-hide_banner -loglevel warning -rtsp_transport tcp -timeout 15000000 -i `"$LiveRtspUrl`" -an $video " +
          "-f hls -hls_time 2 -hls_list_size 6 -hls_flags delete_segments+omit_endlist+temp_file " +
          "-hls_segment_filename `"$Segments`" `"$Playlist`""

Clear-Live
Write-Log "Servico ao vivo iniciado (canal $LiveChannel, $(if ($LiveTranscode) { 'convertendo para H.264' } else { 'sem converter' }))."
$p = $null
while ($true) {
    if (Test-Wanted) {
        if (-not $p -or $p.HasExited) {
            if ($p) {
                Write-Log "FFmpeg ao vivo encerrou (codigo $($p.ExitCode))."
                if (Test-Path $FfLog) { Get-Content $FfLog -Tail 5 | ForEach-Object { if ($_) { Write-Log "  ffmpeg: $_" } } }
                Start-Sleep -Seconds 5
            }
            Clear-Live
            Write-Log 'Alguem abriu o ao vivo. Iniciando FFmpeg.'
            $p = Start-Process -FilePath $FfmpegExe -ArgumentList $ffArgs -NoNewWindow -PassThru -RedirectStandardError $FfLog
            $null = $p.Handle
        }
    } elseif ($p) {
        if (-not $p.HasExited) {
            Write-Log 'Ninguem assistindo. Parando FFmpeg.'
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            $p.WaitForExit()
        }
        $p = $null
        Clear-Live
    }
    Start-Sleep -Seconds 1
}
