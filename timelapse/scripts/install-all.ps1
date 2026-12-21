#Requires -RunAsAdministrator
# ============================================================
#  Timelapse - instalacao completa (pode rodar de novo: reinstala)
#   1) pede a senha da camera, se o config.ps1 ainda tiver SENHA
#   2) confere FFmpeg, NSSM e a conexao com a camera
#   3) servico TimelapseCapture (captura)
#   4) servico TimelapseWeb + regra de firewall (pagina web) e TimelapseLive (ao vivo)
#   5) tarefas TimelapseDaily (video do dia) e TimelapseCleanup (limpeza)
#   6) atalho "Gerar Time-lapse" na Area de Trabalho de todos os usuarios
#  Fotos e videos existentes nunca sao apagados por este script.
# ============================================================
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigFile = Join-Path $Root 'config.ps1'
. $ConfigFile
. (Join-Path $Root 'web-defaults.ps1')
$Ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Step([string]$t) { Write-Host "`n== $t ==" -ForegroundColor Cyan }
function Fail([string]$t) { Write-Host $t -ForegroundColor Red; exit 1 }

# ---------- 0) pre-requisitos ----------
Step 'Conferindo arquivos'
if ($Root -match '\s') { Fail "O caminho '$Root' tem espacos. Use uma pasta sem espacos (ex.: C:\Timelapse\scripts)." }
if ((Split-Path -Parent $Root) -ne $BaseDir.TrimEnd('\')) {
    Write-Host "Aviso: os scripts estao em '$Root', mas o config.ps1 diz `$BaseDir = '$BaseDir'." -ForegroundColor Yellow
    Write-Host "       O normal e os scripts ficarem em $BaseDir\scripts." -ForegroundColor Yellow
}
foreach ($f in @($FfmpegExe, $FfprobeExe, $NssmExe, (Join-Path $Root 'web\index.html'))) {
    if (-not (Test-Path $f)) { Fail "Nao encontrei $f (veja o LEIA-ME, passo 1)." }
}
Write-Host 'FFmpeg, NSSM e pagina web: OK' -ForegroundColor Green
New-Item -ItemType Directory -Force -Path $FramesDir, $LogDir, $VideosDir, $JobsDir | Out-Null

# ---------- 1) senha da camera ----------
if ($RtspUrl -match 'SENHA') {
    Step 'Senha da camera'
    Write-Host 'Digite a senha normal da camera (sem trocar @ por %40, o script faz isso).'
    $sec = Read-Host -AsSecureString 'Senha'
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    if (-not $plain) { Fail 'Senha vazia.' }
    $enc = [Uri]::EscapeDataString($plain)
    $text = [IO.File]::ReadAllText($ConfigFile)
    $text = $text.Replace(':SENHA@', ":$enc@")
    [IO.File]::WriteAllText($ConfigFile, $text)
    . $ConfigFile
    . (Join-Path $Root 'web-defaults.ps1')
    Write-Host 'Senha gravada no config.ps1.' -ForegroundColor Green
}

# ---------- 2) camera ----------
Step 'Testando a camera'
& $FfprobeExe -v error -rtsp_transport tcp -timeout 15000000 -select_streams v:0 `
    -show_entries stream=codec_name,width,height -of default=noprint_wrappers=1 $RtspUrl
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Nao consegui abrir o RTSP. Confira IP, senha e canal no config.ps1.' -ForegroundColor Yellow
    Write-Host 'A instalacao continua: o servico tenta de novo sozinho a cada 10 s.' -ForegroundColor Yellow
} else { Write-Host 'Camera OK' -ForegroundColor Green }

# ---------- 3 e 4) servicos ----------
function Install-Svc([string]$name, [string]$script, [string]$display, [string]$desc, [string]$log) {
    & $NssmExe status $name *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Reinstalando $name"
        & $NssmExe stop $name *> $null
        & $NssmExe remove $name confirm *> $null
        Start-Sleep -Seconds 2
    }
    & $NssmExe install $name $Ps | Out-Null
    & $NssmExe set $name AppParameters "-NoProfile -ExecutionPolicy Bypass -File $Root\$script" | Out-Null
    & $NssmExe set $name AppDirectory $Root | Out-Null
    & $NssmExe set $name DisplayName $display | Out-Null
    & $NssmExe set $name Description $desc | Out-Null
    & $NssmExe set $name Start SERVICE_AUTO_START | Out-Null
    & $NssmExe set $name AppExit Default Restart | Out-Null
    & $NssmExe set $name AppRestartDelay 10000 | Out-Null
    & $NssmExe set $name AppStdout (Join-Path $LogDir $log) | Out-Null
    & $NssmExe set $name AppStderr (Join-Path $LogDir $log) | Out-Null
    & $NssmExe set $name AppRotateFiles 1 | Out-Null
    & $NssmExe set $name AppRotateBytes 10485760 | Out-Null
    & $NssmExe start $name | Out-Null
}

Step 'Servico de captura'
Install-Svc 'TimelapseCapture' 'capture.ps1' 'Timelapse - captura de quadros' 'Captura 1 JPEG a cada N segundos da camera via FFmpeg' 'service.log'

Step 'Pagina web'
& $NssmExe status 'TimelapseWeb' *> $null
$webExists = ($LASTEXITCODE -eq 0)
if (-not $webExists) {
    $busy = Get-NetTCPConnection -LocalPort $WebPort -State Listen -ErrorAction SilentlyContinue
    if ($busy) {
        $who = (Get-Process -Id $busy[0].OwningProcess -ErrorAction SilentlyContinue).ProcessName
        Fail "A porta $WebPort ja esta em uso por '$who'. Troque `$WebPort no config.ps1 (ex.: 8090) e rode de novo."
    }
}
Install-Svc 'TimelapseWeb' 'web-server.ps1' 'Timelapse - pagina web' "Pagina web do time-lapse na porta $WebPort" 'web-service.log'
if ($LiveEnabled -and $LiveSource -eq 'rtsp') {
    Install-Svc 'TimelapseLive' 'live.ps1' 'Timelapse - video ao vivo' "Video ao vivo (canal $LiveChannel) para a pagina web; so roda com alguem assistindo" 'live-service.log'
} else {
    # ao vivo vem da propria captura: o servico separado nao e necessario
    & $NssmExe status 'TimelapseLive' *> $null
    if ($LASTEXITCODE -eq 0) { & $NssmExe stop TimelapseLive *> $null; & $NssmExe remove TimelapseLive confirm *> $null }
}
# Player de video ao vivo (hls.js). Se o servidor nao tiver internet, a pagina usa a copia da internet do navegador.
$hlsJs = Join-Path $Root 'web\hls.min.js'
if (-not (Test-Path $hlsJs)) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri 'https://cdn.jsdelivr.net/npm/hls.js@1.5.17/dist/hls.min.js' -OutFile $hlsJs -TimeoutSec 30
        Write-Host 'Player do ao vivo baixado.' -ForegroundColor Green
    } catch { Write-Host 'Sem internet para baixar o player do ao vivo: o navegador vai usar a copia online.' -ForegroundColor Yellow }
}
Get-NetFirewallRule -DisplayName 'Timelapse Web' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName 'Timelapse Web' -Direction Inbound -Protocol TCP -LocalPort $WebPort -Action Allow | Out-Null
Write-Host "Firewall: porta $WebPort liberada" -ForegroundColor Green

