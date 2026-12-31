# Only start the actual ELIS sign-in test. No incident data route activation.
param([switch]$GroupPreparedForAuthorizedTest)
$ErrorActionPreference='Stop'
if(-not $GroupPreparedForAuthorizedTest){throw 'Prepare dedicated group and verified test member first.'}
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
$web='C:\inetpub\elis-live-status-internal';$config=Join-Path $web 'Web.config';$doc=[xml](Get-Content -LiteralPath $config -Raw)
$enable=$doc.configuration.appSettings.add|Where-Object key -eq 'InternalEnabled'
$data=$doc.configuration.appSettings.add|Where-Object key -eq 'PrivateDataEnabled'
if($enable.value -ne 'false' -or $data.value -ne 'false'){throw 'Unexpected activation state'}
$enable.value='true';$doc.Save($config)
'Login test enabled; private data remains disabled. No public page link yet.'
