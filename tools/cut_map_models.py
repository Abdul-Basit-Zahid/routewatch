"""Cuts the magenta background out of the clay models in art/map and saves them small in assets/map."""
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance

root = Path(__file__).parent.parent
sizes = {'faisal_mosque': 360, 'pakistan_monument': 300, 'centaurus': 360, 'tree': 64, 'bus_3d': 200, 'van_3d': 200, 'stop': 160}

for name, size in sizes.items():
    colour = np.asarray(Image.open(root / f'art/map/{name}.png').convert('RGB'), dtype=float)
    red, green, blue = colour[..., 0], colour[..., 1], colour[..., 2]
    # Only the background has much more red and blue than green.
    pink = np.clip((np.minimum(red, blue) - green - 30) / 200, 0, 1)
    solid = 1 - pink
    # Take the pink light off the edges.
    red = np.where(blue > green, np.minimum(red, green + 18), red)
    blue = np.minimum(blue, green + 12)
    picture = Image.fromarray(np.dstack([red, green, blue, solid * 255]).round().astype('uint8'))
    picture = picture.crop(picture.getchannel('A').point(lambda a: 255 * (a > 20)).getbbox())
    picture.thumbnail((size, size), Image.Resampling.LANCZOS)
    if name == 'tree':
        picture = ImageEnhance.Brightness(picture).enhance(1.25)  # small trees look darker than they are
    picture.save(root / f'assets/map/{name}.png', optimize=True)
