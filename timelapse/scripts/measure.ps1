# Mede o armazenamento real e projeta o uso para o periodo de retencao
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')

$windowSeconds  = ([TimeSpan]::Parse($CaptureEnd) - [TimeSpan]::Parse($CaptureStart)).TotalSeconds
$expectedPerDay = [math]::Floor($windowSeconds / $IntervalSeconds)
$days = Get-ChildItem -Path $FramesDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name

$totalBytes = 0; $totalFiles = 0
$rows = foreach ($d in $days) {
    $m = Get-ChildItem -Path $d.FullName -Filter '*.jpg' -File | Measure-Object Length -Sum
    $bytes = [double]($m.Sum); $n = $m.Count
    $totalBytes += $bytes; $totalFiles += $n
    $avgKB = 0; if ($n) { $avgKB = [math]::Round($bytes / $n / 1KB) }
    [pscustomobject]@{
        Dia          = $d.Name
        Quadros      = $n
        'Esperado'   = $expectedPerDay
        'Tamanho MB' = [math]::Round($bytes / 1MB, 1)
        'Media KB'   = $avgKB
    }
}
$rows | Format-Table -AutoSize

if ($totalFiles -eq 0) { Write-Host 'Nenhum quadro encontrado ainda.'; exit 0 }

$avgBytes  = $totalBytes / $totalFiles
$perDayGB  = $avgBytes * $expectedPerDay / 1GB
$capDays   = $RetentionDays * $CaptureDays.Count / 7   # dias com captura dentro da retencao
$projGB    = $perDayGB * $capDays
$pct       = $projGB / $StorageBudgetGB * 100

Write-Host ('Quadros medidos ........ {0:N0}' -f $totalFiles)
Write-Host ('Media por quadro ....... {0:N0} KB' -f ($avgBytes / 1KB))
Write-Host ('Estimativa por dia ..... {0:N2} GB' -f $perDayGB)
Write-Host ('Projecao {0} dias ....... {1:N0} GB de {2} GB ({3:N0}%), ~{4:N0} dias com captura' -f $RetentionDays, $projGB, $StorageBudgetGB, $pct, $capDays)

$drive = (Get-Item $BaseDir).PSDrive
Write-Host ('Livre no disco {0}: ..... {1:N0} GB' -f $drive.Name, ($drive.Free / 1GB))

if ($pct -gt 85) { Write-Host 'Atencao: a projecao passa de 85% do orcamento. Considere aumentar $JpegQuality.' -ForegroundColor Yellow }
else             { Write-Host 'Projecao dentro do orcamento.' -ForegroundColor Green }
Write-Host "Obs.: a media so e representativa depois de pelo menos um dia completo ($CaptureStart-$CaptureEnd)."
