#!/usr/bin/env python3
"""Crop a full-page screenshot of app.ratel.sh and save it as a PNG 1,400 px wide.

Usage: crop.py SRC DST [LEFT TOP RIGHT BOTTOM]

The box is in CSS pixels of the page. The script finds the scale of SRC from CSS_WIDTH (default 1456).
Without a box, it removes the left rail (RAIL_CSS_WIDTH): the rail shows the organization switcher,
which can show the names of other customers.
"""
import os
import sys

from PIL import Image

# The width of the browser window in CSS pixels. Set CSS_WIDTH when the window has another width.
VIEWPORT_CSS_WIDTH = int(os.environ.get("CSS_WIDTH", "1456"))
RAIL_CSS_WIDTH = 238
OUT_WIDTH = 1400


def main(argv):
    if len(argv) not in (2, 6):
        sys.exit(__doc__)
    src, dst = argv[0], argv[1]
    image = Image.open(src).convert("RGB")
    scale = image.width / VIEWPORT_CSS_WIDTH
    if len(argv) == 6:
        box = [float(v) for v in argv[2:6]]
    else:
        box = [RAIL_CSS_WIDTH, 0, VIEWPORT_CSS_WIDTH, image.height / scale]
    image = image.crop(tuple(int(v * scale) for v in box))
    image = image.resize((OUT_WIDTH, int(image.height * OUT_WIDTH / image.width)), Image.LANCZOS)
    image.save(dst)
    print(dst, image.size)


if __name__ == "__main__":
    main(sys.argv[1:])
