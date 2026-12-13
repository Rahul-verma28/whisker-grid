"""Builds every Play Store / Android graphic from the Blender renders.
   python tools/make_store_art.py            (icons + feature graphic)
   python tools/make_store_art.py shots      (also frames store/raw_shots/*.png into store screenshots)
Outputs:
  assets/android/icon_192.png, adaptive_fg_432.png, adaptive_bg_432.png, adaptive_mono_432.png
  store/icon_512.png, store/feature_graphic_1024x500.png, store/screenshots/*.png
"""
import glob
import math
import os
import sys

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STORE = os.path.join(ROOT, "store")
ANDROID = os.path.join(ROOT, "assets", "android")
CHARS = os.path.join(ROOT, "assets", "characters")
FONT = os.path.join(ROOT, "assets", "fonts", "Fredoka.ttf")
os.makedirs(ANDROID, exist_ok=True)
os.makedirs(os.path.join(STORE, "screenshots"), exist_ok=True)

ORANGE = (240, 138, 44)
CREAM = (251, 241, 228)
INK = (74, 58, 53)
# the Cozy Cream region colours (scripts/palette.gd)
TILES = [(0xF0, 0x9A, 0xC0), (0x7F, 0xD3, 0xA4), (0xEE, 0xC5, 0x6A), (0x86, 0xB7, 0xEC), (0xA7, 0xA3, 0xEE), (0xF7, 0xA6, 0x8C)]


def font(size, weight=650):
    f = ImageFont.truetype(FONT, size)
    try:
        axes = f.get_variation_axes()
        f.set_variation_by_axes([weight if a["name"] in (b"Weight", "Weight") else a["default"] for a in axes])
    except Exception:
        pass
    return f


def gradient(w, h, top, bottom, radial=False):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            if radial:
                t = min(1.0, math.hypot(x - w / 2, y - h / 2) / (0.72 * max(w, h)))
            else:
                t = y / (h - 1)
            px[x, y] = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    return img.convert("RGBA")