# ---------- 5) tarefas agendadas ----------
Step 'Tarefas agendadas'
function Install-Task([string]$name, [string]$arg, $trigger, [int]$hours) {
    Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
    $action   = New-ScheduledTaskAction -Execute $Ps -Argument $arg
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours $hours)
    Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Settings $settings -User 'SYSTEM' -RunLevel Highest | Out-Null
}
Install-Task 'TimelapseDaily' "-NoProfile -ExecutionPolicy Bypass -File $Root\make-timelapse.ps1" `
    (New-ScheduledTaskTrigger -Weekly -DaysOfWeek $CaptureDays -At $DailyVideoTime) 4
Install-Task 'TimelapseCleanup' "-NoProfile -ExecutionPolicy Bypass -File $Root\cleanup.ps1" `
    (New-ScheduledTaskTrigger -Daily -At $CleanupTime) 2
Write-Host "Video do dia: $($CaptureDays -join ', ') as $DailyVideoTime" -ForegroundColor Green
Write-Host "Limpeza: todo dia as $CleanupTime (fotos com mais de $RetentionDays dias ou acima de $StorageBudgetGB GB)" -ForegroundColor Green

# ---------- 6) atalho da janela local ----------
Step 'Atalho na Area de Trabalho'
$desk = [Environment]::GetFolderPath('CommonDesktopDirectory')
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $desk 'Gerar Time-lapse.lnk'))
$lnk.TargetPath = $Ps
$lnk.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File $Root\gerar-timelapse.ps1"
$lnk.WorkingDirectory = $Root
$lnk.IconLocation = "$env:SystemRoot\System32\imageres.dll,18"
$lnk.Save()
Write-Host "Atalho criado em $desk" -ForegroundColor Green

# ---------- resumo ----------
Start-Sleep -Seconds 3
Step 'Resumo'
foreach ($s in 'TimelapseCapture', 'TimelapseWeb', 'TimelapseLive') { Write-Host ("{0,-18} {1}" -f $s, (& $NssmExe status $s)) }
Write-Host "Fotos em:  $FramesDir"
Write-Host "Videos em: $VideosDir"
Write-Host "Logs em:   $LogDir"
Write-Host 'Pagina web:' -ForegroundColor Green
Write-Host "  http://localhost:$WebPort/"
Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
    ForEach-Object { Write-Host "  http://$($_.IPAddress):$WebPort/" }
