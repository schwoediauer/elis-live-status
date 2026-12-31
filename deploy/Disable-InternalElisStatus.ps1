# Safe rollback: close internal data & login, stop only the internal scheduled task.
$ErrorActionPreference='Stop'
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
$path='C:\inetpub\elis-live-status-internal\Web.config';$doc=[xml](Get-Content -LiteralPath $path -Raw)
foreach($key in @('PrivateDataEnabled','InternalEnabled')){($doc.configuration.appSettings.add|Where-Object key -eq $key).value='false'}
$doc.Save($path)
$t=Get-ScheduledTask -TaskName 'ELIS Live Status - Internal Refresh' -ErrorAction SilentlyContinue
if($t){Stop-ScheduledTask -TaskName $t.TaskName -ErrorAction SilentlyContinue;Disable-ScheduledTask -TaskName $t.TaskName|Out-Null}
'Internal access disabled; original ELIS and public status unchanged. Protected files retained for controlled recovery.'
