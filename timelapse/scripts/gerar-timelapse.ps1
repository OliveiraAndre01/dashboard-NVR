# ============================================================
#  Timelapse - janela para gerar videos no proprio PC
#  Abra pelo atalho "Gerar Time-lapse" na Area de Trabalho
# ============================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
. (Join-Path $Root 'web-defaults.ps1')
New-Item -ItemType Directory -Force -Path $VideosDir, $JobsDir | Out-Null

function T([string]$s) { [regex]::Unescape($s) }   # texto com acentos em ASCII

# ---------- janela ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = T 'Gerar time-lapse'
$form.Size = New-Object System.Drawing.Size(460, 400)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

function Add-Label($text, $x, $y, $w = 120) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, 24)
    $form.Controls.Add($l); return $l
}

Add-Label (T 'De') 20 24 | Out-Null
$dtFrom = New-Object System.Windows.Forms.DateTimePicker
$dtFrom.Format = 'Short'; $dtFrom.Location = New-Object System.Drawing.Point(150, 20); $dtFrom.Width = 270
$form.Controls.Add($dtFrom)

Add-Label (T 'At\u00e9') 20 64 | Out-Null
$dtTo = New-Object System.Windows.Forms.DateTimePicker
$dtTo.Format = 'Short'; $dtTo.Location = New-Object System.Drawing.Point(150, 60); $dtTo.Width = 270
$form.Controls.Add($dtTo)

Add-Label (T 'Velocidade') 20 104 | Out-Null
$cbFps = New-Object System.Windows.Forms.ComboBox
$cbFps.DropDownStyle = 'DropDownList'; $cbFps.Location = New-Object System.Drawing.Point(150, 100); $cbFps.Width = 270
foreach ($f in 15, 24, 30, 60) { [void]$cbFps.Items.Add("$f fotos por segundo") }
$cbFps.SelectedIndex = 2
$form.Controls.Add($cbFps)
$fpsValues = @(15, 24, 30, 60)

Add-Label (T 'Usar') 20 144 | Out-Null
$cbStep = New-Object System.Windows.Forms.ComboBox
$cbStep.DropDownStyle = 'DropDownList'; $cbStep.Location = New-Object System.Drawing.Point(150, 140); $cbStep.Width = 270
$stepValues = @(1, 2, 3, 6, 15, 30)
$stepText = @('todas as fotos', '1 a cada 2 fotos', '1 a cada 3 fotos', '1 a cada 6 fotos', '1 a cada 15 fotos', '1 a cada 30 fotos')
foreach ($s in $stepText) { [void]$cbStep.Items.Add($s) }
$cbStep.SelectedIndex = 0
$form.Controls.Add($cbStep)

$lblEst = New-Object System.Windows.Forms.Label
$lblEst.Location = New-Object System.Drawing.Point(20, 182); $lblEst.Size = New-Object System.Drawing.Size(400, 44)
$lblEst.ForeColor = [System.Drawing.Color]::DimGray
$form.Controls.Add($lblEst)

$btnGo = New-Object System.Windows.Forms.Button
$btnGo.Text = T 'Gerar v\u00eddeo'; $btnGo.Location = New-Object System.Drawing.Point(20, 232); $btnGo.Size = New-Object System.Drawing.Size(400, 38)
$form.Controls.Add($btnGo)

$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Location = New-Object System.Drawing.Point(20, 280); $bar.Size = New-Object System.Drawing.Size(400, 10)
$bar.Style = 'Marquee'; $bar.Visible = $false
$form.Controls.Add($bar)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(20, 296); $lblStatus.Size = New-Object System.Drawing.Size(400, 24)
$form.Controls.Add($lblStatus)

$btnOpen = New-Object System.Windows.Forms.Button
$btnOpen.Text = T 'Abrir v\u00eddeo'; $btnOpen.Location = New-Object System.Drawing.Point(20, 324); $btnOpen.Size = New-Object System.Drawing.Size(195, 30)
$btnOpen.Enabled = $false
$form.Controls.Add($btnOpen)

$btnFolder = New-Object System.Windows.Forms.Button
$btnFolder.Text = T 'Abrir pasta de v\u00eddeos'; $btnFolder.Location = New-Object System.Drawing.Point(225, 324); $btnFolder.Size = New-Object System.Drawing.Size(195, 30)
$form.Controls.Add($btnFolder)

