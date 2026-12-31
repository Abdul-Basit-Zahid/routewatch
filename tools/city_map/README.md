# How the city map was made

`assets/map/islamabad.pmtiles` holds the streets, buildings, parks and names of the city. These scripts made it.
They are only needed to make the map again, for example with newer data. They need Python and `pip install requests`.

    cd tools/city_map
    python fetch_city.py --go        # roads, parks and names (OpenStreetMap) and buildings (Overture Maps)
    python fetch_surroundings.py     # the land around the city, and the letters of the labels
    python build_map.py              # writes islamabad.pmtiles: copy it to assets/map/

| File | What it does |
|---|---|
| `pmtiles.py` | Reads single tiles out of a big map file on the internet |
| `vector_tile.py` | Reads and writes one tile |
| `build_map.py` | Keeps what the app draws, estimates unknown heights, and makes simpler tiles for far away |

Overture keeps only its two newest releases online, so the date in `fetch_city.py` must be changed first.
How the map looks is set in `assets/map/style.json`, one line for each layer.
The trees come from `tools/plant_trees.py`, and the roads of the buses from `tools/get_roads.dart`.

Data: © OpenStreetMap contributors (ODbL), through OpenFreeMap and OpenMapTiles. Buildings: Overture Maps Foundation
(ODbL), which joins OpenStreetMap, Google Open Buildings and Microsoft footprints. Letters: Noto Sans (OFL).
