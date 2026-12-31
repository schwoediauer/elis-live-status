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

function Convert-ElisStatus([System.Xml.XmlDocument]$Doc, [DateTimeOffset]$CheckedAt = [DateTimeOffset]::UtcNow) {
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
            $vehicles = @(
                foreach ($vehicle in $record.SelectNodes('e:Fahrzeuge/a:WCFFahrzeug/a:Bezeichnung', $manager)) {
                    $name = $vehicle.InnerText.Trim().ToUpperInvariant()
                    if ($script:VehicleMap.ContainsKey($name)) { $script:VehicleMap[$name] }
                }
            )
            [ordered]@{ keyword = $label; startedAt = $received; vehicles = @($vehicles | Select-Object -Unique) }
        }
    )
    $state = if ($incidents.Count -gt 0) { 'active' } else { 'idle' }
    return [ordered]@{ version = 1; state = $state; checkedAt = $CheckedAt.ToUniversalTime().ToString('o'); incidents = $incidents }
}

function Get-ElisStatus {
    $response = $null
    $stream = $null
    try {
        $request = [System.Net.HttpWebRequest]::Create('http://127.0.0.1:9002/ELISEinsaetze')
        $request.Method = 'GET'
        $request.Proxy = $null
        $request.AllowAutoRedirect = $false
        $request.Timeout = 4000
        $request.ReadWriteTimeout = 4000
        $response = $request.GetResponse()
        if ([int]$response.StatusCode -ne 200) { throw 'Unexpected HTTP status' }
        $stream = $response.GetResponseStream()
        $doc = Read-ElisXml $stream
        return Convert-ElisStatus $doc
    } catch { return New-UnavailableStatus } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }
}
