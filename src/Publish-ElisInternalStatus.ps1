param([switch]$ConfirmedPrivateDirectory)
$ErrorActionPreference='Stop'
if(-not $ConfirmedPrivateDirectory){throw 'Private directory and ACL must be verified before running.'}
. (Join-Path $PSScriptRoot 'ElisStatus.ps1')
$dir='C:\ProgramData\ELIS-Live-Status-Internal'
if(-not [IO.Directory]::Exists($dir)) { throw 'Private directory must already exist' }
if((Get-Item -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Private directory must not be a reparse point'}
$status=Get-ElisInternalStatus
$target=Join-Path $dir 'status.json';$tmp=Join-Path $dir ('status-'+[Guid]::NewGuid().ToString('N')+'.tmp')
try {
 [IO.File]::WriteAllText($tmp,($status|ConvertTo-Json -Depth 6 -Compress),(New-Object Text.UTF8Encoding($false)))
 if([IO.File]::Exists($target)){[IO.File]::Replace($tmp,$target,[System.Management.Automation.Language.NullString]::Value)}
 else{[IO.File]::Move($tmp,$target)}
} finally {if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
