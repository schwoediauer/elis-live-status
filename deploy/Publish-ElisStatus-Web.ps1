# Publish ONLY the already staged public JSON+static assets over HTTPS. No ELIS service changes.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module WebAdministration
$site = 'Default Web Site'
$alias = 'einsatzstatus'
$folder = 'C:\inetpub\elis-live-status'
$task = 'ELIS Live Status - Refresh'
$location = "$site/$alias"
$pspath = 'MACHINE/WEBROOT/APPHOST'
$info = Get-ScheduledTaskInfo -TaskName $task
if ($info.LastTaskResult -ne 0) { throw 'Scheduled refresh has not succeeded' }
$data = Get-Content (Join-Path $folder 'status.json') -Raw | ConvertFrom-Json
if ($data.version -ne 1 -or $data.state -notin @('idle','active') -or ([DateTimeOffset]::UtcNow - [DateTimeOffset]::Parse($data.checkedAt)).TotalSeconds -gt 120) { throw 'No fresh validated status' }
$expected = @('index.html','status.css','status.js','status.json')
$actual = @(Get-ChildItem -LiteralPath $folder | Select-Object -ExpandProperty Name)
if ((Compare-Object ($expected | Sort-Object) ($actual | Sort-Object))) {throw 'Unexpected files in publication folder'}
if (-not (Get-WebBinding -Name $site -Protocol 'https' | Where-Object bindingInformation -eq '*:443:service.ff-kleinraming.at')) {throw 'Expected HTTPS binding missing'}
if (Get-WebVirtualDirectory -Site $site | Where-Object path -eq "/$alias") {throw 'Existing virtual path; no changes made'}
# Scoped IIS configuration before mapping the new path. No site-wide changes.
Set-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/security/access' -Name 'sslFlags' -Value 'Ssl'
Set-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/directoryBrowse' -Name 'enabled' -Value $false
Set-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/handlers' -Name 'accessPolicy' -Value 'Read'
Set-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/security/requestFiltering/fileExtensions' -Name 'allowUnlisted' -Value $false
foreach ($ext in @('.html','.css','.js','.json')) {
    $existing = Get-WebConfigurationProperty -PSPath $pspath -Location $location -Filter "system.webServer/security/requestFiltering/fileExtensions/add[@fileExtension='$ext']" -Name 'allowed'
    if ($null -eq $existing -or $null -eq $existing.Value) { Add-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/security/requestFiltering/fileExtensions' -Name '.' -Value @{fileExtension=$ext;allowed=$true} }
    elseif (-not $existing.Value) { throw "Inherited restriction: $ext; no directory created" }
}
Set-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/staticContent/clientCache' -Name 'cacheControlMode' -Value 'DisableCache'
# Verify scoped protections before creating the virtual directory.
Get-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/security/access' -Name 'sslFlags'
Get-WebConfigurationProperty -PSPath $pspath -Location $location -Filter 'system.webServer/security/requestFiltering/fileExtensions' -Name 'allowUnlisted'
New-WebVirtualDirectory -Site $site -Name $alias -PhysicalPath $folder | Out-Null
Write-Output 'PUBLISHED: https://service.ff-kleinraming.at/einsatzstatus/index.html'
