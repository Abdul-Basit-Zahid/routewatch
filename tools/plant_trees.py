"""Puts trees on the map: picks spots inside the real parks and green areas of Islamabad.
The areas come from OpenStreetMap, the spots inside them are made up. Saves assets/map/trees.json."""
import json
import random
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

SOUTH, WEST, NORTH, EAST = 33.59, 72.93, 33.745, 73.20
SCALE = 20000  # pixels for one degree, so one pixel is about 5 metres
APART = 9  # pixels between trees, about 45 metres

box = f'({SOUTH},{WEST},{NORTH},{EAST})'
question = f"""[out:json][timeout:50];(
way[leisure~"^(park|garden)$"]{box};way[landuse~"^(grass|forest|recreation_ground)$"]{box};
way[natural~"^(wood|scrub)$"]{box};relation[natural=wood]{box};relation[landuse=forest]{box};way[building]{box};);out geom;"""
request = urllib.request.Request('https://overpass-api.de/api/interpreter',
                                 data=urllib.parse.urlencode({'data': question}).encode(),
                                 headers={'User-Agent': 'map-trees/1.0'})
areas = json.load(urllib.request.urlopen(request, timeout=60))['elements']

# Paint the green areas, then the buildings over them, and plant only where it is still green.
size = (int((EAST - WEST) * SCALE), int((NORTH - SOUTH) * SCALE))
land = Image.new('L', size)
draw = ImageDraw.Draw(land)
for area in sorted(areas, key=lambda a: 'building' in a['tags']):
    # A large wood is a relation: its edge comes in pieces, some of them holes.
    for part in area.get('members', [area]):
        shape = [((p['lon'] - WEST) * SCALE, (NORTH - p['lat']) * SCALE) for p in part.get('geometry', [])]
        if len(shape) > 2:
            draw.polygon(shape, fill=0 if 'building' in area['tags'] or part.get('role') == 'inner' else 255)

random.seed(1)  # the same trees every time
trees = []
for x in range(0, size[0], APART):
    for y in range(0, size[1], APART):
        px, py = x + random.randrange(APART), y + random.randrange(APART)
        if px < size[0] and py < size[1] and land.getpixel((px, py)) and random.random() < 0.7:
            trees.append([round(WEST + px / SCALE, 5), round(NORTH - py / SCALE, 5)])

Path(__file__).parent.parent.joinpath('assets/map/trees.json').write_text(
    json.dumps({'type': 'Feature', 'properties': {}, 'geometry': {'type': 'MultiPoint', 'coordinates': trees}}, separators=(',', ':')))
print(len(trees), 'trees')