def tiles(img, step, size, alpha, rot=0.0, offset=(0, 0)):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    w, h = img.size
    k = 0
    for r in range(-1, h // step + 2):
        for c in range(-1, w // step + 2):
            x = c * step + (r % 2) * step // 2 + offset[0]
            y = r * step + offset[1]
            col = TILES[(r * 3 + c * 5) % len(TILES)]
            d.rounded_rectangle([x, y, x + size, y + size], radius=size // 4, fill=col + (alpha,))
            k += 1
    if rot:
        layer = layer.rotate(rot, resample=Image.BICUBIC)
    return Image.alpha_composite(img, layer)


def shadow(im, radius=14, offset=(0, 10), opacity=0.35):
    pad = int(radius * 2 + 4)
    ox = pad + offset[0]
    oy = pad + offset[1]
    cw = im.width + pad * 2 + abs(offset[0])
    ch = im.height + pad * 2 + abs(offset[1])
    a = Image.new("L", (cw, ch), 0)
    a.paste(im.getchannel("A").point(lambda v: int(v * opacity)), (ox, oy))
    s = Image.new("RGBA", (cw, ch), (60, 30, 15, 255))
    s.putalpha(a.filter(ImageFilter.GaussianBlur(radius)))
    out = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    out = Image.alpha_composite(out, s)
    out.alpha_composite(im, (pad, pad))
    return crop_alpha(out, 2)


def crop_alpha(im, pad=8):
    bbox = im.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    l, t, r, b = bbox
    return im.crop((max(0, l - pad), max(0, t - pad), min(im.width, r + pad), min(im.height, b + pad)))


def fit(im, w, h):
    s = min(w / im.width, h / im.height)
    return im.resize((max(1, int(im.width * s)), max(1, int(im.height * s))), Image.LANCZOS)


def text_outline(d, xy, text, f, fill, outline, width, anchor="la"):
    d.text(xy, text, font=f, fill=fill, anchor=anchor, stroke_width=width, stroke_fill=outline)


def pop(im, sat=1.25, con=1.08):
    rgb = im.convert("RGB")
    rgb = ImageEnhance.Color(rgb).enhance(sat)
    rgb = ImageEnhance.Contrast(rgb).enhance(con)
    out = rgb.convert("RGBA")
    out.putalpha(im.getchannel("A"))
    return out


# ================================================================ icons

def icon_background(size):
    # sky blue: the orange cat pops against its complementary colour, even at 48 px
    bg = gradient(size, size, (150, 214, 250), (70, 140, 225), radial=True)
    return tiles(bg, step=size // 4, size=size // 6, alpha=34, rot=12)


def sticker(im, ring):
    """Cream die-cut border around the silhouette, like the friends on the game board."""
    w, h = im.size
    pad = ring * 2
    a = Image.new("L", (w + pad * 2, h + pad * 2), 0)
    a.paste(im.getchannel("A"), (pad, pad))
    a = a.point(lambda v: 255 if v > 40 else int(v * 6.3))
    rr = a.filter(ImageFilter.MaxFilter(ring * 2 + 1)).filter(ImageFilter.GaussianBlur(1.2))
    out = Image.new("RGBA", a.size, (0, 0, 0, 0))
    out.paste(Image.new("RGBA", a.size, (255, 248, 236, 255)), (0, 0), rr)
    out.alpha_composite(im, (pad, pad))
    return out


def round_chin(im):
    """Gently round the lower chin edge of a masked portrait render so there is no flat neck cut."""
    import numpy as np
    a = np.asarray(im.getchannel("A")).astype(np.float32)
    h, w = a.shape
    cx, cy, rx, ry = w * 0.50, h * 0.76, w * 0.49, h * 0.21
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2)
    mask = np.where(yy < cy, 1.0, np.clip((1.0 - d) * ry / 3.0, 0.0, 1.0))
    im.putalpha(Image.fromarray((a * mask).astype(np.uint8)))
    return im


def draw_x_mark(d, cx, cy, half, color, width):
    """Crisp rounded X mark matching the Whisker Grid board style."""
    for s in ((-1, -1, 1, 1), (-1, 1, 1, -1)):
        d.line([cx + s[0] * half, cy + s[1] * half, cx + s[2] * half, cy + s[3] * half], fill=color, width=width)
    r = width // 2
    for dx in (-half, half):
        for dy in (-half, half):
            d.ellipse([cx + dx - r, cy + dy - r, cx + dx + r, cy + dy + r], fill=color)


def make_grid_board(board_size):
    """Bold 3x3 colorful puzzle grid with crisp corner X marks, readable even at 48dp."""
    board = Image.new("RGBA", (board_size, board_size), (0, 0, 0, 0))
    d = ImageDraw.Draw(board)
    outer_r = max(12, int(board_size * 0.145))
    border_w = max(2, int(board_size * 0.014))
    d.rounded_rectangle(
        [0, 0, board_size - 1, board_size - 1],
        radius=outer_r,
        fill=(255, 250, 242, 255),
        outline=(232, 212, 188, 255),
        width=border_w,
    )
    pad = int(board_size * 0.062)
    gap = max(3, int(board_size * 0.030))
    cell = (board_size - pad * 2 - gap * 2) / 3.0
    tile_r = max(6, int(cell * 0.22))
    # Distinct Cozy Cream region layout: pink top-left, sky right, mint left, gold center, lavender bottom
    grid_cols = [
        [(242, 134, 178), (242, 134, 178), (108, 176, 242)],
        [(108, 206, 152), (252, 202, 86),  (108, 176, 242)],
        [(108, 206, 152), (162, 152, 236), (162, 152, 236)],
    ]
    x_cells = {(0, 0), (0, 2), (2, 0), (2, 2)}
    for r in range(3):
        for c in range(3):
            x0 = int(round(pad + c * (cell + gap)))
            y0 = int(round(pad + r * (cell + gap)))
            x1 = int(round(x0 + cell))
            y1 = int(round(y0 + cell))
            col = grid_cols[r][c]
            d.rounded_rectangle([x0, y0, x1, y1], radius=tile_r, fill=col + (255,))
            # subtle glossy top highlight
            hl_col = tuple(min(255, int(ch + (255 - ch) * 0.25)) for ch in col) + (160,)
            d.rounded_rectangle([x0 + 3, y0 + 2, x1 - 3, y0 + max(5, int(cell * 0.22))], radius=max(3, tile_r // 2), fill=hl_col)
            if (r, c) in x_cells:
                cx = (x0 + x1) // 2 + ( -int(cell * 0.06) if c == 0 else int(cell * 0.06) )
                cy = (y0 + y1) // 2 + ( -int(cell * 0.06) if r == 0 else int(cell * 0.06) )
                half = int(cell * 0.19)
                sw = max(3, int(cell * 0.12))
                draw_x_mark(d, cx, cy + 1, half, (80, 50, 35, 70), sw + 2)
                draw_x_mark(d, cx, cy, half, (255, 255, 255, 245), sw)
    return board


def compose_cat_grid(canvas, board_size, cat, ring, cat_scale=0.73):
    w, h = canvas.size
    board = shadow(make_grid_board(board_size), max(4, board_size // 32), (0, max(3, board_size // 45)), 0.30)
    canvas.alpha_composite(board, ((w - board.width) // 2, (h - board.height) // 2))
    target_cat = int(board_size * cat_scale)
    head = shadow(sticker(fit(cat, target_cat, target_cat), ring), max(4, board_size // 36), (0, max(3, board_size // 42)), 0.36)
    canvas.alpha_composite(head, ((w - head.width) // 2, (h - head.height) // 2 - max(2, board_size // 64)))
    return canvas


def make_icons():
    head_path = os.path.join(STORE, "art", "cat_head.png")
    if os.path.exists(head_path):
        cat = pop(round_chin(Image.open(head_path).convert("RGBA")), sat=1.15, con=1.06)
    else:
        cat = Image.open(os.path.join(CHARS, "cat_icon.png")).convert("RGBA")
    cat = crop_alpha(cat, 2)

    # Play Store icon 512x512 (32-bit PNG, full bleed; Play rounds corners itself)
    icon = compose_cat_grid(icon_background(512), board_size=444, cat=cat, ring=7, cat_scale=0.73)
    icon.convert("RGBA").save(os.path.join(STORE, "icon_512.png"))
    icon.resize((192, 192), Image.LANCZOS).save(os.path.join(ANDROID, "icon_192.png"))

    # Adaptive icon layers (432x432; 66% center safe zone ~285px visible everywhere incl. splash)
    icon_background(432).save(os.path.join(ANDROID, "adaptive_bg_432.png"))
    fg = compose_cat_grid(Image.new("RGBA", (432, 432), (0, 0, 0, 0)), board_size=268, cat=cat, ring=5, cat_scale=0.74)
    fg.save(os.path.join(ANDROID, "adaptive_fg_432.png"))

    mono = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    m = fit(cat, 210, 210).getchannel("A")
    white = Image.new("RGBA", m.size, (255, 255, 255, 255))
    white.putalpha(m)
    mono.alpha_composite(white, ((432 - m.width) // 2, (432 - m.height) // 2))
    mono.save(os.path.join(ANDROID, "adaptive_mono_432.png"))
    print("icons done")


# ================================================================ feature graphic

def make_feature():
    W, H = 1024, 500
    fg = gradient(W, H, (255, 236, 214), (252, 205, 160))
    fg = tiles(fg, step=96, size=60, alpha=45, rot=-8)
    d = ImageDraw.Draw(fg)
    # title block
    text_outline(d, (60, 120), "Whisker", font(112, 700), ORANGE, (255, 255, 255), 8)
    text_outline(d, (60, 230), "Grid", font(112, 700), ORANGE, (255, 255, 255), 8)
    d.text((66, 365), "Find the hidden friends!", font=font(36, 560), fill=INK)
    x = 66
    for label, col in (("100 levels", (143, 209, 158)), ("Daily puzzle", (140, 184, 238)), ("3D friends", (242, 155, 178))):
        f = font(24, 600)
        w = d.textlength(label, font=f)
        d.rounded_rectangle([x, 420, x + w + 32, 460], radius=20, fill=col)
        d.text((x + 16, 440), label, font=f, fill=(255, 255, 255), anchor="lm")
        x += w + 46
    # mini board behind the characters
    bx, by, cs = 610, 70, 70
    board = Image.new("RGBA", (cs * 5 + 24, cs * 5 + 24), (0, 0, 0, 0))
    bd = ImageDraw.Draw(board)
    bd.rounded_rectangle([0, 0, board.width - 1, board.height - 1], radius=30, fill=(255, 250, 243, 235))
    regions = [[0, 0, 1, 1, 1], [0, 2, 2, 1, 3], [4, 2, 2, 3, 3], [4, 4, 5, 5, 3], [4, 5, 5, 5, 3]]
    for r in range(5):
        for c in range(5):
            x0, y0 = 12 + c * cs + 4, 12 + r * cs + 4
            bd.rounded_rectangle([x0, y0, x0 + cs - 8, y0 + cs - 8], radius=14, fill=TILES[regions[r][c]])
    board = board.rotate(-6, resample=Image.BICUBIC, expand=True)
    fg.alpha_composite(shadow(board, 14, (0, 10), 0.25), (bx, by - 30))
    # the four friends (sized & staged so every face is clear beside the grid)
    spots = [("bunny", 738, -8, 280), ("mouse", 855, 118, 265), ("dog", 568, 128, 280), ("cat", 695, 175, 315)]
    for cid, x, y, h in spots:
        im = pop(crop_alpha(Image.open(os.path.join(STORE, "art", f"{cid}_full.png")).convert("RGBA")), sat=1.12, con=1.04)
        im = shadow(fit(im, h, h), 10, (0, 8), 0.3)
        fg.alpha_composite(im, (x, y))
    fg.convert("RGB").save(os.path.join(STORE, "feature_graphic_1024x500.png"))
    print("feature graphic done")


# ================================================================ screenshots

CAPTIONS = {
    "1_board": ("Find the hidden friends", "One per row, column & colour"),
    "2_hint": ("Hints that teach", "Learn the trick, not just the answer"),
    "3_levels": ("100 levels, 5 worlds", "From easy 4×4 to tricky 10×10"),
    "4_win": ("Celebrate every win", "Earn stars, coins & happy dances"),
    "5_friends": ("Collect cute friends", "Cat, dog, bunny & mouse in 3D"),
    "6_daily": ("A new puzzle every day", "Keep your streak glowing"),
    "7_night": ("Pick your cozy theme", "Four themes, day or night"),
}


def make_shots():
    raw = sorted(glob.glob(os.path.join(STORE, "raw_shots", "*.png")))
    for old in glob.glob(os.path.join(STORE, "screenshots", "*.png")):
        if os.path.splitext(os.path.basename(old))[0] not in CAPTIONS:
            os.remove(old)      # a screenshot that is no longer part of the listing
    W, H = 1080, 1920
    for path in raw:
        key = os.path.splitext(os.path.basename(path))[0]
        if key not in CAPTIONS:
            continue
        night = key == "7_night"
        bg = gradient(W, H, (40, 48, 92) if night else (255, 226, 196), (24, 30, 62) if night else (250, 186, 128))
        bg = tiles(bg, step=150, size=90, alpha=30 if night else 45, rot=-8)
        d = ImageDraw.Draw(bg)
        title, sub = CAPTIONS[key]
        text_outline(d, (W // 2, 150), title, font(86, 700), (255, 173, 77) if night else ORANGE, (255, 255, 255) if not night else (28, 34, 64), 6, "mm")
        d.text((W // 2, 245), sub, font=font(46, 520), fill=(240, 236, 230) if night else INK, anchor="mm")
        shot = Image.open(path).convert("RGBA")
        shot = fit(shot, 860, 1560)
        mask = Image.new("L", shot.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, shot.width - 1, shot.height - 1], radius=54, fill=255)
        framed = Image.new("RGBA", (shot.width + 28, shot.height + 28), (0, 0, 0, 0))
        ImageDraw.Draw(framed).rounded_rectangle([0, 0, framed.width - 1, framed.height - 1], radius=66, fill=(40, 30, 28, 255))
        shot.putalpha(mask)
        framed.alpha_composite(shot, (14, 14))
        framed = shadow(framed, 24, (0, 18), 0.4)
        bg.alpha_composite(framed, ((W - framed.width) // 2, 320))
        bg.convert("RGB").save(os.path.join(STORE, "screenshots", f"{key}.png"))
        print("screenshot", key)


make_icons()
make_feature()
if "shots" in sys.argv:
    make_shots()
