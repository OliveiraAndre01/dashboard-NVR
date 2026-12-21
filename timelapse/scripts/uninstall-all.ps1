#Requires -RunAsAdministrator
# Remove servicos, firewall, tarefas e atalho. Fotos, videos e logs NAO sao apagados.
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Root 'config.ps1')
foreach ($s in 'TimelapseCapture', 'TimelapseWeb', 'TimelapseLive') {
    & $NssmExe stop $s *> $null
    & $NssmExe remove $s confirm
}
Get-NetFirewallRule -DisplayName 'Timelapse Web' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
foreach ($t in 'TimelapseDaily', 'TimelapseCleanup') { Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue }
Remove-Item (Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Gerar Time-lapse.lnk') -ErrorAction SilentlyContinue
Write-Host 'Timelapse removido. Fotos e videos continuam em' $BaseDir
