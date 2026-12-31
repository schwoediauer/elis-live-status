'use strict';
const card = document.getElementById('status-card');
const badge = document.getElementById('status-badge');
const list = document.getElementById('incident-list');
const meta = document.getElementById('status-meta');
const formats = new Intl.DateTimeFormat('de-AT', {timeZone:'Europe/Vienna',dateStyle:'medium',timeStyle:'short'});
const formatDate = val => formats.format(new Date(val)) + ' Uhr';
const permittedVehicles = new Set(['RLFA','KLF-A','KDO']);
function el(tag, text, cls) { const i = document.createElement(tag); if (text) i.textContent=text; if (cls) i.className=cls; return i; }
function detail(label,value){const d=el('div'); d.append(el('span',label),el('strong',value));return d}
function renderStatus(data,demo=false) {
  let checked=Date.parse(data?.checkedAt||'');
  let fresh=Number.isFinite(checked)&&(demo||Math.abs(Date.now()-checked)<120000);
  let state=fresh&&data?.version===1&&Array.isArray(data?.incidents)&&['idle','active','unavailable'].includes(data.state)?data.state:'unavailable';
  if(state==='active'&&(!data.incidents.length||data.incidents.length>50))state='unavailable';
  if(state==='idle'&&data.incidents.length)state='unavailable';
  card.dataset.state=state;
  list.replaceChildren();
  if(state==='active'){
    badge.textContent='Im Einsatz';
    for(const incident of data.incidents){
      const section=el('article','','incident');
      section.append(el('h2',typeof incident.keyword==='string'&&incident.keyword.length<=100?incident.keyword:'Feuerwehreinsatz'));
      const details=el('div','','detail');
      const started=Date.parse(incident.startedAt||'');
      const vehicles=Array.isArray(incident.vehicles)?[...new Set(incident.vehicles.filter(x=>permittedVehicles.has(x)))]:[];
      details.append(detail('Einsatzbeginn',Number.isFinite(started)?formatDate(started):'Nicht verfügbar'),detail('Zugeordnete Fahrzeuge',vehicles.length?vehicles.join(', '):'Keine Angabe'));
      section.append(details);list.append(section)
    }
  } else if(state==='idle'){
    badge.textContent='Kein Einsatz';list.append(el('h2','Derzeit kein laufender Einsatz'),el('p','Derzeit liegt keine veröffentlichbare laufende Einsatzmeldung vor.'));
  }else{
    badge.textContent='Status nicht verfügbar';list.append(el('h2','Keine aktuelle Statusinformation'),el('p','Die Daten können momentan nicht zuverlässig abgerufen werden.'));
  }
  meta.textContent=fresh?'Letzte Aktualisierung: '+formatDate(checked):'Keine aktuelle Statusinformation';
}
let busy=false;
async function refresh(){if(busy)return;busy=true;try{const res=await fetch('status.json',{cache:'no-store',credentials:'omit',signal:AbortSignal.timeout(4000)});if(!res.ok)throw Error();renderStatus(await res.json());}catch{renderStatus(null)}finally{busy=false}}
if(!document.body.hasAttribute('data-demo')){refresh();setInterval(refresh,30000);}
