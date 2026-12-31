# ELIS Live-Einsatzstatus · FF Kleinraming

**Version 0.3 · 31.12.2026 · ABI Jürgen Schwödiauer**

Eine schlanke, vom ELIS-Webportal unabhängige öffentliche Statusanzeige. Ziel: Besucher können den laufenden Einsatzstatus abrufen, ohne die interne Schnittstelle öffentlich freizugeben oder das Alarmsystem von Besucherzahlen abhängig zu machen.

**Produktiv:** [Live-Einsatzstatus](https://service.ff-kleinraming.at/einsatzstatus/index.html). Ausschließlich HTTPS; die explizite Datei `index.html` ist erforderlich, weil der Webbereich nicht aufgeführte Dateiendungen ablehnt. Die Anzeige ist auf der [Startseite der Feuerwehr](https://www.ff-kleinraming.at/#c103227) direkt unterhalb des Sujetbereichs und vor „Aktuelles“ verlinkt.

## Architektur und Datenfluss

```text
ELIS XML (localhost:9002/ELISEinsaetze)
              │ GET, feste URL, 4 Sekunden Timeout
              ▼
PowerShell 5.1 · Convert-ElisStatus
              │ nur öffentlich geeignete Felder
              ▼
status.json · atomarer Austausch · alle 30 Sekunden
              │ HTTPS / IIS, ausschließlich statische Dateien
              ▼
HTML/CSS/JS · Abruf beim Öffnen, danach alle 30 Sekunden
```

Die öffentlich zugängliche Website spricht nie direkt mit dem XML-Dienst. Keine Öffnung des XML-Ports, keine CORS-Freigabe, keine Übermittlung von Rohdaten, keine Alarmierungs- oder ELIS-Konfigurationsänderung für die Anzeige. Eine bestehende HTTPS-Bindung für `service.ff-kleinraming.at` ist Voraussetzung.

### Datenschutz / Datenvertrag

* `Einsatzgrund` wird in der Originalschreibweise als `keyword` übernommen. Neue und eigene ELIS-Stichwörter benötigen keine Listenpflege. Voraussetzung: In diesem Feld stehen ausschließlich geeignete Stichwörter, ohne Namen, Adressen oder personenbezogene Daten. Leere/ungültige Werte, offensichtliche E-Mail- und Telefonmuster sowie URL werden neutralisiert. Das ist keine zuverlässige generelle Erkennung von personenbezogenem Freitext.
* `Erhalten` → `startedAt` (ELIS-Serverzeit MEZ/MESZ, ISO-8601 mit Offset). Ungültige Uhrzeiten ergeben `null`. Keine tatsächliche Eintreffzeit.
* Nur `Fahrzeuge/WCFFahrzeug/Bezeichnung` und nur die freigegebenen Kürzel RLFA, KLF-A, KDO. Das sind dem Einsatz **zugeordnete** Fahrzeuge; keinesfalls eine Garantie für Ausrücken oder Einsatzbereitschaft. `FahrzeugeAlle` wird nicht gelesen.
* Explizite Probe-/Übungsalarm- und Fahrten-Stichwörter werden ausgeblendet. In ELIS für Tests ausdrücklich ein solches Stichwort verwenden; keine irreführenden echten Einsätze öffentlich auslösen.
* `state` = `active`, `idle` oder `unavailable`; `checkedAt` = Zeitpunkt des Abrufs in UTC. Bei Verbindungs-/Schemafehlern keine fiktiven Einsatzdaten. Der Browser zeigt nach 120 Sekunden ohne frische Daten „Status nicht verfügbar“. Die Anzeige ist nicht für operative Entscheidungen oder Alarmierungen bestimmt.
* Niemals Adressen, Kontakte, personenbezogene Informationen, GPS, interne Fahrzeugzustände, Roh-XML, Logdateien, Credentials oder Produktions-JSON im Git ablegen. XML wird nur im Speicher verarbeitet, DTD/External Entities sind untersagt, Feldwerte werden als Text gerendert.

## Repository-Struktur

| Pfad | Zweck |
|---|---|
| `src/ElisStatus.ps1` | XML lokal abrufen, parsen und filtern |
| `src/Publish-ElisStatus.ps1` | Atomar ausschließlich `status.json` erzeugen |
| `public/` | Statische HTML-, CSS- und JS-Assets, keine Laufzeitdaten |
| `tests/` | Synthetische XML-Fixtures und Filtertests |
| `preview/` | Offline-Vorschau mit synthetischen Testdaten |
| `deploy/` | Geprüfte Installationsschritte, Aufgabenplanung und IIS-Publikation |

## Installation auf dem ELIS-Rechner (Windows PowerShell 5.1)

Nur von einer autorisierten administrativen Sitzung; niemals die allgemeine PowerShell-Ausführungsrichtlinie lockern. Vor einer Neuinstallation vorhandene Verzeichnisse, Aufgaben und IIS-Website prüfen. Die Skripte brechen bei unerwarteten vorhandenen Installationen ab. Für ein Update einer bestehenden Installation einen getrennten, getesteten Release- und Rückbauplan erstellen.

1. Repository klonen und exakt den geprüften Release auschecken. Dateien über OneDrive oder einen anderen autorisierten internen Weg zum Server übertragen. SHA-256 des Release-Pakets/der Skripte vergleichen. OneDrive-Sync nicht mit der eigentlichen Deployment-Ablage verwechseln. Wenn der Windows-Client "synchronisiert" meldet, aber neue Dateien nicht anzeigt, zuerst den Sync-Status konkret prüfen; ein Neustart **nur OneDrive** hat am 31.12.2026 geholfen.
2. Release außerhalb des Webroots in `C:\ELIS Daten\elis-live-status-test-v0.3` entpacken; Tests in einer nicht erhöhten PowerShell ausführen:

   ```powershell
   Set-Location 'C:\ELIS Daten\elis-live-status-test-v0.3'
   powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\tests\Test-ElisStatus.ps1
   powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\src\Publish-ElisStatus.ps1 -PublicDirectory 'C:\ELIS Daten\elis-live-status-test-v0.3\public'
   ```

   Den Publisher zweimal ausführen, um atomaren Datei-Austausch zu prüfen. Inhalt und Zeitstempel prüfen. `RemoteSigned` ist ausschließlich pro Prozess gesetzt.
3. Aus erhöhter Windows-PowerShell das geprüfte `deploy/Deploy-ElisStatus-Private.ps1` ausführen. Die fünf produktiven Dateien werden anhand festgelegter SHA-256 geprüft. Das Skript richtet die Verzeichnisse und die Aufgabe ein, **noch keine öffentliche IIS-Zuordnung**.
4. Laufzeitordner `C:\Program Files\ELIS-Live-Status` (Skripte, LOCAL SERVICE nur RX; SYSTEM und Administratoren FullControl). Datenordner `C:\inetpub\elis-live-status` (LOCAL SERVICE Modify, IUSR/IIS_IUSRS nur RX; SYSTEM/Administratoren FullControl). Die Daten werden nicht über OneDrive synchronisiert. Die ELIS-Originalinstallation bleibt unverändert.
5. Aufgabenplanung `ELIS Live Status - Refresh`, Konto Lokaler Dienst (SID S-1-5-19, ServiceAccount, Limited), keine Kennwörter, kein SYSTEM-/Admin-Lauf, `IgnoreNew`, 20 Sekunden Zeitlimit. Erstinstallation jede Minute. Danach `deploy/Set-ElisStatus-30sec.ps1` ausführen: zwei unbegrenzt wiederkehrende Minutentrigger um 30 Sekunden versetzt. Bei Neustart `StartWhenAvailable`, kein dauerhafter Prozess und keine überlappenden Abfragen.
6. `Get-ScheduledTaskInfo -TaskName 'ELIS Live Status - Refresh'` prüfen: `LastTaskResult` = 0, zeitnaher aktueller JSON-Zeitstempel. Frische Daten mindestens über zwei aufeinanderfolgende Ausführungen bestätigen. Genau vier Dateien: `index.html`, `status.css`, `status.js`, `status.json` (temporäre `.tmp` nur während atomarer Aktualisierung). ACLs überprüfen.
7. `deploy/Publish-ElisStatus-Web.ps1` erhöht ausführen. Voraussetzung: erfolgreicher Aufgabenlauf, aktuelle gefilterte JSON-Ausgabe, ausschließlich erwartete Dateien und vorhandene HTTPS-Bindung. Das Skript konfiguriert **nur** `Default Web Site/einsatzstatus`: SSL erforderlich, kein Directory Browsing, Handler nur lesend, Dateiendungen nur `.html`, `.css`, `.js`, `.json`, kein Clientcache; erst danach eigener virtueller IIS-Ordner. Kein neuer Netzwerkport oder siteweites IIS-Rewrite.
8. Browser und externe HTTPS-Prüfung: `index.html`, `status.css`, `status.js`, `status.json` = 200, HTTP ohne TLS = 403, Skripte/Fixtures/Web.config/temporäre Dateien = 404, bestehendes `/ELIS/` weiterhin 200. Dateihashes der drei statischen Assets mit Release vergleichen. Mehrere JSON-Zeitstempel im Abstand von etwa 30 Sekunden erfassen. Bei Fehler nicht verlinken; Ursache korrigieren oder den neuen Webpfad zurücknehmen.
9. TYPO3 Seite 2975: Inhaltselement 103227, „Text & Medien“, heller Hintergrund, zentriert, Label „Aktuellen Einsatzstatus anzeigen“ mit rotem Standardbutton. Redaktionslink auf `https://service.ff-kleinraming.at/einsatzstatus/index.html`. TYPO3-CSP erlaubt fremde iFrames/Connect-Ziele nur eingeschränkt; diese Schutzvorgabe nicht umgehen. Die Statusansicht ist mobilfreundlich und kann regulär per Link geöffnet werden.

### HTTPS-Voraussetzung und Wartung

Am 31.12.2026 wurde das bestehende ELIS-Webportal über IIS mit Let's Encrypt eingerichtet (HTTP-01, win-acme, SNI 443 `service.ff-kleinraming.at`). Das Zertifikat gilt für diesen Host; automatischer Renewal-Task `win-acme renew (acme-v02.api.letsencrypt.org)` verwaltet die Erneuerung. HTTP 80 für den ACME-Challengepfad bestehen lassen; der neue Statusbereich verlangt SSL. `ELISPublicURL` wurde vom Betreiber auf `https://service.ff-kleinraming.at/ELIS` gesetzt, anschließend Dienstneustart und tatsächlicher Anwendungstest. Erneuerung und Webportal regelmäßig prüfen; keine Zertifikatsschlüssel oder Konfigurationsdateien mit Zugangsdaten im Git ablegen.

## Testnachweis 31.12.2026

* Echte lokale XML-Schnittstelle im manuell angelegten Testalarm und nach Ende: aktive Meldung bzw. leere Liste bestätigt. Keine Rohdaten im Repository.
* V0.3: Windows PowerShell 5.1 und PowerShell 7.4.20 auf macOS: aktive/leere Liste, Originalstichwort und neuer benutzerdefinierter Begriff, Zeitformat, Fahrzeugfilter, Datenschutz, Mehrfachmeldungen, Tests/Übungen, ungültiges XML, XXE, Ausfall. Zweifaches atomisches Schreiben am Windows-Rechner: EXIT 0; allgemeine ExecutionPolicy blieb Restricted.
* Windows-Aufgabe als Lokaler Dienst installiert; automatische Läufe erfolgreich, ACLs geprüft. Versetzte Trigger ab 08:00:00 und 08:00:30, Ergebnis 0 um 08:00:30.
* IIS extern: HTTPS TLS geprüft, statische Dateien und JSON HTTP 200; unverschlüsselte Statusdatei HTTP 403, nicht zulässige Pfade HTTP 404, `/ELIS/` HTTPS 200. Externe JSON-Taktmessung: 08:01:31.786, 08:02:01.791, 08:02:31.775 MEZ; Intervalle 30,00 s und 29,98 s. Die drei statischen Dateihashes stimmen mit dem lokalen Stand überein. TYPO3-Link und Klick zur echten Statusseite bestätigt; Status „Kein Einsatz“ und echter Aktualisierungszeitpunkt angezeigt. Mobilprüfung 390 × 844: Kartenbreite 350 px, kein horizontaler Überlauf.

## Fehlerdiagnose / Rückbau

1. `Get-ScheduledTask -TaskName 'ELIS Live Status - Refresh'` und `Get-ScheduledTaskInfo` prüfen, anschließend `status.json` Zeitstempel/State; keine XML-Rohdaten in Tickets kopieren. Browser-Status nach 120 Sekunden veraltet. Datenerhebung nie von der öffentlichen Seite aus durchführen.
2. `Disable-ScheduledTask -TaskName 'ELIS Live Status - Refresh'` stoppt künftige Aktualisierungen; die Seite zeigt nach Ablauf der Frist „Status nicht verfügbar“. Bei sofortiger gewünschter Rücknahme zuerst TYPO3-Link ausblenden, dann ausschließlich die neue virtuelle IIS-Zuordnung `einsatzstatus` entfernen (`Remove-WebVirtualDirectory -Site 'Default Web Site' -Name 'einsatzstatus'`). Nur zugehörige ortsbezogene IIS-Einstellungen entfernen, nicht die vorhandene Website, HTTPS-Bindung, Portweiterleitung oder ELIS-Dienst stoppen.
3. Sicherung des vorherigen Releases, SHA-Prüfung, gezielte Wiederherstellung der geprüften Dateien und Aufgabe. Berechtigungen beibehalten; keine pauschalen FTP-, OneDrive- oder Webroot-Schreibrechte. Vor Entfernung von Datenordnern zusätzliche Freigabe und Backup einholen.

## Weiterentwicklung

Private GitHub-Quelle, keine automatische Produktionseinspielung. Änderungen in separatem Branch, Tests/Codeprüfung, explizite Freigabe, anschließend kontrollierter Release und Verifikation. Ein Versions-Tag bezeichnet exakt den getesteten Stand. Die Runtime-Datei `public/status.json` wird grundsätzlich ausgeschlossen. Tests ausschließlich mit synthetischen Daten oder lokaler, nicht publizierter Ausgabe ausführen.
