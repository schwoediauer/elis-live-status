$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../src/ElisStatus.ps1')
function Assert($Condition, $Message) { if (-not $Condition) { throw $Message } }
function ReadFixture($Name) {
    $s = [IO.File]::OpenRead((Join-Path $PSScriptRoot $Name))
    try { return Read-ElisXml $s } finally { $s.Dispose() }
}
$check = [DateTimeOffset]::Parse('2026-12-31T06:46:00+01:00')
$activeDoc = ReadFixture 'active.xml'
$active = Convert-ElisStatus $activeDoc $check
$idle = Convert-ElisStatus (ReadFixture 'idle.xml') $check
Assert ($active.state -eq 'active') 'Active state'
Assert ($active.incidents.Count -eq 1) 'Record count'
Assert ($active.incidents[0].keyword -ceq '! MANUELLER ALARM - ELIS !') 'Keyword'
Assert ($active.incidents[0].startedAt -eq '2026-12-31T06:41:12+01:00') 'Start and timezone'
Assert ($active.incidents[0].vehicles.Count -eq 1 -and $active.incidents[0].vehicles[0] -eq 'RLFA') 'Assigned vehicles only'
Assert ($idle.state -eq 'idle' -and $idle.incidents.Count -eq 0) 'Idle state'
$json = $active | ConvertTo-Json -Depth 6
Assert ($json -notmatch 'PRIVAT|MUSTERADRESSE|Latitude|KDO') 'Sensitive fields excluded'
$activeDoc.SelectSingleNode("//*[local-name()='Einsatzgrund']").InnerText = 'Neues selbst angelegtes Stichwort'
$activeDoc.SelectSingleNode("//*[local-name()='Bezeichnung']").InnerText = 'Fahrzeug PRIVAT'
$unknown = Convert-ElisStatus $activeDoc $check
Assert ($unknown.incidents[0].keyword -ceq 'Neues selbst angelegtes Stichwort' -and $unknown.incidents[0].vehicles.Count -eq 0) 'New custom label and unknown vehicle'
# Original keyword and explicit non-operational alarm exclusions.
$keywordNode = $activeDoc.SelectSingleNode("//*[local-name()='Einsatzgrund']")
$keywordNode.InnerText = 'Brand Gebäude'
Assert ((Convert-ElisStatus $activeDoc $check).incidents[0].keyword -eq 'Brand Gebäude') 'Catalog keyword'
$keywordNode.InnerText = 'Ungeeigneter Text: test@example.invalid'
Assert ((Convert-ElisStatus $activeDoc $check).incidents[0].keyword -eq 'Feuerwehreinsatz') 'Obvious email suppressed'
$keywordNode.InnerText = 'bRaNd GeBäUdE'
Assert ((Convert-ElisStatus $activeDoc $check).incidents[0].keyword -ceq 'bRaNd GeBäUdE') 'Exact case preserved'
$keywordNode.InnerText = 'ELIS Probealarm'
Assert ((Convert-ElisStatus $activeDoc $check).state -eq 'idle') 'Probe alarm not published'
$keywordNode.InnerText = 'UEBUNGSALARMIERUNG'
Assert ((Convert-ElisStatus $activeDoc $check).state -eq 'idle') 'Exercise not published'
$keywordNode.InnerText = 'Unknown'
$records = $activeDoc.SelectSingleNode("//*[local-name()='Einsatzdaten']")
$null = $records.AppendChild($records.FirstChild.CloneNode($true))
Assert ((Convert-ElisStatus $activeDoc $check).incidents.Count -eq 2) 'Multiple active incidents'
try { $bad = New-Object Xml.XmlDocument; $bad.LoadXml('<html/>'); $null = Convert-ElisStatus $bad; throw 'Acceptance bug' } catch { Assert ($_.Exception.Message -notmatch 'Acceptance bug') 'Invalid root rejected' }
try { $stream = New-Object IO.MemoryStream(,[Text.Encoding]::UTF8.GetBytes('<!DOCTYPE root [<!ENTITY x SYSTEM "file:///etc/passwd">]><root>&x;</root>')); $null = Read-ElisXml $stream; throw 'Acceptance bug' } catch { Assert ($_.Exception.Message -notmatch 'Acceptance bug') 'External entity rejected' }
$unavailable = New-UnavailableStatus
Assert ($unavailable.state -eq 'unavailable' -and $unavailable.incidents.Count -eq 0) 'Connection failure state'
foreach ($name in @('active','idle','unavailable')) {
    $value = Get-Variable -Name $name -ValueOnly
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot "../preview/$name.json"), ($value | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
}
Write-Output 'PASS: active, idle, date/time, assigned vehicle, privacy, unknown values, multiple, invalid XML, XXE, unavailable'
