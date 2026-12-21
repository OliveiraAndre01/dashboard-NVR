# Testa a conexao RTSP: mostra codec/resolucao e salva um quadro em test.jpg
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')

foreach ($exe in @($FfmpegExe, $FfprobeExe)) {
    if (-not (Test-Path $exe)) { Write-Host "Nao encontrei $exe" -ForegroundColor Red; exit 1 }
}

Write-Host "`n== Informacoes do stream ==" -ForegroundColor Cyan
& $FfprobeExe -v error -rtsp_transport tcp -select_streams v:0 `
    -show_entries stream=codec_name,width,height,avg_frame_rate `
    -of default=noprint_wrappers=1 $RtspUrl
if ($LASTEXITCODE -ne 0) {
    Write-Host "Falha ao abrir o stream. Confira IP, porta, usuario/senha e o numero do canal." -ForegroundColor Red
    exit 1
}

$out = Join-Path $BaseDir 'test.jpg'
Write-Host "`n== Capturando um quadro ==" -ForegroundColor Cyan
& $FfmpegExe -hide_banner -loglevel error -rtsp_transport tcp -i $RtspUrl `
    -frames:v 1 -qmin 1 -q:v $JpegQuality -y $out
if ($LASTEXITCODE -eq 0 -and (Test-Path $out)) {
    $kb = [math]::Round((Get-Item $out).Length / 1KB)
    Write-Host "OK: $out ($kb KB). Abra a imagem e confira se e a lente fixa." -ForegroundColor Green
} else {
    Write-Host "Falha ao capturar o quadro." -ForegroundColor Red
    exit 1
}
