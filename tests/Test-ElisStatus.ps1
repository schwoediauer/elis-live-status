$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../src/ElisStatus.ps1')
function Assert($Condition, $Message) { if (-not $Condition) { throw $Message } }
function ReadFixture($Name) {
    $s = [IO.File]::OpenRead((Join-Path $PSScriptRoot $Name))
    try { return Read-ElisXml $s } finally { $s.Dispose() }
}
$check = [DateTimeOffset]::Parse('2026-01-02T06:46:00+01:00')
$activeDoc = ReadFixture 'active.xml'
$active = Convert-ElisStatus $activeDoc $check -IncludeIncidentDetails
$idle = Convert-ElisStatus (ReadFixture 'idle.xml') $check
Assert ($active.state -eq 'active') 'Active state'
Assert ($active.incidents.Count -eq 1) 'Record count'
Assert ($active.incidents[0].keyword -ceq '! MANUELLER ALARM - ELIS !') 'Keyword'
Assert ($active.incidents[0].startedAt -eq '2026-01-02T06:41:12+01:00') 'Start and timezone'
Assert ($active.incidents[0].vehicles.Count -eq 1 -and $active.incidents[0].vehicles[0] -eq 'RLFA') 'Assigned vehicles only'
Assert ($active.version -eq 1 -and $active.incidents[0].incidentStatus -ceq 'Alarmiert') 'Phase alarmed'
Assert ($active.incidents[0].alarmLevel -eq 1 -and $active.incidents[0].alarmLevel -is [int]) 'Direct numeric alarm level'
$levelDoc = ReadFixture 'active.xml'
$levelNode = $levelDoc.SelectSingleNode("//*[local-name()='Alarmstufe']")
foreach ($level in 0,2,3) { $levelNode.InnerText = [string]$level; Assert ((Convert-ElisStatus $levelDoc $check).incidents[0].alarmLevel -eq $level) 'Other level' }
$levelNode.InnerText = 'PRIVAT 1'; Assert ($null -eq (Convert-ElisStatus $levelDoc $check).incidents[0].alarmLevel) 'Invalid alarm level suppressed'
$levelNode.InnerText = '1'; $null = $levelNode.ParentNode.AppendChild($levelNode.CloneNode($true)); Assert ($null -eq (Convert-ElisStatus $levelDoc $check).incidents[0].alarmLevel) 'Duplicate level suppressed'

Assert ($active.incidents[0].vehicleStatuses.Count -eq 1 -and $active.incidents[0].vehicleStatuses[0].vehicle -eq 'RLFA') 'Only assigned vehicle status'
Assert ($active.incidents[0].vehicleStatuses[0].code -ceq 'FW' -and $active.incidents[0].vehicleStatuses[0].reportedAt -eq '2026-01-01T10:15:20+01:00') 'Synthetic last LFK report date retained'
$phaseDoc = ReadFixture 'active.xml'
$phaseNode = $phaseDoc.SelectSingleNode("//*[local-name()='Status']")
$phaseNode.InnerText = 'Ausgerückt'
Assert ((Convert-ElisStatus $phaseDoc $check).incidents[0].incidentStatus -ceq 'Ausgerückt') 'Phase dispatched'
$phaseNode.InnerText = 'Erledigt'
Assert ((Convert-ElisStatus $phaseDoc $check).state -eq 'idle') 'Completed incident not published'
$phaseNode.InnerText = 'Unbekannter Text PRIVAT'
Assert ($null -eq (Convert-ElisStatus $phaseDoc $check).incidents[0].incidentStatus) 'Unknown phase not published'
$phaseNode.InnerText = 'Alarmiert'
$time = $phaseDoc.SelectSingleNode("//*[local-name()='LFKStatusTime']")
$time.InnerText = '2000-01-01T00:00:00'
Assert ($null -eq (Convert-ElisStatus $phaseDoc $check).incidents[0].vehicleStatuses[0].reportedAt) 'Invalid time rejected'
$time.InnerText = '2026-01-02T06:43:00'
Assert ((Convert-ElisStatus $phaseDoc $check).incidents[0].vehicleStatuses[0].reportedAt -eq '2026-01-02T06:43:00+01:00') 'Current incident report time'
$time.InnerText = '2026-01-02T08:43:00'
Assert ($null -eq (Convert-ElisStatus $phaseDoc $check).incidents[0].vehicleStatuses[0].reportedAt) 'Future time rejected'
$code = $phaseDoc.SelectSingleNode("//*[local-name()='LFKStatus']")
$code.InnerText = 'Name PRIVAT'
Assert ($null -eq (Convert-ElisStatus $phaseDoc $check).incidents[0].vehicleStatuses[0].code) 'Unknown free text suppressed'

