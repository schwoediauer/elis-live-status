'use strict';
const allowInternal = document.body.dataset.audience === 'internal';
const card = document.getElementById('status-card');
const badge = document.getElementById('status-badge');
const list = document.getElementById('incident-list');
const meta = document.getElementById('status-meta');
const formats = new Intl.DateTimeFormat('de-AT', {timeZone:'Europe/Vienna',dateStyle:'medium',timeStyle:'short'});
const formatDate = val => formats.format(new Date(val)) + ' Uhr';
const permittedVehicles = new Set(['RLFA','KLF-A','KDO']);
const phaseLabels = new Set(['Alarmiert','Ausgerückt']);
const knownCodes = new Map([['FW','Frei Wache']]); // Only code verified against the ELIS portal.
const validCode = v => typeof v==='string' && /^(?:[A-Z]{1,4}|[0-9]{1,2})$/.test(v);
function vehicleReport(name,reports,started,checked) {
  const row=el('li','','vehicle-row'); row.append(el('strong',name));
  const matches=Array.isArray(reports)?reports.filter(x=>x&&x.vehicle===name):[];
  const r=matches.length===1?matches[0]:null;
  let t=Date.parse(r?.reportedAt||'');
  const code=validCode(r?.code)?r.code:null;
  const validTime=Number.isFinite(t)&&t<=checked+120000;
  const preIncident=validTime&&Number.isFinite(started)&&t<started;
  const uncertain=!code||!validTime||!Number.isFinite(started);
  const state=el('div','','vehicle-report');
  state.append(el('span',code?('LFK: '+(knownCodes.has(code)?knownCodes.get(code)+' ('+code+')':code)):'Keine LFK-Rückmeldung'));
  if(code&&validTime)state.append(el('small','Letzte Meldung: '+formatDate(t)));
  if(preIncident)state.append(el('small','Veraltet – vor Einsatzbeginn','vehicle-warning'));
  else if(uncertain)state.append(el('small','Aktualität nicht bestätigbar','vehicle-warning'));
  row.append(state);return row;
}
function el(tag, text, cls) { const i = document.createElement(tag); if (text) i.textContent=text; if (cls) i.className=cls; return i; }
function detail(label,value){const d=el('div'); d.append(el('span',label),el('strong',value));return d}
function renderFlorian(data,fresh,checked){
  if(!allowInternal)return;
  const exists=data?.version===1&&Object.prototype.hasOwnProperty.call(data,'florianStation');
  let box=document.getElementById('florian-card');
  if(!exists&&!box)return; // Older schema-1 publisher remains compatible.
  if(!box){box=el('section','','station-card');box.id='florian-card';box.setAttribute('aria-live','polite');meta.before(box)}
  const r=fresh&&exists?data.florianStation:null;
  const t=Date.parse(r?.reportedAt||'');
  const validTime=Number.isFinite(t)&&t<=checked+120000;
  const code=validCode(r?.code)?r.code:null;
  const known=validTime&&code&&['occupied','vacant'].includes(r?.state);
  box.replaceChildren(el('h2','Florianstation'),el('strong',known?(r.state==='occupied'?'Zuletzt als besetzt gemeldet':'Zuletzt als unbesetzt gemeldet'):'Besetzungsstatus nicht bestätigt','station-state'));
  if(code)box.append(el('small','Letzter ELIS-Code: '+code+(validTime?' · '+formatDate(t):'')));
  box.append(el('small','Eigenständige Statusmeldung. Aktualität der LFK-Schnittstelle nicht bestätigt.'));
}
const mapState=new Map();
let mapDataPromise;
function loadMap(){
  if(!mapDataPromise)mapDataPromise=fetch('roads.json',{cache:'force-cache',credentials:'same-origin'}).then(r=>{if(!r.ok)throw Error();return r.json()}).then(m=>{
    if(!Array.isArray(m.bbox)||m.bbox.length!==4||!Array.isArray(m.lines)||!Array.isArray(m.places))throw Error();return m;
  }).catch(e=>{mapDataPromise=undefined;throw e;});
  return mapDataPromise;
}
const svgNS='http://www.w3.org/2000/svg';
function sv(tag,attrs={},label){
  const n=document.createElementNS(svgNS,tag);for(const [k,v] of Object.entries(attrs))n.setAttribute(k,String(v));if(label)n.textContent=label;return n;
}
function drawMap(container,coords,data,demo){
  if(!container.isConnected)return;
  const [west,south,east,north]=data.bbox;
  if(coords.longitude<west||coords.longitude>east||coords.latitude<south||coords.latitude>north){
    container.replaceChildren(el('strong','Einsatzort außerhalb des lokalen Kartenbereichs'),el('small','Keine externe Kartenabfrage.'));return;
  }
  const key=coords.latitude+','+coords.longitude;let km=mapState.get(key)||1;
  const W=640,H=330,cos=Math.cos(coords.latitude*Math.PI/180);
  const x=lon=>(lon-coords.longitude)*111.32*cos*W/(2*km)+W/2;
  const y=lat=>H/2-(lat-coords.latitude)*111.32*W/(2*km);
  const canvas=sv('svg',{viewBox:'0 0 '+W+' '+H,role:'img','aria-label':demo?'Lokale Regionalkarte mit fiktivem Testmarker':'Lokale Karte mit Einsatzmarker'});
  const major=new Set(['motorway','trunk','primary','secondary','tertiary']);
  const order={water:0,service:1,living_street:1,residential:2,unclassified:2,tertiary:3,secondary:4,primary:5,trunk:6,motorway:6};
  const visible=[];
  for(const [kind,name,points] of data.lines){
    if(!Array.isArray(points)||points.length<2)continue;
    const projected=points.map(p=>[x(p[0]),y(p[1])]);
    if(projected.every(p=>p[0]<-12)||projected.every(p=>p[0]>W+12)||projected.every(p=>p[1]<-12)||projected.every(p=>p[1]>H+12))continue;
    visible.push([kind,name,projected]);
  }
  visible.sort((a,b)=>(order[a[0]]||0)-(order[b[0]]||0));
  for(const [kind,name,points] of visible){
    let d=points.map((p,i)=>(i?'L':'M')+p[0].toFixed(1)+' '+p[1].toFixed(1)).join(' ');
    canvas.append(sv('path',{d,fill:'none',stroke:kind==='water'?'#86b7d4':major.has(kind)?'#8e8d81':'#c3c0b5','stroke-width':kind==='water'?3:major.has(kind)?3:1.2,'stroke-linecap':'round','stroke-linejoin':'round'}));
    if(major.has(kind)&&name&&km<=1){const p=points.find(p=>p[0]>20&&p[0]<W-100&&p[1]>15&&p[1]<H-10);if(p)canvas.append(sv('text',{x:p[0],y:p[1]-5,class:'map-road-text'},name));}
  }
  for(const [name,lon,lat] of data.places){let px=x(lon),py=y(lat);if(px>10&&px<W-70&&py>18&&py<H-10)canvas.append(sv('text',{x:px,y:py,class:'map-place-text'},name));}
  canvas.append(sv('circle',{cx:W/2,cy:H/2,r:12,fill:'#fff',stroke:'#a91218','stroke-width':3}),sv('circle',{cx:W/2,cy:H/2,r:5,fill:'#a91218'}));
  const controls=el('div','','map-controls');for(const [label,next] of [['−',Math.min(4,km*2)],['+',Math.max(.25,km/2)]]){const b=el('button',label);b.type='button';b.setAttribute('aria-label',label==='+'?'Karte vergrößern':'Karte verkleinern');b.disabled=next===km;b.addEventListener('click',()=>{mapState.set(key,next);drawMap(container,coords,data,demo)});controls.append(b)}
  const credit=el('small',(demo?'Fiktiver Testmarker · ':'')+'© OpenStreetMap-Mitwirkende · ODbL 1.0 · Lokaler Ausschnitt · '+(2*km)+' km breit');
  const license=el('a','Lizenz');license.href='https://www.openstreetmap.org/copyright';license.rel='noreferrer noopener';license.target='_blank';credit.append(' · ',license);
  container.replaceChildren(canvas,controls,credit);container.classList.add('geo-map');
}
function incidentDetails(incident,demo){
  const box=el('section','','internal-details');box.append(el('h3','Interne Einsatzdetails'));
  const safe=(v,max)=>typeof v==='string'&&v.length&&v.length<=max?v:'Keine Angabe';
  const d=el('div','','internal-grid');
  d.append(detail('Einsatzort / Adresse',safe(incident.location,500)),detail('Anrufer',safe(incident.caller,250)),detail('Info',safe(incident.information,2000)));box.append(d);
  const coords=incident.coordinates;
  const valid=coords&&Number.isFinite(coords.latitude)&&Number.isFinite(coords.longitude)&&Math.abs(coords.latitude)<=90&&Math.abs(coords.longitude)<=180&&(coords.latitude!==0||coords.longitude!==0);
  const map=el('div','','incident-map');
  if(valid){
    map.append(el('strong','Lokale Karte wird geladen'));
    loadMap().then(data=>drawMap(map,coords,data,demo)).catch(()=>{if(map.isConnected)map.replaceChildren(el('strong','Lokale Karte nicht verfügbar'),el('small','Keine externe Kartenabfrage.'));});
  }else{map.append(el('strong','Keine bestätigten Einsatzkoordinaten'));}
  box.append(map);return box;
}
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
      details.append(detail('Einsatzbeginn',Number.isFinite(started)?formatDate(started):'Nicht verfügbar'));
      if(Object.prototype.hasOwnProperty.call(incident,'alarmLevel')){
        const level=incident.alarmLevel; details.classList.add('has-alarm-level');
        details.append(detail('Alarmstufe',Number.isInteger(level)&&level>=0&&level<=99?String(level):'Keine Angabe'));
      }
      if(allowInternal&&Object.prototype.hasOwnProperty.call(incident,'incidentStatus')&&Array.isArray(incident.vehicleStatuses)){
        details.prepend(detail('Einsatzstatus',phaseLabels.has(incident.incidentStatus)?incident.incidentStatus:'Keine Angabe'));
        if(vehicles.length){
          const box=el('div','','vehicle-box');box.append(el('h3','Zugeordnete Fahrzeuge · letzte LFK-Meldungen'));
          const ul=el('ul','','vehicle-list');for(const name of vehicles)ul.append(vehicleReport(name,incident.vehicleStatuses,started,checked));
          box.append(ul,el('p','Die Zeitangabe ist der Zeitpunkt der letzten LFK-Rückmeldung, nicht der Datenabruf. Kein Nachweis der aktuellen Einsatzbereitschaft.','vehicle-note'));
          section.append(details,box);
        }else{details.append(detail('Zugeordnete Fahrzeuge','Keine Angabe'));section.append(details);}
      }else{details.append(detail('Zugeordnete Fahrzeuge',vehicles.length?vehicles.join(', '):'Keine Angabe'));section.append(details);}
      if(allowInternal)section.append(incidentDetails(incident,demo));
      list.append(section)
    }
  } else if(state==='idle'){
    badge.textContent='Kein Einsatz';list.append(el('h2','Derzeit kein laufender Einsatz'),el('p',allowInternal?'Derzeit ist kein laufender Einsatz im ELIS erfasst.':'Derzeit liegt keine veröffentlichbare laufende Einsatzmeldung vor.'));
  }else{
    badge.textContent='Status nicht verfügbar';list.append(el('h2','Keine aktuelle Statusinformation'),el('p','Die Daten können momentan nicht zuverlässig abgerufen werden.'));
  }
  renderFlorian(data,fresh,checked);
  meta.textContent=fresh?'Letzte Aktualisierung: '+formatDate(checked):'Keine aktuelle Statusinformation';
}
let busy=false;
async function refresh(){if(busy)return;busy=true;try{const res=await fetch(allowInternal?'index.ashx?view=status':'status.json',{cache:'no-store',credentials:allowInternal?'same-origin':'omit',signal:AbortSignal.timeout(12000)});if(allowInternal&&res.status===401){renderStatus(null);location.replace('index.ashx');return;}if(!res.ok)throw Error();renderStatus(await res.json());}catch{renderStatus(null)}finally{busy=false}}
if(!document.body.hasAttribute('data-demo')){refresh();setInterval(refresh,30000);document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible')refresh()});}
