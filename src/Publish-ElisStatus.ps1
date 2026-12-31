param([Parameter(Mandatory=$true)][string]$PublicDirectory)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ElisStatus.ps1')
if (-not [IO.Directory]::Exists($PublicDirectory)) { throw 'Public directory must already exist' }
$status = Get-ElisStatus
$target = Join-Path $PublicDirectory 'status.json'
# Write outside of public directory? Same directory for atomic replacement, content is already filtered.
$tmp = Join-Path $PublicDirectory ('status-' + [Guid]::NewGuid().ToString('N') + '.tmp')
try {
    [IO.File]::WriteAllText($tmp, ($status | ConvertTo-Json -Depth 6 -Compress), (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($target)) { [IO.File]::Replace($tmp, $target, [System.Management.Automation.Language.NullString]::Value) }
    else { [IO.File]::Move($tmp, $target) }
} finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
