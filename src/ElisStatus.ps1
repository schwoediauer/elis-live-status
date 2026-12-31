# Windows PowerShell 5.1 compatible. No raw incident data is persisted.
Set-StrictMode -Version Latest
$script:ElisNs = 'http://schemas.datacontract.org/2004/07/ELIS.ELISWCF'
$script:VehicleNs = 'http://schemas.datacontract.org/2004/07/ELIS.ELISWCF.ApDataContracts'
# Original labels from ELIS; this mode assumes Einsatzgrund is a public-safe, controlled keyword.
# Operational exclusions are exact matches, not a catalog of allowed incidents.
$script:ExcludedKeywords = @('AUSFAHRT','BEWEGUNGSFAHRT','ELIS Probealarm','PROBEALARM','TECHNISCHE PROBE WAS','Technischer Test','ÜBUNGSALARM','Übungsalarmierung','UEBUNGSALARMIERUNG','Einsatz od. Einsatzübung')
$script:VehicleMap = @{ 'RLFA' = 'RLFA'; 'KLF-A' = 'KLF-A'; 'KDO' = 'KDO' }

function Read-ElisXml([System.IO.Stream]$Stream) {
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.MaxCharactersInDocument = 4000000
    $reader = [System.Xml.XmlReader]::Create($Stream, $settings)
    try {
        $doc = New-Object System.Xml.XmlDocument
        $doc.XmlResolver = $null
        $doc.Load($reader)
        return ,$doc
    } finally { $reader.Dispose() }
}

function Convert-ElisTimestamp([string]$Value, [DateTimeOffset]$CheckedAt) {
    $formats = [string[]]@('yyyy-MM-ddTHH:mm:ss', 'yyyy-MM-ddTHH:mm:ss.FFFFFFF')
    $dt = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($Value, $formats, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$dt)) { return $null }
    $zone = [TimeZoneInfo]::Local # ELIS server configured W. Europe Standard Time.
    if ($zone.IsInvalidTime($dt) -or $zone.IsAmbiguousTime($dt)) { return $null }
    $dto = New-Object DateTimeOffset($dt, $zone.GetUtcOffset($dt))
    if ($dt.Year -lt 2020 -or $dto -gt $CheckedAt.AddMinutes(2)) { return $null }
    return $dto.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
}

function New-UnavailableStatus {
    return [ordered]@{ version = 1; state = 'unavailable'; checkedAt = [DateTimeOffset]::UtcNow.ToString('o'); incidents = @() }
}

# Internal candidate only. Direct child names, no nested objects or arbitrary fallback.
function Read-InternalText([Xml.XmlElement]$Record,[Xml.XmlNamespaceManager]$Manager,[string]$Name,[int]$MaxLength) {
    $nodes=@($Record.SelectNodes('e:'+$Name,$Manager))
    if ($nodes.Count -ne 1 -or $nodes[0].GetAttribute('nil','http://www.w3.org/2001/XMLSchema-instance') -eq 'true') { return $null }
    if (@($nodes[0].ChildNodes | Where-Object {$_.NodeType -eq [Xml.XmlNodeType]::Element}).Count) { return $null }
    $value=$nodes[0].InnerText.Trim()
    if ([string]::IsNullOrWhiteSpace($value) -or $value.Length -gt $MaxLength -or $value -match '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F\p{Cf}]') { return $null }
    return $value
}
function Read-InternalCoordinates([Xml.XmlElement]$Record,[Xml.XmlNamespaceManager]$Manager) {
    # Confirmed distinct incident coordinates in installed ELIS XML; never use vehicle GPS or LFK GPS.
    $latText=Read-InternalText $Record $Manager 'GPSLatitude' 25
    $lonText=Read-InternalText $Record $Manager 'GPSLongitude' 25
    $lat=0.0; $lon=0.0; $culture=[Globalization.CultureInfo]::InvariantCulture
    if (-not [double]::TryParse($latText,[Globalization.NumberStyles]::Float,$culture,[ref]$lat) -or -not [double]::TryParse($lonText,[Globalization.NumberStyles]::Float,$culture,[ref]$lon)) { return $null }
    if ([double]::IsNaN($lat) -or [double]::IsNaN($lon) -or [double]::IsInfinity($lat) -or [double]::IsInfinity($lon) -or $lat -lt -90 -or $lat -gt 90 -or $lon -lt -180 -or $lon -gt 180 -or ($lat -eq 0 -and $lon -eq 0)) { return $null }
    return [ordered]@{ latitude=$lat; longitude=$lon }
}

