#!/usr/bin/env python3
"""Build a geographic base layer from a fixed public OSM regional export.
Never call an external service with incident data. No contributor IDs copied.
Input: downloaded Overpass JSON of the fixed bounding box.
"""
from pathlib import Path
import json,sys
data=json.loads(Path(sys.argv[1]).read_text())
bbox=[14.39,47.965,14.59,48.085]
road_classes={'motorway','trunk','primary','secondary','tertiary','unclassified','residential','living_street','service'}
lines=[];places=[]
for e in data['elements']:
    t=e.get('tags',{})
    if e['type']=='way' and ('highway' in t or 'waterway' in t):
        k=t.get('highway') if t.get('highway') in road_classes else 'water' if t.get('waterway') in ('river','stream') else None
        if not k: continue
        coords=[[round(n['lon'],5),round(n['lat'],5)] for n in e.get('geometry',[]) if 'lat' in n and 'lon' in n]
        if len(coords)<2:continue
        lines.append([k,t.get('name','')[:100],coords])
    elif e['type']=='node' and t.get('place') in ('town','village','hamlet') and t.get('name'):
        places.append([t['name'][:100],round(e['lon'],5),round(e['lat'],5)])
obj={'bbox':bbox,'source':'OpenStreetMap contributors, ODbL 1.0','sourceDate':data.get('osm3s',{}).get('timestamp_osm_base'),'lines':lines,'places':places}
target=Path(__file__).with_name('roads.json');target.write_text(json.dumps(obj,ensure_ascii=False,separators=(',',':')))
print(len(lines),len(places),target.stat().st_size)
