# ============================================================
#  Timelapse - configuracao (edite apenas este arquivo)
# ============================================================

# Endereco RTSP do canal da LENTE FIXA, main stream (nesta camera: canal 2 -> 201).
# Se a senha tiver caracteres especiais, codifique-os: @ -> %40, # -> %23, : -> %3A
$RtspUrl = 'rtsp://admin:SENHA@10.65.40.251:554/Streaming/Channels/201'

# Pasta raiz do projeto (sem espacos no caminho). Pode ser outro disco, ex.: 'D:\Timelapse'.
# Estrutura: <raiz>\ffmpeg, \nssm, \scripts, \frames, \videos, \logs
$BaseDir = 'C:\Timelapse'

# Intervalo entre capturas, em segundos (1200 = 1 foto a cada 20 min = 3 por hora)
$IntervalSeconds = 1200

# Janela diaria de captura (horario local, formato HH:mm). Fora dela nada e gravado.
$CaptureStart = '08:00'
$CaptureEnd   = '18:00'

# Dias da semana com captura (nomes em ingles). Todos os dias, de segunda a domingo.
$CaptureDays  = @('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday')

# Qualidade do JPEG: 1 = maxima/maior, 2 = muito boa ... 5 = menor.
$JpegQuality = 1

# Retencao e orcamento de disco (usados pela limpeza diaria e pela medicao)
#  - fotos com mais de $RetentionDays dias sao apagadas
#  - se as fotos passarem de $StorageBudgetGB, os dias mais antigos sao apagados
#  - videos so sao apagados se $VideoRetentionDays for maior que 0
$RetentionDays      = 90
$StorageBudgetGB    = 300
$VideoRetentionDays = 0
$MinFreeGB          = 20        # avisa no log se o disco ficar com menos que isso
$CleanupTime        = '19:00'   # horario da limpeza diaria

# Pagina web e videos (opcional: se nao estiver aqui, valem os padroes do web-defaults.ps1)
$WebPort        = 8080
$VideoFps       = 30
$DailyVideoTime = '18:15'

# Video ao vivo na pagina web.
#  'captura' = reaproveita o video que a captura ja recebe (nenhuma conexao a mais na camera;
#              so funciona no horario de captura)
#  'rtsp'    = abre outra conexao no canal $LiveChannel, so enquanto alguem assiste
#              (a camera precisa ter folga de fluxos; senao da erro 453)
# Se o video vier em H.265, use $LiveTranscode = $true (converte para H.264, gasta mais CPU).
$LiveEnabled   = $true
$LiveSource    = 'captura'
$LiveChannel   = '202'
$LiveTranscode = $true    # a camera manda H.265+; o navegador precisa de H.264

# ---- Caminhos derivados (normalmente nao precisa mexer) ----
$FfmpegExe  = Join-Path $BaseDir 'ffmpeg\bin\ffmpeg.exe'
$FfprobeExe = Join-Path $BaseDir 'ffmpeg\bin\ffprobe.exe'
$NssmExe    = Join-Path $BaseDir 'nssm\nssm.exe'
$FramesDir  = Join-Path $BaseDir 'frames'
$LogDir     = Join-Path $BaseDir 'logs'

# ---- YouTube Live ----
$YouTubeKey           = 'COLE_A_CHAVE_AQUI'   # chave de transmissao do YouTube Studio (nao publicar)
$YouTubeUrl           = 'rtmps://a.rtmps.youtube.com/live2'
$YouTubeForaDoHorario = 'foto'
$YouTubeRtspUrl = ($RtspUrl -replace '@[\d\.]+:', '@10.65.40.252:') -replace '/Channels/\d+', '/Channels/101'   # camera da transmissao
# ---- fim YouTube ----