function Convert-ElisStatus([System.Xml.XmlDocument]$Doc, [DateTimeOffset]$CheckedAt = [DateTimeOffset]::UtcNow, [switch]$IncludeIncidentDetails, [switch]$PublicOnly) {
    $manager = New-Object System.Xml.XmlNamespaceManager($Doc.NameTable)
    $manager.AddNamespace('e', $script:ElisNs)
    $manager.AddNamespace('a', $script:VehicleNs)
    $root = $Doc.SelectSingleNode('/e:RESTEinsatzdaten/e:Einsatzdaten', $manager)
    if ($null -eq $root) { throw 'Unexpected XML structure' }
    $records = @($root.SelectNodes('e:WCFEinsatzdaten', $manager))
    $elements = @($root.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
    if ($records.Count -ne $elements.Count -or $records.Count -gt 50 -or $root.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -eq 'true') { throw 'Unexpected incident collection' }
    $incidents = @(
        foreach ($record in $records) {
            # Exact installed ELIS enum: WAS, Simulator, Manuell, LFKIntranet.
            # Restrict public display to own/WAS incidents confirmed by the operator.
            if ($PublicOnly) {
                $source = Read-InternalText $record $manager 'DatenQuelle' 30
                if ($source -cnotin @('WAS','Manuell')) { continue }
            }
            $keywordNode = $record.SelectSingleNode('e:Einsatzgrund', $manager)
            $receivedNode = $record.SelectSingleNode('e:Erhalten', $manager)
            if ($null -eq $keywordNode -or $null -eq $receivedNode) { throw 'Missing required fields' }
            $raw = $keywordNode.InnerText
            if ($script:ExcludedKeywords -contains $raw.Trim()) { continue }
            # Keep the original label intact, except malformed or clearly unsuitable data.
            # This is NOT a general-purpose detector of names or addresses in free text.
            $label = $raw
            if ([string]::IsNullOrWhiteSpace($raw) -or $raw.Length -gt 100 -or $raw -match '[\p{Cc}\p{Cf}]|https?://|[^\s@]+@[^\s@]+\.[^\s@]+|\+\d[\d /()\-]{6,}') { $label = 'Feuerwehreinsatz' }
            $received = Convert-ElisTimestamp $receivedNode.InnerText $CheckedAt
            $phaseNode = $record.SelectSingleNode('e:Status', $manager)
            $phase = if ($null -ne $phaseNode) { $phaseNode.InnerText.Trim() } else { '' }
            if ($phase -ieq 'Erledigt') { continue }
            # Alarm level comes directly from the incident, never inferred from vehicles.
            $levelNodes = @($record.SelectNodes('e:Alarmstufe', $manager))
            $alarmLevel = if ($levelNodes.Count -eq 1 -and $levelNodes[0].InnerText.Trim() -cmatch '^[0-9]{1,2}$') { [int]$levelNodes[0].InnerText.Trim() } else { $null }
            $phase = if ($phase -ieq 'Alarmiert') { 'Alarmiert' } elseif ($phase -ieq 'Ausgerückt') { 'Ausgerückt' } else { $null }
            $vehicleStatuses = @(
                foreach ($vehicle in $record.SelectNodes('e:Fahrzeuge/a:WCFFahrzeug', $manager)) {
                    $nameNode = $vehicle.SelectSingleNode('a:Bezeichnung', $manager)
                    if ($null -eq $nameNode) { continue }
                    $name = $nameNode.InnerText.Trim().ToUpperInvariant()
                    if (-not $script:VehicleMap.ContainsKey($name)) { continue }
                    $codeNode = $vehicle.SelectSingleNode('a:LFKStatus', $manager)
                    $timeNode = $vehicle.SelectSingleNode('a:LFKStatusTime', $manager)
                    $code = if ($null -ne $codeNode) { $codeNode.InnerText.Trim() } else { '' }
                    # Only short status codes, not arbitrary status text, radio UID, location or readiness lists.
                    if ($code -cnotmatch '^(?:[A-Z]{1,4}|[0-9]{1,2})$') { $code = $null }
                    $reportedAt = if ($null -ne $code -and $null -ne $timeNode) { Convert-ElisTimestamp $timeNode.InnerText $CheckedAt } else { $null }
                    [ordered]@{ vehicle = $script:VehicleMap[$name]; code = $code; reportedAt = $reportedAt }
                }
            )
            $vehicles = @($vehicleStatuses | ForEach-Object { $_.vehicle } | Select-Object -Unique)
            # Additive schema v1: keep the original vehicle array and add optional LFK reports.
            $lfkReports = @(
                foreach ($name in $vehicles) {
                    $candidates = @($vehicleStatuses | Where-Object { $_.vehicle -eq $name })
                    # A duplicate conflicting vehicle assignment must not invent a status.
                    if ($candidates.Count -eq 1) { $candidates[0] } else { [ordered]@{vehicle=$name;code=$null;reportedAt=$null} }
                }
            )
            $item=[ordered]@{ keyword = $label; startedAt = $received; vehicles = $vehicles; incidentStatus = $phase; alarmLevel = $alarmLevel; vehicleStatuses = $lfkReports }
            if ($IncludeIncidentDetails) {
                # Direct element names confirmed on the installed ELIS. Missing values stay null.
                $item.location=Read-InternalText $record $manager 'Adresse' 500
                $item.caller=Read-InternalText $record $manager 'Anrufer' 250
                $item.information=Read-InternalText $record $manager 'Information' 2000
                $item.coordinates=Read-InternalCoordinates $record $manager
            }
            $item
        }
    )
    $state = if ($incidents.Count -gt 0) { 'active' } else { 'idle' }
    return [ordered]@{ version = 1; state = $state; checkedAt = $CheckedAt.ToUniversalTime().ToString('o'); incidents = $incidents }
}

# The documented independent vehicle endpoint includes the station named Florian.
# Only this station's short code and validated timestamp are extracted. Never use
# ImDienst/Disponierbar as a proxy for station occupancy; never export radio IDs.
function Convert-FlorianStatus([System.Xml.XmlDocument]$Doc, [DateTimeOffset]$CheckedAt = [DateTimeOffset]::UtcNow) {
    $unknown = [ordered]@{ state = 'unknown'; code = $null; reportedAt = $null }
    $manager = New-Object System.Xml.XmlNamespaceManager($Doc.NameTable)
    $manager.AddNamespace('e', $script:ElisNs)
    $root = $Doc.SelectSingleNode('/e:RESTFahrzeugStatus/e:Fahrzeugstatus', $manager)
    if ($null -eq $root) { return $unknown }
    $rows = @($root.SelectNodes('e:WCFFahrzeugStatus', $manager) | Where-Object {
        $names = @($_.SelectNodes('e:FahrzeugName', $manager))
        $names.Count -eq 1 -and $names[0].InnerText.Trim() -ceq 'Florian'
    })
    if ($rows.Count -ne 1) { return $unknown }
    $codes = @($rows[0].SelectNodes('e:LFKStatus', $manager))
    $times = @($rows[0].SelectNodes('e:LFKStatusTime', $manager))
    if ($codes.Count -eq 1 -and $codes[0].InnerText.Trim() -cmatch '^(?:[A-Z]{1,4}|[0-9]{1,2})$') {
        $unknown.code = $codes[0].InnerText.Trim()
        # 0 matched ELIS WebPortal 'Florian unbesetzt' at identical 07:27 timestamp (31.12.2026).
        if ($unknown.code -ceq '0') { $unknown.state='vacant' }
        if ($times.Count -eq 1) {
            $value = $times[0].InnerText.Trim()
            $dto = [DateTimeOffset]::MinValue
            $formats = [string[]]@('yyyy-MM-ddTHH:mm:sszzz','yyyy-MM-ddTHH:mm:ss.FFFFFFFzzz')
            if ([DateTimeOffset]::TryParseExact($value,$formats,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$dto)) {
                if ($dto.Year -ge 2020 -and $dto -le $CheckedAt.AddMinutes(2)) { $unknown.reportedAt = $dto.ToString('yyyy-MM-ddTHH:mm:sszzz',[Globalization.CultureInfo]::InvariantCulture) }
            } else { $unknown.reportedAt = Convert-ElisTimestamp $value $CheckedAt }
        }
    }
    # Occupied code remains unconfirmed until a real LFK occupancy transition is verified.
    return $unknown
}

function Get-ElisXml([ValidateSet('ELISEinsaetze','ELISFahrzeugStatus')][string]$Endpoint) {
    $response = $null
    $stream = $null
    try {
        $request = [System.Net.HttpWebRequest]::Create('http://127.0.0.1:9002/' + $Endpoint)
        $request.Method = 'GET'
        $request.Proxy = $null
        $request.AllowAutoRedirect = $false
        $request.Timeout = 4000
        $request.ReadWriteTimeout = 4000
        $response = $request.GetResponse()
        if ([int]$response.StatusCode -ne 200) { throw 'Unexpected HTTP status' }
        $stream = $response.GetResponseStream()
        return Read-ElisXml $stream
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }
}

# Construct the public response anew; never use a denylist or client-side hiding.
# Extends the V0.3 shape only with the validated numeric alarm level; publication rights for incident fields
# must still be reviewed before a new public deployment.
function Convert-PublicElisStatus($Status) {
    $items=@(foreach($row in $Status.incidents){
        [ordered]@{ keyword=$row.keyword; startedAt=$row.startedAt; vehicles=@($row.vehicles); alarmLevel=$row.alarmLevel }
    })
    return [ordered]@{version=1;state=$Status.state;checkedAt=$Status.checkedAt;incidents=$items}
}
function Get-ElisStatus {
    try { return Convert-PublicElisStatus (Convert-ElisStatus (Get-ElisXml 'ELISEinsaetze') -PublicOnly) }
    catch { return New-UnavailableStatus }
}
# Private collection only. No internal writer or HTTP route exists yet; access control
# must be implemented and verified on every request before any live data is served.
function Get-ElisInternalStatus {
    try { $result = Convert-ElisStatus (Get-ElisXml 'ELISEinsaetze') -IncludeIncidentDetails } catch { $result = New-UnavailableStatus }
    # A failed incident query must not invent or suppress a separate station response.
    # Local-only candidate; do not publicly release LFK data without LFK permission.
    try { $result.florianStation = Convert-FlorianStatus (Get-ElisXml 'ELISFahrzeugStatus') }
    catch { $result.florianStation = [ordered]@{ state = 'unknown'; code = $null; reportedAt = $null } }
    return $result
}
