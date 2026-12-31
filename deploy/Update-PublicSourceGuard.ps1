# Patch only the already-installed public V0.4 parser to enforce the confirmed source enum.
# No change to public HTML/JS/CSS, IIS, task, or ELIS service.
param([Parameter(Mandatory=$true)][string]$SourceRoot,[switch]$ApplySourceGuard)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $ApplySourceGuard){throw 'Explicit source-guard update required'}
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
$dest='C:\Program Files\ELIS-Live-Status\ElisStatus.ps1'
$backup='C:\Program Files\ELIS-Live-Status\backup-v0.4-public-source\ElisStatus.ps1'
$from=Join-Path $SourceRoot 'src\ElisStatus.ps1'
$old='df5e853ea960ce9ec1a0ea8b32449f7126768d12aea8e7295fedb49d66447ea1'
$new='24bb594b6972b1e52374cf25d7e0de10d0c70bd124a1c0fb613bd1a94cc3351e'
if((Get-FileHash -LiteralPath $dest).Hash -ne $old -or (Get-FileHash -LiteralPath $from).Hash -ne $new -or (Test-Path -LiteralPath (Split-Path $backup -Parent))){throw 'Unexpected source/destination state'}
New-Item -ItemType Directory -Path (Split-Path $backup -Parent)|Out-Null
Copy-Item -LiteralPath $dest -Destination $backup
if((Get-FileHash -LiteralPath $backup).Hash -ne $old){throw 'Backup mismatch'}
$acl=(Get-Acl -LiteralPath $dest).Sddl
$tmp=Join-Path (Split-Path $dest -Parent) ('parser-'+[Guid]::NewGuid().ToString('N')+'.tmp')
try{
 Copy-Item -LiteralPath $from -Destination $tmp
 if((Get-FileHash -LiteralPath $tmp).Hash -ne $new){throw 'Hash mismatch'}
 [IO.File]::Replace($tmp,$dest,[System.Management.Automation.Language.NullString]::Value)
 if((Get-FileHash -LiteralPath $dest).Hash -ne $new -or (Get-Acl -LiteralPath $dest).Sddl -ne $acl){throw 'Verification failed'}
 'UPDATED: public source guard (WAS, Manuell only; internal data still excluded)'
} catch {
 Copy-Item -LiteralPath $backup -Destination $tmp -Force
 [IO.File]::Replace($tmp,$dest,[System.Management.Automation.Language.NullString]::Value)
 throw 'Update failed; restored verified public V0.4 parser'
} finally {if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}
Get-ScheduledTaskInfo -TaskName 'ELIS Live Status - Refresh'|Select-Object LastRunTime,LastTaskResult,NextRunTime
