# Public-only upgrade of the reviewed V0.3 files. No internal endpoint, IIS, task, firewall or ELIS service changes.
param([switch]$Rollback, [switch]$PublicAlarmLevelOnly, [switch]$IncidentSourcePublicationConfirmed, [string]$SourceRoot = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator required' }
$backup = 'C:\Program Files\ELIS-Live-Status\backup-v0.3'
$task = Get-ScheduledTask -TaskName 'ELIS Live Status - Refresh'
if ($task.Principal.RunLevel -ne 'Limited' -or $task.Principal.LogonType -ne 'ServiceAccount') { throw 'Unexpected task principal' }
$files = @(
    @{ Source = 'src\ElisStatus.ps1'; Destination = 'C:\Program Files\ELIS-Live-Status\ElisStatus.ps1'; Old = '206653b7816e9491bff256fe6c4d52d25512c844001301f0b41eaf3bc84d4100'; New = 'df5e853ea960ce9ec1a0ea8b32449f7126768d12aea8e7295fedb49d66447ea1' }
    @{ Source = 'public\status.css'; Destination = 'C:\inetpub\elis-live-status\status.css'; Old = '16e9a0ced2802066740961703e23de878c731b728f0d832eed90bd8d404ad287'; New = '005f9c8026009b49c13d1903e5759bab72c23aa86f32ba6e627d7aa1759e118a' }
    @{ Source = 'public\status.js'; Destination = 'C:\inetpub\elis-live-status\status.js'; Old = 'cc7d11a4c932f227ba7a472f17f5929ba506cac81ba1255d00dff875e4ed7674'; New = '8384ff9894051189516caee800d9793479b62ab3a7bad26318e4db5849437a3d' }
)
function Confirm-Hash([string]$Path,[string]$Expected) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-FileHash -LiteralPath $Path).Hash -ne $Expected) { throw "Unexpected hash: $Path" }
}
function Replace-CheckedFile([string]$Source,[string]$Destination,[string]$Expected) {
    Confirm-Hash $Source $Expected
    $tmp = Join-Path (Split-Path $Destination -Parent) ('upgrade-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $before = (Get-Acl -LiteralPath $Destination).Sddl
    try {
        [IO.File]::Copy($Source,$tmp)
        Confirm-Hash $tmp $Expected
        [IO.File]::Replace($tmp,$Destination,[System.Management.Automation.Language.NullString]::Value)
        Confirm-Hash $Destination $Expected
        if ((Get-Acl -LiteralPath $Destination).Sddl -ne $before) { throw "ACL changed: $Destination" }
    } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }
}
if (-not $Rollback -and (-not $PublicAlarmLevelOnly -or -not $IncidentSourcePublicationConfirmed)) { throw 'Release blocked: confirm independent authorized incident source, then explicitly select public-only alarm-level release. No internal publication permitted.' }
if ($Rollback) {
    foreach ($f in $files) { Confirm-Hash (Join-Path $backup (Split-Path $f.Destination -Leaf)) $f.Old; Confirm-Hash $f.Destination $f.New }
    foreach ($f in $files) { Replace-CheckedFile (Join-Path $backup (Split-Path $f.Destination -Leaf)) $f.Destination $f.Old }
    Write-Output 'ROLLED BACK to V0.3; task unchanged.'
} else {
    if (Test-Path -LiteralPath $backup) { throw 'Existing backup: inspect before retry' }
    foreach ($f in $files) { Confirm-Hash (Join-Path $SourceRoot $f.Source) $f.New; Confirm-Hash $f.Destination $f.Old }
    New-Item -ItemType Directory -Path $backup | Out-Null
    foreach ($f in $files) { $dest=Join-Path $backup (Split-Path $f.Destination -Leaf); Copy-Item -LiteralPath $f.Destination -Destination $dest; Confirm-Hash $dest $f.Old }
    try {
        # Additive schema: either frontend works with old/new publisher; static assets first.
        foreach ($f in @($files[1],$files[2],$files[0])) { Replace-CheckedFile (Join-Path $SourceRoot $f.Source) $f.Destination $f.New }
        Write-Output 'UPGRADED public-only V0.4. Verify scheduled refresh, public JSON allowlist and HTTPS. No internal deployment.'
    } catch {
        foreach ($f in $files) { Replace-CheckedFile (Join-Path $backup (Split-Path $f.Destination -Leaf)) $f.Destination $f.Old }
        throw 'Upgrade failed; restored verified V0.3 files.'
    }
}
Get-ScheduledTaskInfo -TaskName $task.TaskName | Select-Object LastRunTime,LastTaskResult,NextRunTime
