# ELIS Live-Einsatzstatus · FF Kleinraming

**Version 0.4 (Produktiv, kontrollierte Abnahme) · 31.12.2026 · ABI Jürgen Schwödiauer**

Eine schlanke, vom ELIS-Webportal unabhängige öffentliche Statusanzeige. Ziel: Besucher können den laufenden Einsatzstatus abrufen, ohne die interne Schnittstelle öffentlich freizugeben oder das Alarmsystem von Besucherzahlen abhängig zu machen.

**Produktiv:** [Live-Einsatzstatus](https://service.ff-kleinraming.at/einsatzstatus/index.html). Ausschließlich HTTPS; die explizite Datei `index.html` ist erforderlich, weil der Webbereich nicht aufgeführte Dateiendungen ablehnt. Die Anzeige ist auf der [Startseite der Feuerwehr](https://www.ff-kleinraming.at/#c103228) direkt unterhalb des Sujetbereichs vor „Aktuelles“ verlinkt (Desktop rechtsbündig, mobil zentriert).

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

### Gemeinsame Entwicklungsbasis V0.4 – öffentlich / intern

Ein Repository, gemeinsame Darstellung. Öffentliche V0.4 mit Alarmstufe läuft seit 31.12.2026; seit 11:58 MEZ ist die Veröffentlichung auf bestätigte Datenquellen WAS/Manuell begrenzt. Der private Teil nutzt die dokumentierte ELIS-WCF-Ticketanmeldung, die bestehende ELIS-Mitgliedergruppe `Mannschaft` und lokale Karten. Vollständiges Schutzkonzept, Prüfergebnisse und gestufter Installationsweg: [interne Entwicklung](internal/README.md). Seit 12:34 MEZ ist der [Mitgliederbereich](https://service.ff-kleinraming.at/einsatzstatus-intern/index.ashx) direkt aus der öffentlichen Anzeige erreichbar. Keine internen Daten in der öffentlichen JSON-Antwort.

### Datenschutz / Datenvertrag

* `Einsatzgrund` wird in der Originalschreibweise als `keyword` übernommen. Neue und eigene ELIS-Stichwörter benötigen keine Listenpflege. Voraussetzung: In diesem Feld stehen ausschließlich geeignete Stichwörter, ohne Namen, Adressen oder personenbezogene Daten. Leere/ungültige Werte, offensichtliche E-Mail- und Telefonmuster sowie URL werden neutralisiert. Das ist keine zuverlässige generelle Erkennung von personenbezogenem Freitext.
* `Erhalten` → `startedAt` (ELIS-Serverzeit MEZ/MESZ, ISO-8601 mit Offset). Ungültige Uhrzeiten ergeben `null`. Keine tatsächliche Eintreffzeit.
* Nur `Fahrzeuge/WCFFahrzeug/Bezeichnung` und nur die freigegebenen Kürzel RLFA, KLF-A, KDO. Das sind dem Einsatz **zugeordnete** Fahrzeuge; keinesfalls eine Garantie für Ausrücken oder Einsatzbereitschaft. `FahrzeugeAlle` wird nicht gelesen.
* Explizite Probe-/Übungsalarm- und Fahrten-Stichwörter werden ausgeblendet. `ELIS Probealarm` wird in beiden Ansichten ausgeblendet (automatisierter Test). Für eine interne Feldprüfung ausschließlich fiktive Daten im kontrollierten Test verwenden; keinen irreführenden öffentlichen Einsatz auslösen. `! MANUELLER ALARM - ELIS !` bleibt dagegen ein öffentliches Stichwort, da dies auch ein echter Einsatz sein kann. Keine irreführenden Testeinsätze öffentlich auslösen.
* V0.4: `WCFEinsatzdaten/Alarmstufe` → `alarmLevel` (Ganzzahl; keine Ableitung aus Fahrzeugen; fehlende, ungültige oder mehrfache Werte = null). Stufe 1 im Testeinsatz stimmt mit der ELIS-Visualisierung überein. Der Betreiber hat am 31.12.2026 die Alarmstufe für die öffentliche Ansicht vorgesehen; quellenbezogene Veröffentlichungsprüfung bleibt Voraussetzung für den produktiven V0.4-Release.
* V0.4: `Status` → `incidentStatus` ausschließlich `Alarmiert`/`Ausgerückt`; `Erledigt` wird aus laufenden Meldungen ausgeschlossen. Fehlende/unbekannte Werte werden nicht geraten.
* V0.4: pro zugeordnetem, freigegebenem Fahrzeug `vehicleStatuses` mit `vehicle`, `code` (`LFKStatus`, nur kurzer validierter Buchstaben-/Zahlencode) und `reportedAt` (`LFKStatusTime`, ISO-8601 oder null). Nur `FW` = Frei Wache wurde eindeutig verifiziert; weitere Codes werden unverändert als Codes dargestellt. Vor Einsatzbeginn liegende Meldungen werden als veraltet markiert. Fehlende/ungültige Zeitstempel sind nicht bestätigbar. Das Aktualisieren der JSON-Datei bedeutet nicht, dass die LFK-Schnittstelle funktioniert. Interner Kandidat: keine StatusInfo-Freitexte, Funksystem-UID, Fahrzeugstandorte/Bereitschaftslisten oder Fahrzeugdaten ohne Einsatzzuordnung. Fahrzeugstatus dient nur zur Information; kein Nachweis der Einsatzbereitschaft. Erweiterung des bestehenden JSON-Schemas Version 1, alte Frontends ignorieren zusätzliche Felder.
* `state` = `active`, `idle` oder `unavailable`; `checkedAt` = Zeitpunkt des Abrufs in UTC. Bei Verbindungs-/Schemafehlern keine fiktiven Einsatzdaten. Der Browser zeigt nach 120 Sekunden ohne frische Daten „Status nicht verfügbar“. Die Anzeige ist nicht für operative Entscheidungen oder Alarmierungen bestimmt.
* Niemals echte Adressen, Kontakte, personenbezogene Informationen, GPS, interne Fahrzeugzustände, Roh-XML, Logdateien, Credentials oder Produktions-JSON im Git ablegen. XML wird nur im Speicher verarbeitet, DTD/External Entities sind untersagt, Feldwerte werden als Text gerendert.

## Repository-Struktur

| Pfad | Zweck |
|---|---|
| `src/ElisStatus.ps1` | XML lokal abrufen, parsen und filtern |
| `src/Publish-ElisStatus.ps1` | Atomar ausschließlich `status.json` erzeugen |
| `public/` | Statische HTML-, CSS- und JS-Assets, keine Laufzeitdaten |
| `tests/` | Synthetische XML-Fixtures und Filtertests |
| `preview/` | Offline-Vorschau mit synthetischen Testdaten |
| `deploy/` | Geprüfte Installationsschritte, Aufgabenplanung und IIS-Publikation |

## Erstinstallation der geprüften V0.3 auf dem ELIS-Rechner (Windows PowerShell 5.1)

Für diese Erstinstallation den Tag `v0.3` verwenden. Danach bei Bedarf die Upgrade-Anleitung unten verwenden.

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
9. TYPO3 Seite 2975: Inhaltselement 103228, „HTML“, ausschließlich ein statischer Link mit den vorhandenen TYPO3-Klassen `link-list link-list-sm-inline text-center text-md-end` und `btn btn-outline-secondary`. Label „Live-Einsatzstatus FF Kleinraming“, Desktop rechtsbündig, mobil in verfügbarer Breite. Das Vorgängerelement 103227 („Text & Medien“) ist verborgen und für Rückbau erhalten. Einsatzkarte und Zeltfest-Sujet bleiben unverändert. Redaktionslink auf `https://service.ff-kleinraming.at/einsatzstatus/index.html`. TYPO3-CSP erlaubt fremde iFrames/Connect-Ziele nur eingeschränkt; diese Schutzvorgabe nicht umgehen. Die Statusansicht ist mobilfreundlich und kann regulär per Link geöffnet werden.

### Öffentlicher V0.4-Teilrelease am 31.12.2026

Der Betreiber bestätigte um 10:09 MEZ die Freigabe der aus eigenen/WAS-Einsatzmeldungen stammenden Alarmstufe. Öffentlicher Teilrelease ab 10:13 MEZ: Runtime-Commit `6f270df78b252c3cb687e8fa8d3f6de01e892358`; Release-ZIP SHA-256 `1b3595682a1cb11f9b533825f2bd57e0b80f7fdfafdbbe052e218aa0c1ee6f99`. Windows PowerShell 5.1 Tests bestanden. V0.3-Backup im Programmordner angelegt, nur Parser, CSS und JS aktualisiert. Extern um 10:16 MEZ HTML, CSS, JS und JSON HTTP 200; alle drei statischen Dateihashes stimmen mit dem freigegebenen Stand überein. Bei manuellem Testeinsatz exakt die vier öffentlichen Eintragsschlüssel einschließlich numerischer Alarmstufe 1, keine internen Felder. Zwei Aktualisierungen im Abstand 30,14 Sekunden. Zu diesem Zeitpunkt war kein interner Endpunkt installiert. Der Quellenfilter wurde um 11:58 MEZ separat nachgezogen.

### V0.4-Upgrade einer bestehenden V0.3

`deploy/Upgrade-ElisStatus-v0.4.ps1` erwartet die geprüften V0.3-Hashes und die neuen Release-Dateien. Es sichert ausschließlich die drei geänderten Dateien im geschützten Programmordner, aktualisiert atomar CSS/JS und Parser, prüft die Dateihashes und Berechtigungen und lässt Task, IIS, Firewall und ELIS-Dienst unverändert. Kontrollierte Ausführung als Administrator aus dem geprüften entpackten Release. Separater öffentlicher Teilrelease nur mit `-PublicAlarmLevelOnly -IncidentSourcePublicationConfirmed`, nachdem die Herkunft und Berechtigung der Einsatzdaten nachgewiesen wurde; ansonsten bleibt die Sperre wirksam. Kein internes Verzeichnis und keine interne Datenroute werden installiert. Danach 30-Sekunden-Takt, öffentlichen JSON-Vertrag und HTTPS überprüfen. Rückbau mit demselben Skript und `-Rollback`; V0.3 zuvor gesichert.

### HTTPS-Voraussetzung und Wartung

Am 31.12.2026 wurde das bestehende ELIS-Webportal über IIS mit Let's Encrypt eingerichtet (HTTP-01, win-acme, SNI 443 `service.ff-kleinraming.at`). Das Zertifikat gilt für diesen Host; automatischer Renewal-Task `win-acme renew (acme-v02.api.letsencrypt.org)` verwaltet die Erneuerung. HTTP 80 für den ACME-Challengepfad bestehen lassen; der neue Statusbereich verlangt SSL. `ELISPublicURL` wurde vom Betreiber auf `https://service.ff-kleinraming.at/ELIS` gesetzt, anschließend Dienstneustart und tatsächlicher Anwendungstest. Erneuerung und Webportal regelmäßig prüfen; keine Zertifikatsschlüssel oder Konfigurationsdateien mit Zugangsdaten im Git ablegen.

## Testnachweis 31.12.2026

* Echte lokale XML-Schnittstelle im manuell angelegten Testalarm und nach Ende: aktive Meldung bzw. leere Liste bestätigt. Keine Rohdaten im Repository.
* V0.3: Windows PowerShell 5.1 und PowerShell 7.4.20 auf macOS: aktive/leere Liste, Originalstichwort und neuer benutzerdefinierter Begriff, Zeitformat, Fahrzeugfilter, Datenschutz, Mehrfachmeldungen, Tests/Übungen, ungültiges XML, XXE, Ausfall. Zweifaches atomisches Schreiben am Windows-Rechner: EXIT 0; allgemeine ExecutionPolicy blieb Restricted.
* Windows-Aufgabe als Lokaler Dienst installiert; automatische Läufe erfolgreich, ACLs geprüft. Versetzte Trigger ab 08:00:00 und 08:00:30, Ergebnis 0 um 08:00:30.
* IIS extern: HTTPS TLS geprüft, statische Dateien und JSON HTTP 200; unverschlüsselte Statusdatei HTTP 403, nicht zulässige Pfade HTTP 404, `/ELIS/` HTTPS 200. Externe JSON-Taktmessung: 08:01:31.786, 08:02:01.791, 08:02:31.775 MEZ; Intervalle 30,00 s und 29,98 s. Die drei statischen Dateihashes stimmen mit dem lokalen Stand überein. TYPO3-Link und Klick zur echten Statusseite bestätigt; Status „Kein Einsatz“ und echter Aktualisierungszeitpunkt angezeigt. Mobilprüfung 390 × 844: Kartenbreite 350 px, kein horizontaler Überlauf. Abschließende Startseiten-Abnahme: nur ein öffentlicher, rechtsbündiger Statuslink; mobil 360 px breit, zentriert, kein horizontaler Überlauf. Nach dem manuell angelegten Testalarm wurde um 08:28 MEZ der Zustand `idle` mit 0 Einsätzen bestätigt.

## Fehlerdiagnose / Rückbau

1. `Get-ScheduledTask -TaskName 'ELIS Live Status - Refresh'` und `Get-ScheduledTaskInfo` prüfen, anschließend `status.json` Zeitstempel/State; keine XML-Rohdaten in Tickets kopieren. Browser-Status nach 120 Sekunden veraltet. Datenerhebung nie von der öffentlichen Seite aus durchführen.
2. `Disable-ScheduledTask -TaskName 'ELIS Live Status - Refresh'` stoppt künftige Aktualisierungen; die Seite zeigt nach Ablauf der Frist „Status nicht verfügbar“. Bei sofortiger gewünschter Rücknahme zuerst TYPO3-Link ausblenden, dann ausschließlich die neue virtuelle IIS-Zuordnung `einsatzstatus` entfernen (`Remove-WebVirtualDirectory -Site 'Default Web Site' -Name 'einsatzstatus'`). Nur zugehörige ortsbezogene IIS-Einstellungen entfernen, nicht die vorhandene Website, HTTPS-Bindung, Portweiterleitung oder ELIS-Dienst stoppen.
3. Sicherung des vorherigen Releases, SHA-Prüfung, gezielte Wiederherstellung der geprüften Dateien und Aufgabe. Berechtigungen beibehalten; keine pauschalen FTP-, OneDrive- oder Webroot-Schreibrechte. Vor Entfernung von Datenordnern zusätzliche Freigabe und Backup einholen.

## Weiterentwicklung

Beide V0.4-Ansichten sind produktiv; die interne Anzeige befindet sich in kontrollierter Abnahme. Die ELIS XML-Schnittstellenbeschreibung vom 09.03.2026, Kapitel 2.4, dokumentiert `ELISFahrzeugStatus`. Am 31.12.2026 wurde auf dem ELIS-Rechner der eigenständige Datensatz `RESTFahrzeugStatus/Fahrzeugstatus/WCFFahrzeugStatus` mit `FahrzeugName=Florian` und passender Florian-Funk-Unit verifiziert. Es werden ausschließlich der kurze LFK-Code und sein ELIS-Zeitstempel ausgelesen, unabhängig von Einsatzmeldungen. Code 0 wurde durch Abgleich mit der nativen ELIS-Anzeige zum gleichen Zeitstempel als zuletzt unbesetzt bestätigt. Die besetzte Kennung bleibt offen. Keine Rückschlüsse aus `ImDienst`/`Disponierbar`. Die [LFK-Nutzungshinweise](https://einsatz-api.ooelfv.at/info/) beschränken via Token bezogene Daten auf den Aktiv- und Reservistenstand der eigenen Feuerwehr. Öffentliche Freigabe der aus LFK-Daten bezogenen Statusinformationen ist vor Veröffentlichung zu klären. Der öffentliche Upgrade-Weg ist standardmäßig gesperrt und erfordert die separate Bestätigung der Datenherkunft; die interne Freigabe erfordert davon unabhängig die nachgewiesene Berechtigung und eine funktionierende Anmeldung.

Öffentliches GitHub-Repository, keine automatische Produktionseinspielung. Keine Zugangsdaten, Einsatzrohdaten oder personenbezogenen Daten veröffentlichen. Änderungen in separatem Branch, Tests/Codeprüfung, explizite Freigabe, anschließend kontrollierter Release und Verifikation. Ein Versions-Tag bezeichnet exakt den getesteten Stand. Die Runtime-Datei `public/status.json` wird grundsätzlich ausgeschlossen. Tests ausschließlich mit synthetischen Daten oder lokaler, nicht publizierter Ausgabe ausführen. V0.4 löst beim Wechsel der Seite in den Vordergrund zusätzlich eine Abfrage aus.

### Produktiver Stand der kombinierten V0.4 (31.12.2026)

- 11:58 MEZ: Quellenfilter WAS/Manuell live; öffentliche JSON-Einsatzfelder unverändert `keyword`, `startedAt`, `vehicles`, `alarmLevel`.
- 12:16 MEZ: echte ELIS-Anmeldung und Abmeldung erfolgreich. 12:29 MEZ: separater interner Task, geschützte ProgramData-Datei, Zugriff aktiviert. Extern gültiges TLS, ohne Anmeldung API 401, direkter Zugriff auf interne Statusdatei, Web.config und DLL jeweils 404; Cache-Control no-store.
- 12:32 MEZ: authentifizierte Anzeige einer Testmeldung mit Einsatzstatus, Adresse, Information, Karte und als veraltet markierten Fahrzeugmeldungen, Florianstation sichtbar. Anrufer war nicht befüllt. Unabhängige LFK-Fehlerbehebung und vollständiger Feldtest bleiben offen.
- 12:34 MEZ: direkter Mitgliederlink und CSS veröffentlicht; HTTPS 200, anonyme interne JSON-API weiterhin 401. Die öffentliche JS-Datei bleibt bewusst auf dem geprüften V0.4-Teilrelease (SHA-256 `8384ff9894051189516caee800d9793479b62ab3a7bad26318e4db5849437a3d`); interne JS-Datei verwendet den gemeinsamen erweiterten Quellstand. Keine Änderung der TYPO3-Platzierung, des ELIS-Dienstes, der Firewall oder der öffentlichen JSON-Felder. Rückbau des Links: die beiden gesicherten statischen Dateien im geschützten Backup-Ordner `backup-v0.4-before-member-link` wiederherstellen, interne Authentifizierung separat über das dokumentierte Rückbauverfahren. Historische V0.3-zu-V0.4-Skripte erwarten den damaligen exakt geprüften Teilrelease (nicht die später erweiterte CSS/JS-Datei); bei abweichenden Hashes nicht ausführen.
