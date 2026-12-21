# ============================================================
#  Timelapse - valores padrao da parte de video e web.
#  Carregado depois do config.ps1: qualquer variavel que voce
#  definir no config.ps1 tem prioridade sobre estes valores.
# ============================================================
if (-not $WebPort)        { $WebPort        = 8080 }     # porta da pagina web
if (-not $VideoFps)       { $VideoFps       = 30 }       # quadros por segundo do video
if (-not $VideoCrf)       { $VideoCrf       = 20 }       # qualidade do video H.264 (menor = melhor/maior)
if (-not $DailyVideoTime) { $DailyVideoTime = '18:15' }  # horario do video diario automatico
if (-not $VideosDir)      { $VideosDir      = Join-Path $BaseDir 'videos' }
if (-not $JobsDir)        { $JobsDir        = Join-Path $BaseDir 'jobs' }
if (-not $CaptureStart)   { $CaptureStart   = '08:00' }
if (-not $CaptureEnd)     { $CaptureEnd     = '18:00' }
if (-not $CaptureDays)    { $CaptureDays    = @('Monday','Tuesday','Wednesday','Thursday','Friday') }
if (-not $VideoRetentionDays) { $VideoRetentionDays = 0 }   # 0 = nunca apagar videos
if (-not $MinFreeGB)      { $MinFreeGB      = 20 }
if (-not $CleanupTime)    { $CleanupTime    = '19:00' }
if ($null -eq $LiveEnabled)   { $LiveEnabled   = $true }
if (-not $LiveSource)         { $LiveSource    = 'captura' }
if (-not $LiveChannel)        { $LiveChannel   = '202' }
if ($null -eq $LiveTranscode) { $LiveTranscode = $true }    # camera em H.265: navegador nao toca, converte para H.264 720p
if (-not $LiveIdleSeconds)    { $LiveIdleSeconds = 30 }   # para o ao vivo apos N s sem ninguem assistindo
if (-not $LiveDir)            { $LiveDir = Join-Path $BaseDir 'live' }
if (-not $LiveRtspUrl)        { $LiveRtspUrl = $RtspUrl -replace '/Channels/\d+', "/Channels/$LiveChannel" }
