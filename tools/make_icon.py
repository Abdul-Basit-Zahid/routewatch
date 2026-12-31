# Turns one square picture into the Android launcher icons.
#   python tools/make_icon.py path/to/icon.png      (needs: pip install pillow)
import os, sys
from PIL import Image

res = os.path.join(os.path.dirname(__file__), '..', 'android', 'app', 'src', 'main', 'res')
picture = Image.open(sys.argv[1]).convert('RGBA')
for name, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    picture.resize((size, size), Image.LANCZOS).save(os.path.join(res, f'mipmap-{name}', 'ic_launcher.png'))

# Newer phones cut the icon into their own shape, so give them a copy with a margin
# in the picture's own corner colour.
padded = Image.new('RGBA', (432, 432), picture.getpixel((0, 0)))
padded.paste(picture.resize((346, 346), Image.LANCZOS), (43, 43))
padded.save(os.path.join(res, 'mipmap-xxxhdpi', 'ic_launcher_foreground.png'))
with open(os.path.join(res, 'mipmap-anydpi-v26', 'ic_launcher.xml'), 'w', newline='') as xml:
    xml.write('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/brand"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''')
print('Icons updated. Run the app again to see it.')
