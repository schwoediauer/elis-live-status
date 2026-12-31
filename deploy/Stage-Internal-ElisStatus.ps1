# Stage a separate x86 IIS application. NOTHING is enabled, no incident file is created
# and no existing ELIS/Public status site, task or authentication state is changed.
param([Parameter(Mandatory=$true)][string]$SourceRoot, [switch]$StageOnly)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $StageOnly){throw 'Only -StageOnly is permitted; login and data require separate checks.'}
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
Import-Module WebAdministration
$site='Default Web Site';$alias='einsatzstatus-intern';$pool='ELIS-Live-Status-Internal';$web='C:\inetpub\elis-live-status-internal';$loc="$site/$alias";$pspath='MACHINE/WEBROOT/APPHOST'
$src=(Resolve-Path -LiteralPath $SourceRoot).Path
if((Get-Website -Name $site).State -ne 'Started' -or -not(Get-WebBinding -Name $site -Protocol 'https'|Where-Object bindingInformation -eq '*:443:service.ff-kleinraming.at')){throw 'Expected site and HTTPS binding missing'}
if((Test-Path -LiteralPath $web) -or (Test-Path "IIS:\AppPools\$pool") -or (Get-WebApplication -Site $site|Where-Object path -eq "/$alias") -or (Get-WebVirtualDirectory -Site $site|Where-Object path -eq "/$alias")){throw 'Internal installation already exists; no change'}
# Build using the installed exact vendor library; tests must pass.
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File (Join-Path $src 'internal\tests\Build-And-Test.ps1')
if($LASTEXITCODE -ne 0){throw 'Build failed'}
$config=[xml](Get-Content -LiteralPath (Join-Path $src 'internal\Web.config') -Raw)
foreach($key in @('InternalEnabled','PrivateDataEnabled')){
 if(($config.configuration.appSettings.add|Where-Object key -eq $key).value -ne 'false'){throw 'Config must be disabled initially'}
}
# Resolve installed vendor dependencies from metadata ONLY; never copy ELIS config, data, logs, or credentials.
$vendor='C:\Program Files (x86)\Feuerwehr\ELIS Service'
$deps=@{};$queue=New-Object 'System.Collections.Generic.Queue[string]';$queue.Enqueue('ELISWCFClient')
while($queue.Count){
 $name=$queue.Dequeue()
 if($deps.ContainsKey($name)){continue}
 $file=Join-Path $vendor ($name+'.dll')
 if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw "Vendor assembly missing: $name"}
 $assembly=[Reflection.Assembly]::ReflectionOnlyLoadFrom($file)
 if($assembly.GetName().Name -ne $name){throw 'Assembly name mismatch'}
 $deps[$name]=$file
 foreach($ref in $assembly.GetReferencedAssemblies()){
  if(-not $deps.ContainsKey($ref.Name) -and (Test-Path -LiteralPath (Join-Path $vendor ($ref.Name+'.dll')) -PathType Leaf)){$queue.Enqueue($ref.Name)}
 }
}
function Set-NarrowAcl([string]$path,[string]$appPool,[string]$localServiceRight) {
 $acl=New-Object Security.AccessControl.DirectorySecurity
 $acl.SetAccessRuleProtection($true,$false)
 foreach($entry in @(@('S-1-5-18','FullControl'),@('S-1-5-32-544','FullControl'))){
  $sid=New-Object Security.Principal.SecurityIdentifier($entry[0])
  $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid,$entry[1],'ContainerInherit,ObjectInherit','None','Allow')))
 }
 if($appPool){$id=New-Object Security.Principal.NTAccount("IIS AppPool\$appPool");$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($id,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow')))}
 if($localServiceRight){$sid=New-Object Security.Principal.SecurityIdentifier('S-1-5-19');$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid,$localServiceRight,'ContainerInherit,ObjectInherit','None','Allow')))}
 $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
 Set-Acl -LiteralPath $path -AclObject $acl
}
New-WebAppPool -Name $pool|Out-Null
Set-ItemProperty "IIS:\AppPools\$pool" -Name managedRuntimeVersion -Value 'v4.0'
Set-ItemProperty "IIS:\AppPools\$pool" -Name managedPipelineMode -Value 'Integrated'
Set-ItemProperty "IIS:\AppPools\$pool" -Name enable32BitAppOnWin64 -Value $true
Set-ItemProperty "IIS:\AppPools\$pool" -Name processModel.identityType -Value 'ApplicationPoolIdentity'
Set-ItemProperty "IIS:\AppPools\$pool" -Name processModel.maxProcesses -Value 1
New-Item -ItemType Directory -Path $web|Out-Null
Set-NarrowAcl $web $pool ''
New-Item -ItemType Directory -Path (Join-Path $web 'bin')|Out-Null
$copy=@{
 'internal\index.ashx'='index.ashx';'internal\Web.config'='Web.config';'public\status.css'='status.css';'public\status.js'='status.js';'mapdata\roads.json'='roads.json';'internal\build\ElisInternal.dll'='bin\ElisInternal.dll'
}
foreach($file in $copy.Keys){$from=Join-Path $src $file;$dest=Join-Path $web $copy[$file];Copy-Item -LiteralPath $from -Destination $dest;if((Get-FileHash $from).Hash -ne (Get-FileHash $dest).Hash){throw 'Copy verification failed'}}
foreach($dep in $deps.Values){$dest=Join-Path (Join-Path $web 'bin') (Split-Path $dep -Leaf);Copy-Item -LiteralPath $dep -Destination $dest;if((Get-FileHash $dep).Hash -ne (Get-FileHash $dest).Hash){throw 'Vendor copy verification failed'}}
# No route until SSL and extension restrictions are applied. Separate app pool.
Set-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter 'system.webServer/security/access' -Name 'sslFlags' -Value 'Ssl'
Set-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter 'system.webServer/directoryBrowse' -Name 'enabled' -Value $false
Set-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter 'system.webServer/handlers' -Name 'accessPolicy' -Value 'Read, Script'
Set-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter 'system.webServer/security/authentication/anonymousAuthentication' -Name 'userName' -Value ''
Set-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter 'system.webServer/security/requestFiltering/fileExtensions' -Name 'allowUnlisted' -Value $false
foreach($ext in @('.ashx','.css','.js','.json')){
 $existing=Get-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter "system.webServer/security/requestFiltering/fileExtensions/add[@fileExtension='$ext']" -Name 'allowed'
 if($null -eq $existing -or $null -eq $existing.Value){Add-WebConfigurationProperty -PSPath $pspath -Location $loc -Filter 'system.webServer/security/requestFiltering/fileExtensions' -Name '.' -Value @{fileExtension=$ext;allowed=$true}}
 elseif(-not $existing.Value){throw "Inherited restriction: $ext"}
}
New-WebApplication -Site $site -Name $alias -PhysicalPath $web -ApplicationPool $pool|Out-Null
# Both config switches remain false; no private data has been generated.
'STAGED ONLY: internal application disabled; no data, no membership changes, no public link.'
Get-WebApplication -Site $site|Where-Object path -eq "/$alias"|Select-Object path,applicationPool,physicalPath
