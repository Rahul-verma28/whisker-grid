"""Finishes a vinyl-pipeline character icon as a die-cut sticker: a cream border that
follows the silhouette plus a soft warm drop shadow (no dark ink lines, per the art bible).
   python tools/sticker_icon.py assets/characters/cat_icon.png
"""
import os
import sys

from PIL import Image, ImageFilter

BORDER = (255, 248, 236)
SHADOW = (92, 52, 28)

import numpy as np

# Head ellipse in icon pixels for the vinyl portrait camera (ortho 1.62 on 384 px, centred
# at z 1.30; head centre z 1.22, lower half radii 0.78 x 0.36 world units).
CHIN = (192.0, 211.0, 185.0, 84.0)


def round_chin(im):
    a = np.asarray(im.getchannel("A")).astype(np.float32)
    h, w = a.shape
    cx, cy, rx, ry = (v * w / 384.0 for v in CHIN)
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2)
    mask = np.where(yy < cy, 1.0, np.clip((1.0 - d) * ry / 1.6, 0.0, 1.0))
    im.putalpha(Image.fromarray((a * mask).astype(np.uint8)))
    return im


keep_shape = "--keep-shape" in sys.argv
for path in [a for a in sys.argv[1:] if not a.startswith("--")]:
    im = Image.open(path).convert("RGBA")
    if not keep_shape:
        im = round_chin(im)
    w, h = im.size
    pad = 18
    alpha = Image.new("L", (w + pad * 2, h + pad * 2), 0)
    alpha.paste(im.getchannel("A"), (pad, pad))
    alpha = alpha.point(lambda v: 255 if v > 40 else int(v * 6.3))
    ring = alpha.filter(ImageFilter.MaxFilter(11)).filter(ImageFilter.GaussianBlur(1.0))
    shadow = alpha.filter(ImageFilter.MaxFilter(11)).filter(ImageFilter.GaussianBlur(7)).point(lambda v: int(v * 0.32))
    out = Image.new("RGBA", alpha.size, (0, 0, 0, 0))
    out.paste(Image.new("RGBA", alpha.size, SHADOW + (255,)), (0, 7), shadow)
    out.paste(Image.new("RGBA", alpha.size, BORDER + (255,)), (0, 0), ring)
    out.alpha_composite(im, (pad, pad))
    out.save(path)
    print("sticker", os.path.basename(path))