# ---------- estimativa com as fotos reais ----------
function Update-Estimate {
    $d0 = $dtFrom.Value.Date; $d1 = $dtTo.Value.Date
    if ($d1 -lt $d0) { $t = $d0; $d0 = $d1; $d1 = $t }
    $n = 0; $days = 0
    for ($d = $d0; $d -le $d1; $d = $d.AddDays(1)) {
        $dir = Join-Path $FramesDir $d.ToString('yyyy-MM-dd')
        if (Test-Path $dir) {
            $c = [IO.Directory]::GetFiles($dir, '*.jpg').Length
            if ($c -gt 0) { $n += $c; $days++ }
        }
    }
    $step = $stepValues[$cbStep.SelectedIndex]; $fps = $fpsValues[$cbFps.SelectedIndex]
    $used = [math]::Ceiling($n / $step)
    $secs = [math]::Round($used / $fps)
    $dur = if ($secs -ge 60) { '{0} min {1} s' -f [math]::Floor($secs / 60), ($secs % 60) } else { "$secs s" }
    if ($n -eq 0) { $lblEst.Text = T 'N\u00e3o h\u00e1 fotos nesse per\u00edodo.' }
    else { $lblEst.Text = (T '{0} dia(s) com fotos, {1} fotos. V\u00eddeo de ~{2}.') -f $days, $n.ToString('N0'), $dur }
    $btnGo.Enabled = ($n -ge 2)
}
$dtFrom.Add_ValueChanged({ if ($dtTo.Value -lt $dtFrom.Value) { $dtTo.Value = $dtFrom.Value }; Update-Estimate })
$dtTo.Add_ValueChanged({ Update-Estimate })
$cbFps.Add_SelectedIndexChanged({ Update-Estimate })
$cbStep.Add_SelectedIndexChanged({ Update-Estimate })

# ---------- gerar ----------
$script:proc = $null; $script:jobId = ''; $script:outFile = ''
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1000

$btnGo.Add_Click({
    $from = $dtFrom.Value.ToString('yyyy-MM-dd'); $to = $dtTo.Value.ToString('yyyy-MM-dd')
    $fps = $fpsValues[$cbFps.SelectedIndex]; $step = $stepValues[$cbStep.SelectedIndex]
    $script:jobId = 'local-' + (Get-Date).ToString('yyyyMMdd-HHmmss')
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$Root\make-timelapse.ps1`" -From $from -To $to -Fps $fps -Step $step -JobId $($script:jobId)"
    $script:proc = Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden -PassThru
    $btnGo.Enabled = $false; $btnOpen.Enabled = $false
    $bar.Visible = $true
    $lblStatus.ForeColor = [System.Drawing.Color]::Black
    $lblStatus.Text = T 'Gerando o v\u00eddeo...'
    $timer.Start()
})

$timer.Add_Tick({
    $jf = Join-Path $JobsDir "$($script:jobId).json"
    $job = $null
    if (Test-Path $jf) { try { $job = Get-Content -Raw $jf | ConvertFrom-Json } catch { } }
    if ($job -and $job.message) { $lblStatus.Text = $job.message }
    if ($script:proc -and $script:proc.HasExited) {
        $timer.Stop(); $bar.Visible = $false; $btnGo.Enabled = $true
        if ($job -and $job.state -eq 'done') {
            $script:outFile = Join-Path $VideosDir $job.output
            $lblStatus.ForeColor = [System.Drawing.Color]::DarkGreen
            $lblStatus.Text = (T 'Pronto: {0}') -f $job.output
            $btnOpen.Enabled = $true
        } else {
            $lblStatus.ForeColor = [System.Drawing.Color]::DarkRed
            if (-not $job) { $lblStatus.Text = 'Falhou. Veja ' + (Join-Path $LogDir 'timelapse.log') }
        }
        Remove-Item $jf -ErrorAction SilentlyContinue   # pedido local nao aparece na pagina web
    }
})

$btnOpen.Add_Click({ if ($script:outFile -and (Test-Path $script:outFile)) { Start-Process $script:outFile } })
$btnFolder.Add_Click({ Start-Process explorer.exe $VideosDir })

Update-Estimate
[void]$form.ShowDialog()
