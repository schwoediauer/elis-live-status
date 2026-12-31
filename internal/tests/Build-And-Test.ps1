param([string]$Root=(Split-Path (Split-Path $PSScriptRoot -Parent) -Parent))
$ErrorActionPreference='Stop'
$fw=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$csc=Join-Path $fw 'csc.exe'
$vendor='C:\Program Files (x86)\Feuerwehr\ELIS Service\ELISWCFClient.dll'
foreach($p in @($csc,$vendor)){if(-not(Test-Path -LiteralPath $p -PathType Leaf)){throw "Missing installed build dependency: $p"}}
$build=Join-Path $Root 'internal\build'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$internal=Join-Path $Root 'internal'
$app=Join-Path $internal 'App_Code'
$test=Join-Path $build 'AccessTests.exe'
& $csc /nologo /target:exe "/out:$test" (Join-Path $app 'Access.cs') (Join-Path $PSScriptRoot 'AccessTests.cs')
if($LASTEXITCODE -ne 0){throw 'Access tests compile failed'}
& $test
if($LASTEXITCODE -ne 0){throw 'Access tests failed'}
$out=Join-Path $build 'ElisInternal.dll'
& $csc /nologo /target:library "/out:$out" "/reference:$vendor" /reference:System.Web.dll /reference:System.Web.Extensions.dll /reference:System.Configuration.dll /reference:System.ServiceModel.dll /reference:System.Runtime.Serialization.dll (Join-Path $app 'Access.cs') (Join-Path $app 'ElisGateway.cs') (Join-Path $app 'Handler.cs')
if($LASTEXITCODE -ne 0){throw 'Handler compile failed'}
'PASS: handler compilation against installed vendor libraries (no live sign-in or deployment)'
