# Stage ELIS-Live-Status V0.3 in isolated directories. Does NOT publish IIS content.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$src = 'C:\ELIS Daten\elis-live-status-test-v0.3'
$program = 'C:\Program Files\ELIS-Live-Status'
$public = 'C:\inetpub\elis-live-status'
$task = 'ELIS Live Status - Refresh'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator required for staging' }
if ((Test-Path $program) -or (Test-Path $public) -or (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue)) { throw 'Existing installation: no changes made' }
$files = @{
    'src\ElisStatus.ps1' = '206653b7816e9491bff256fe6c4d52d25512c844001301f0b41eaf3bc84d4100'
    'src\Publish-ElisStatus.ps1' = '157a24e4b89843ba1895a1be0802d51de0e84422a8e035059c1f7a7e6589e1a9'
    'public\index.html' = '0215630fc9b9e77734de59a61049e527326ad5422cd9d646e0717a1577f043a1'
    'public\status.css' = '16e9a0ced2802066740961703e23de878c731b728f0d832eed90bd8d404ad287'
    'public\status.js' = 'cc7d11a4c932f227ba7a472f17f5929ba506cac81ba1255d00dff875e4ed7674'
}
foreach ($f in $files.Keys) { if ((Get-FileHash (Join-Path $src $f) -Algorithm SHA256).Hash -ne $files[$f]) { throw "Hash mismatch $f" } }
Import-Module WebAdministration
$site = Get-Website -Name 'Default Web Site'
if ($site.State -ne 'Started' -or (Get-WebVirtualDirectory -Site 'Default Web Site' | Where-Object path -eq '/einsatzstatus')) { throw 'Unexpected site state, no changes made' }
function Set-DirectoryRights([string]$Path, [bool]$IsPublic) {
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $rules = @{'S-1-5-18' = 'FullControl'; 'S-1-5-32-544' = 'FullControl'; 'S-1-5-19' = 'ReadAndExecute'}
    if ($IsPublic) { $rules['S-1-5-19'] = 'Modify'; $rules['S-1-5-17'] = 'ReadAndExecute'; $rules['S-1-5-32-568'] = 'ReadAndExecute' }
    foreach ($sid in $rules.Keys) {
        $identity = New-Object Security.Principal.SecurityIdentifier($sid)
        $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity, $rules[$sid], 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $acl.AddAccessRule($rule)
    }
    $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    Set-Acl -LiteralPath $Path -AclObject $acl
}
New-Item -ItemType Directory -Path $program,$public | Out-Null
Set-DirectoryRights $program $false
Set-DirectoryRights $public $true
foreach ($f in $files.Keys) {
    $dest = if ($f.StartsWith('src\')) {$program} else {$public}
    $target = Join-Path $dest (Split-Path $f -Leaf)
    Copy-Item -LiteralPath (Join-Path $src $f) -Destination $target
    if ((Get-FileHash $target -Algorithm SHA256).Hash -ne $files[$f]) { throw "Copied file hash mismatch $f" }
}
# Only this task is permitted to run the reviewed script. Machine/user policy is unchanged.
$account = (New-Object Security.Principal.SecurityIdentifier('S-1-5-19')).Translate([Security.Principal.NTAccount]).Value
$principal = New-ScheduledTaskPrincipal -UserId $account -LogonType ServiceAccount -RunLevel Limited
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "C:\Program Files\ELIS-Live-Status\Publish-ElisStatus.ps1" -PublicDirectory "C:\inetpub\elis-live-status"' -WorkingDirectory $program
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Seconds 20) -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Filtered ELIS status; local XML only; no raw data or addresses' | Out-Null
Start-ScheduledTask -TaskName $task
Write-Output 'STAGED: no IIS publication. Verify task result and generated JSON before exposing.'
Get-ScheduledTask -TaskName $task | Select-Object TaskName,State
