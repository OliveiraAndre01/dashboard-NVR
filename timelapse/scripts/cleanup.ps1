# ============================================================
#  Timelapse - limpeza diaria (tarefa agendada TimelapseCleanup)
#  1) apaga as pastas de fotos com mais de $RetentionDays dias
#  2) se as fotos passarem de $StorageBudgetGB, apaga os dias mais antigos
#     (nunca apaga o dia de hoje)
#  3) apaga videos com mais de $VideoRetentionDays dias (se > 0)
#  4) avisa no log se o disco tiver menos de $MinFreeGB livres
#  Teste sem apagar nada:  .\cleanup.ps1 -WhatIf
# ============================================================
param([switch]$WhatIf)
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogFile = Join-Path $LogDir 'cleanup.log'
function Write-Log([string]$msg) {
    if ($WhatIf) { $msg = "[SIMULACAO] $msg" }
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}
function Remove-Day($dir, [string]$why) {
    $m = Get-ChildItem -Path $dir.FullName -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum
    Write-Log ("Apagando {0} ({1} fotos, {2:N1} GB): {3}" -f $dir.Name, $m.Count, ($m.Sum / 1GB), $why)
    if (-not $WhatIf) { Remove-Item -LiteralPath $dir.FullName -Recurse -Force -ErrorAction Continue }
}

$today = (Get-Date).Date
$days = @(Get-ChildItem -Path $FramesDir -Directory -ErrorAction SilentlyContinue |
          Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}$' } | Sort-Object Name)

# 1) retencao por idade
$limit = $today.AddDays(-$RetentionDays)
$keep = New-Object System.Collections.Generic.List[object]
foreach ($d in $days) {
    $date = [datetime]::ParseExact($d.Name, 'yyyy-MM-dd', $null)
    if ($date -lt $limit) { Remove-Day $d "mais de $RetentionDays dias" } else { $keep.Add($d) }
}

# 2) orcamento de disco das fotos
$sizes = @{}
$total = 0.0
foreach ($d in $keep) {
    $s = [double](Get-ChildItem -Path $d.FullName -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    $sizes[$d.Name] = $s; $total += $s
}
$budget = [double]$StorageBudgetGB * 1GB
$i = 0
while ($total -gt $budget -and $i -lt $keep.Count) {
    $d = $keep[$i]; $i++
    if ($d.Name -eq $today.ToString('yyyy-MM-dd')) { break }
    Remove-Day $d ("fotos acima do limite de {0} GB" -f $StorageBudgetGB)
    $total -= $sizes[$d.Name]
}

# 3) videos antigos (opcional)
if ($VideoRetentionDays -gt 0 -and (Test-Path $VideosDir)) {
    $vlimit = $today.AddDays(-$VideoRetentionDays)
    Get-ChildItem -Path $VideosDir -Filter '*.mp4' -File | Where-Object { $_.LastWriteTime -lt $vlimit } | ForEach-Object {
        Write-Log ("Apagando video {0} (mais de {1} dias)" -f $_.Name, $VideoRetentionDays)
        if (-not $WhatIf) { Remove-Item -LiteralPath $_.FullName -Force }
    }
}

# 4) arquivos temporarios de geracao esquecidos e pedidos antigos
if (Test-Path $JobsDir) {
    Get-ChildItem -Path $JobsDir -File | Where-Object { $_.LastWriteTime -lt $today.AddDays(-7) } |
        ForEach-Object { if (-not $WhatIf) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue } }
}

$drive = (Get-Item $BaseDir).PSDrive
$freeGB = $drive.Free / 1GB
Write-Log ("Fotos: {0:N1} GB de {1} GB. Livre no disco {2}: {3:N0} GB." -f ($total / 1GB), $StorageBudgetGB, $drive.Name, $freeGB)
if ($freeGB -lt $MinFreeGB) {
    Write-Log ("ATENCAO: disco {0} com menos de {1} GB livres." -f $drive.Name, $MinFreeGB)
}
