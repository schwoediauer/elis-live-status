#!/usr/bin/env python3
"""Generate local synthetic previews. Never use live incident data as input."""
from pathlib import Path
import json, shutil
base=Path(__file__).resolve().parent
root=base.parent
html=(root/'public/index.html').read_text()
css=(root/'public/status.css').read_text()
js=(root/'public/status.js').read_text()
data=json.loads((base/'demo-data.json').read_text())
if (root/'mapdata/roads.json').exists():shutil.copyfile(root/'mapdata/roads.json',base/'roads.json')
controls='<div class="controls"><button data-demo-state="alarmiert" aria-pressed="true">Alarmiert</button><button data-demo-state="ausgerueckt" aria-pressed="false">Ausgerückt</button><button data-demo-state="idle" aria-pressed="false">Kein Einsatz</button><button data-demo-state="unavailable" aria-pressed="false">Schnittstelle nicht verfügbar</button></div>'
for audience,name in [('public','Status-Vorschau-Oeffentlich.html'),('internal','Status-Vorschau.html')]:
    payload=data if audience=='internal' else {k:{'version':1,'state':v['state'],'checkedAt':v['checkedAt'],'incidents':[{f:i[f] for f in ('keyword','startedAt','vehicles','alarmLevel')} for i in v['incidents']]} for k,v in data.items()}
    label='INTERN (Anmeldung noch nicht eingerichtet)' if audience=='internal' else 'ÖFFENTLICH'
    page=html.replace('/einsatzstatus-intern/index.ashx','Status-Vorschau-Login.html').replace('<link rel="stylesheet" href="status.css"><script defer src="status.js"></script>','<style>'+css+'</style>')
    page=page.replace('<body>','<body data-demo data-audience="'+audience+'"><div class="demo">V0.4 · '+label+' · ausschließlich synthetische Testdaten</div>')
    page=page.replace('<section class="card"',controls+'<section class="card"',1)
    if audience=='internal': page=page.replace('Keine Einsatzadresse, Standort- oder Personendaten.','Interne Vorschau. Ausschließlich fiktive Daten, kein echter Mitgliederzugang.').replace('<a class="member-link" href="Status-Vorschau-Login.html">Mitgliederbereich →</a>','<a class="member-link" href="Status-Vorschau-Oeffentlich.html">← Öffentlicher Einsatzstatus</a>')
    script='const demoData='+json.dumps(payload,ensure_ascii=False)+';\nfunction show(s){document.querySelectorAll("[data-demo-state]").forEach(b=>b.setAttribute("aria-pressed",String(b.dataset.demoState===s)));renderStatus(demoData[s],true)}\ndocument.querySelectorAll("[data-demo-state]").forEach(b=>b.addEventListener("click",()=>show(b.dataset.demoState)));show("alarmiert");'
    page=page.replace('</body>','<script>'+js+'\n'+script+'</script></body>')
    (base/name).write_text(page)

login='<!doctype html><html lang="de-AT"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Mitgliederbereich | FF Kleinraming</title><style>CSS_HERE</style></head><body><div class="demo">V0.4 · LOGIN-VORSCHAU · Keine Zugangsdaten eingeben</div><header><p>Freiwillige Feuerwehr · Intern</p><h1>Kleinraming</h1></header><main><p class="eyebrow">Mitgliederbereich</p><section class="card login-card"><h2>Mit ELIS anmelden</h2><p>Nur für berechtigte Mitglieder der FF Kleinraming. Verwende beim späteren Echtbetrieb deine bestehenden ELIS-Zugangsdaten.</p><form><label for="login">ELIS-Benutzername</label><input id="login" disabled placeholder="ELIS-Benutzer"><label for="password">ELIS-Passwort</label><input id="password" type="password" disabled placeholder="••••••••"><a class="member-preview-btn" href="Status-Vorschau.html">Testansicht öffnen →</a></form></section><p><a href="Status-Vorschau-Oeffentlich.html">← Öffentlicher Einsatzstatus</a></p></main></body></html>'
(base/'Status-Vorschau-Login.html').write_text(login.replace('CSS_HERE',css))
