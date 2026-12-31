# Activate private snapshots only after real login, membership/revocation, HTTPS and
# anonymous direct-access tests passed. No public link changes here.
param([Parameter(Mandatory=$true)][string]$SourceRoot,[switch]$VerifiedOwnActiveReserveGroup,[switch]$VerifiedLiveLoginAndRevocation,[switch]$RawPortsRestricted)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not($VerifiedOwnActiveReserveGroup -and $VerifiedLiveLoginAndRevocation -and $RawPortsRestricted)){throw 'Prerequisite checks not confirmed'}
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
Import-Module WebAdministration
$pool='ELIS-Live-Status-Internal';$web='C:\inetpub\elis-live-status-internal';$program='C:\Program Files\ELIS-Live-Status-Internal';$private='C:\ProgramData\ELIS-Live-Status-Internal';$task='ELIS Live Status - Internal Refresh'
$src=(Resolve-Path -LiteralPath $SourceRoot).Path
$doc=[xml](Get-Content -LiteralPath (Join-Path $web 'Web.config') -Raw)
$enable=$doc.configuration.appSettings.add|Where-Object key -eq 'InternalEnabled'
$data=$doc.configuration.appSettings.add|Where-Object key -eq 'PrivateDataEnabled'
if($enable.value -ne 'true' -or $data.value -ne 'false'){throw 'Login test must be enabled and data disabled'}
if((Test-Path $program) -or (Test-Path $private) -or (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue)){throw 'Existing private deployment; inspect before retry'}
function Set-NarrowAcl([string]$path,[bool]$snapshot) {
 $acl=New-Object Security.AccessControl.DirectorySecurity;$acl.SetAccessRuleProtection($true,$false)
 $rules=@{'S-1-5-18'='FullControl';'S-1-5-32-544'='FullControl';'S-1-5-19'='ReadAndExecute'}
 if($snapshot){$rules['S-1-5-19']='Modify'}
 foreach($sid in $rules.Keys){$id=New-Object Security.Principal.SecurityIdentifier($sid);$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($id,$rules[$sid],'ContainerInherit,ObjectInherit','None','Allow')))}
 if($snapshot){$id=New-Object Security.Principal.NTAccount("IIS AppPool\$pool");$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($id,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow')))}
 $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')));Set-Acl -LiteralPath $path -AclObject $acl
}
New-Item -ItemType Directory -Path $program,$private|Out-Null
Set-NarrowAcl $program $false;Set-NarrowAcl $private $true
foreach($f in @('ElisStatus.ps1','Publish-ElisInternalStatus.ps1')){Copy-Item -LiteralPath (Join-Path $src "src\$f") -Destination $program;if((Get-FileHash (Join-Path $src "src\$f")).Hash -ne (Get-FileHash (Join-Path $program $f)).Hash){throw 'Copy verification failed'}}
$account=(New-Object Security.Principal.SecurityIdentifier('S-1-5-19')).Translate([Security.Principal.NTAccount]).Value
$principal=New-ScheduledTaskPrincipal -UserId $account -LogonType ServiceAccount -RunLevel Limited
$action=New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "C:\Program Files\ELIS-Live-Status-Internal\Publish-ElisInternalStatus.ps1" -ConfirmedPrivateDirectory' -WorkingDirectory $program
$a=(Get-Date).AddMinutes(1);$a=$a.AddSeconds(-$a.Second+10).AddMilliseconds(-$a.Millisecond)
$tr1=New-ScheduledTaskTrigger -Once -At $a -RepetitionInterval (New-TimeSpan -Minutes 1);$tr2=New-ScheduledTaskTrigger -Once -At $a.AddSeconds(30) -RepetitionInterval (New-TimeSpan -Minutes 1)
$settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Seconds 20) -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $task -Action $action -Trigger @($tr1,$tr2) -Settings $settings -Principal $principal -Description 'Filtered internal ELIS status, isolated snapshot outside webroot'|Out-Null
Start-ScheduledTask -TaskName $task
for($i=0;$i -lt 15;$i++){Start-Sleep -Seconds 1;if((Get-ScheduledTask -TaskName $task).State -ne 'Running' -and (Test-Path (Join-Path $private 'status.json'))){break}}
$info=Get-ScheduledTaskInfo -TaskName $task
if($info.LastTaskResult -ne 0 -or -not(Test-Path (Join-Path $private 'status.json'))){throw 'Snapshot failed; data route remains disabled'}
$status=Get-Content -LiteralPath (Join-Path $private 'status.json') -Raw|ConvertFrom-Json
if($status.version -ne 1 -or $status.state -notin @('idle','active','unavailable') -or ([DateTimeOffset]::UtcNow-[DateTimeOffset]::Parse($status.checkedAt)).TotalSeconds -gt 120){throw 'Invalid/stale snapshot; data route remains disabled'}
# Test the unauthenticated API before enabling real data, then again afterwards.
$url='https://service.ff-kleinraming.at/einsatzstatus-intern/index.ashx?view=status'
function Confirm-Unauthorized {
 $code=& curl.exe --resolve 'service.ff-kleinraming.at:443:127.0.0.1' --noproxy '*' --connect-timeout 5 --max-time 10 -sS -o NUL -w '%{http_code}' $url
 if($LASTEXITCODE -ne 0 -or $code -ne '401'){throw 'Anonymous HTTPS check failed'}
}
Confirm-Unauthorized
$data.value='true';$doc.Save((Join-Path $web 'Web.config'))
try{Confirm-Unauthorized}catch{$data.value='false';$doc.Save((Join-Path $web 'Web.config'));throw 'Anonymous check failed; private data disabled'}
'Private data enabled; anonymous 401 verified. Public link still unchanged. Test authorized view and logout again.'
