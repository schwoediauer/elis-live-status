# Lokale Kartenbasis (ODbL)

Fester Ausschnitt [14.39, 47.965, 14.59, 48.085] um Kleinraming/Steyr, aus öffentlich verfügbaren OpenStreetMap-Daten. Er enthält Straßen, Gewässer und Ortsnamen; keine Einsatzdaten, Suchabfragen oder personenbezogenen ELIS-Daten. Das abgeleitete Datenset `roads.json` steht unter [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/), © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright). Aktualisierung nur durch vorherigen Abruf dieses festen öffentlichen Ausschnitts, nicht durch Einsatzdaten. Kartenausschnitt wird im Browser lokal berechnet.

Overpass-Abfrage: `[out:json][timeout:30];(way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service)$"](47.965,14.39,48.085,14.59);way["waterway"~"^(river|stream)$"](47.965,14.39,48.085,14.59);node["place"~"^(town|village|hamlet)$"](47.965,14.39,48.085,14.59););out geom;`

Keine externe Karten-/Geocoding-Abfrage bei Einsatzanzeige. Kein Routing und keine Einsatzfahrzeit. Außerhalb des Ausschnitts wird kein Lagepunkt auf einer unpassenden Karte behauptet.