Assert ($idle.state -eq 'idle' -and $idle.incidents.Count -eq 0) 'Idle state'
Assert ($active.incidents[0].location -match 'MUSTERADRESSE' -and $active.incidents[0].caller -eq 'MUSTERANRUFER' -and $active.incidents[0].information -eq 'MUSTERINFO') 'Explicit internal details extracted'
Assert ($active.incidents[0].coordinates.latitude -eq 48 -and $active.incidents[0].coordinates.longitude -eq 14.5) 'Validated internal coordinates'
$public=Convert-PublicElisStatus $active
Assert (($public.Keys -join ',') -ceq 'version,state,checkedAt,incidents') 'Public root has exact allowlist'
Assert (($public.incidents[0].Keys -join ',') -ceq 'keyword,startedAt,vehicles,alarmLevel') 'Public incident keys exact allowlist'
Assert ($public.incidents[0].alarmLevel -eq 1 -and $public.incidents[0].alarmLevel -is [int]) 'Public numeric alarm level'
$sourceDoc=ReadFixture 'active.xml'
$sourceNode=$sourceDoc.SelectSingleNode("//*[local-name()='DatenQuelle']")
foreach($source in @('WAS','Manuell')) { $sourceNode.InnerText=$source; Assert ((Convert-ElisStatus $sourceDoc $check -PublicOnly).incidents.Count -eq 1) 'Approved own source remains public' }
foreach($source in @('LFKIntranet','Simulator','unknown','')) { $sourceNode.InnerText=$source; Assert ((Convert-ElisStatus $sourceDoc $check -PublicOnly).incidents.Count -eq 0) 'Unapproved or simulated source is not public'; Assert ((Convert-ElisStatus $sourceDoc $check -IncludeIncidentDetails).incidents.Count -eq 1) 'Internal collection independent of public source filter' }
$sourceNode.InnerText='WAS'; $null=$sourceNode.ParentNode.AppendChild($sourceNode.CloneNode($true)); Assert ((Convert-ElisStatus $sourceDoc $check -PublicOnly).incidents.Count -eq 0) 'Ambiguous source suppressed'

$json = $public | ConvertTo-Json -Depth 6
Assert ($json -notmatch 'location|caller|information|coordinates|incidentStatus|vehicleStatuses|florianStation|MUSTERANRUFER|MUSTERINFO|14.5') 'No private fields or values in public payload'
$internalJson=$active | ConvertTo-Json -Depth 6
Assert ($internalJson -notmatch 'StatusFunkUID|LFKLatitude|123456789|StatusInfo|KdtKontakt') 'Internal data still excludes unrequested fields'
Assert ($json -notmatch 'PRIVAT|MUSTERADRESSE|Latitude|KDO|123456789|StatusFunkUID|StatusInfo') 'Sensitive fields excluded'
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
$stationDoc = ReadFixture 'florian.xml'
$station = Convert-FlorianStatus $stationDoc $check
Assert ($station.state -eq 'vacant' -and $station.code -eq '0' -and $station.reportedAt -eq '2026-01-01T09:30:10+01:00') 'Station independently extracted, offset timestamp retained, code 0 mapped from verified ELIS display'
Assert (($station|ConvertTo-Json -Compress) -notmatch 'PRIVATE|UID|Latitude|RLFA|ImDienst') 'Station fields filtered'
$stationRow=$stationDoc.SelectSingleNode("//*[local-name()='WCFFahrzeugStatus']")
$stationRow.SelectSingleNode("*[local-name()='LFKStatus']").InnerText='FW'
Assert ((Convert-FlorianStatus $stationDoc $check).state -eq 'unknown') 'Unverified station code not mapped'
$stationRow.SelectSingleNode("*[local-name()='LFKStatusTime']").InnerText='2027-01-01T09:30:00+01:00'
Assert ($null -eq (Convert-FlorianStatus $stationDoc $check).reportedAt) 'Future station timestamp rejected'
$null=$stationRow.ParentNode.AppendChild($stationRow.CloneNode($true))
Assert ($null -eq (Convert-FlorianStatus $stationDoc $check).code) 'Ambiguous station rejected'
$active.florianStation=$station; $idle.florianStation=$station
$unavailable = New-UnavailableStatus
Assert ($unavailable.state -eq 'unavailable' -and $unavailable.incidents.Count -eq 0) 'Connection failure state'
$unavailable.florianStation=[ordered]@{ state='unknown';code=$null;reportedAt=$null }
$unavailable.checkedAt = $check.ToUniversalTime().ToString('o') # deterministic synthetic fixture
foreach ($name in @('active','idle','unavailable')) {
    $value = Get-Variable -Name $name -ValueOnly
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot "../preview/$name.json"), ($value | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
}
# Integration tests without network: independent failures do not suppress the other source.
$script:failIncidents=$false; $script:failStation=$false; $script:stationCalls=0
function Get-ElisXml([string]$Endpoint) {
    if ($Endpoint -eq 'ELISEinsaetze') { if ($script:failIncidents) { throw 'Synthetic outage' }; return ReadFixture 'idle.xml' }
    if ($Endpoint -eq 'ELISFahrzeugStatus') { $script:stationCalls++; if ($script:failStation) { throw 'Synthetic outage' }; return ReadFixture 'florian.xml' }
    throw 'Unexpected endpoint'
}
$combined=Get-ElisInternalStatus
Assert ($combined.state -eq 'idle' -and $combined.florianStation.code -eq '0') 'Station independently available without incident'
$script:failIncidents=$true; $combined=Get-ElisInternalStatus
Assert ($combined.state -eq 'unavailable' -and $combined.florianStation.code -eq '0') 'Incident failure does not hide station'
$script:failIncidents=$false; $script:failStation=$true; $combined=Get-ElisInternalStatus
Assert ($combined.state -eq 'idle' -and $combined.florianStation.state -eq 'unknown' -and $null -eq $combined.florianStation.code) 'Station failure does not hide incident state'
$before=$script:stationCalls; $publicResult=Get-ElisStatus
Assert ($script:stationCalls -eq $before) 'Public publisher never queries the internal station endpoint'
Assert (($publicResult.Keys -join ',') -ceq 'version,state,checkedAt,incidents') 'Public publisher cannot return internal fields'
Write-Output 'PASS: public/private separation, internal fields, independent station, alarm levels, incident phases, completed, LFK timestamps and privacy, active, idle, assigned vehicle, unknown values, multiple, invalid XML, XXE, unavailable'
