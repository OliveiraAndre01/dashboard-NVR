# ============================================================
#  Timelapse - monta o video de um periodo
#  Exemplos:
#    .\make-timelapse.ps1                                  (dia de hoje)
#    .\make-timelapse.ps1 -From 2026-12-01                 (um dia)
#    .\make-timelapse.ps1 -From 2026-12-01 -To 2026-12-31  (periodo)
#    .\make-timelapse.ps1 -From 2026-12-01 -To 2027-02-28 -Step 3 -Fps 60
#  -Step N usa 1 de cada N fotos (encurta videos longos)
# ============================================================
param(
    [string]$From  = '',
    [string]$To    = '',
    [int]   $Fps   = 0,
    [int]   $Step  = 1,
    [string]$JobId = ''
)
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')

New-Item -ItemType Directory -Force -Path $VideosDir, $JobsDir, $LogDir | Out-Null
$LogFile = Join-Path $LogDir 'timelapse.log'

if (-not $From) { $From = (Get-Date).ToString('yyyy-MM-dd') }
if (-not $To)   { $To   = $From }
if ($Fps -le 0) { $Fps  = $VideoFps }
if ($Step -lt 1) { $Step = 1 }

$suffix = ''
if ($Fps -ne $VideoFps) { $suffix += "_${Fps}fps" }
if ($Step -gt 1)        { $suffix += "_passo$Step" }
$outName = if ($From -eq $To) { "timelapse_$From$suffix.mp4" } else { "timelapse_${From}_a_$To$suffix.mp4" }
$outPath = Join-Path $VideosDir $outName

function Write-Log([string]$msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}
function Set-Status([string]$state, [string]$msg, [int]$frames = 0) {
    if (-not $JobId) { return }
    $o = [ordered]@{
        id = $JobId; state = $state; message = $msg
        from = $From; to = $To; fps = $Fps; step = $Step; frames = $frames
        output = $outName; updated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
    $json = ConvertTo-Json -InputObject $o -Compress
    [IO.File]::WriteAllText((Join-Path $JobsDir "$JobId.json"), $json)
}

try {
    $d0 = [datetime]::ParseExact($From, 'yyyy-MM-dd', $null)
    $d1 = [datetime]::ParseExact($To,   'yyyy-MM-dd', $null)
} catch {
    Write-Log "Datas invalidas: '$From' / '$To' (use AAAA-MM-DD)"
    Set-Status 'error' 'Datas invalidas (use AAAA-MM-DD).'
    exit 1
}
if ($d1 -lt $d0) { $t = $d0; $d0 = $d1; $d1 = $t }

Set-Status 'running' 'Separando as fotos...'
Write-Log "Gerando $outName (de $From a $To, ${Fps} fps, passo $Step)"

# Junta as fotos do periodo, em ordem
$all = New-Object System.Collections.Generic.List[string]
for ($d = $d0; $d -le $d1; $d = $d.AddDays(1)) {
    $dir = Join-Path $FramesDir $d.ToString('yyyy-MM-dd')
    if (Test-Path $dir) {
        Get-ChildItem -Path $dir -Filter '*.jpg' -File | Sort-Object Name |
            ForEach-Object { $all.Add($_.FullName) }
    }
}
$sel = New-Object System.Collections.Generic.List[string]
for ($i = 0; $i -lt $all.Count; $i += $Step) { $sel.Add($all[$i]) }

if ($sel.Count -lt 2) {
    Write-Log "Poucas fotos no periodo ($($sel.Count)). Nada a fazer."
    Set-Status 'error' "Nao ha fotos suficientes no periodo ($($sel.Count))." $sel.Count
    exit 1
}

# Lista para o FFmpeg (concat), com barras normais
$listFile = Join-Path $JobsDir ("list_{0}.txt" -f $PID)
$lines = foreach ($f in $sel) { "file '" + ($f -replace '\\', '/') + "'" }
[IO.File]::WriteAllLines($listFile, [string[]]$lines)

$tmpOut = Join-Path $JobsDir ("tmp_{0}.mp4" -f $PID)
$secs = [math]::Round($sel.Count / $Fps)
Set-Status 'running' ("Montando video com {0} fotos (~{1} s)..." -f $sel.Count, $secs) $sel.Count

$ffOut = & $FfmpegExe -hide_banner -v error -y -f concat -safe 0 -r $Fps -i $listFile `
    -c:v libx264 -preset medium -crf $VideoCrf -pix_fmt yuv420p -movflags +faststart $tmpOut 2>&1 | Out-String
$code = $LASTEXITCODE
Remove-Item -Path $listFile -ErrorAction SilentlyContinue

if ($code -eq 0 -and (Test-Path $tmpOut)) {
    Move-Item -Path $tmpOut -Destination $outPath -Force
    $mb = [math]::Round((Get-Item $outPath).Length / 1MB, 1)
    Write-Log "OK: $outName ($($sel.Count) fotos, $mb MB)"
    Set-Status 'done' ("Pronto: {0} fotos, {1} MB." -f $sel.Count, $mb) $sel.Count
    exit 0
} else {
    Remove-Item -Path $tmpOut -ErrorAction SilentlyContinue
    Write-Log "ERRO ao gerar $outName (codigo $code): $ffOut"
    Set-Status 'error' "Falha no FFmpeg (codigo $code). Veja logs\timelapse.log." $sel.Count
    exit 1
}
