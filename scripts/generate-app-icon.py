#!/usr/bin/env python3
"""Generate the Overstint app icon (design AB1 "gauge + wrench" with depth).

Draws a gauge arc (track + fill) with a wrench inside, on a diagonal blue gradient,
with soft lights and shadows, in three variants for the iOS 18 app icon set:

- AppIcon-Light.png  RGB, opaque, full-bleed square
- AppIcon-Dark.png   RGBA, transparent background
- AppIcon-Tinted.png 8-bit grayscale, opaque

The PNGs are committed to Resources/Assets.xcassets/AppIcon.appiconset; CI never runs
this script. Output pixels depend on the Pillow version (they were made with Pillow
13.0.0), so re-run it only when the design changes:

    python scripts/generate-app-icon.py              # writes into the app icon set
    python scripts/generate-app-icon.py --out DIR    # writes somewhere else
    python scripts/generate-app-icon.py --preview    # also writes build/icon-preview/app-icon-preview.png

Rendering is deterministic: no randomness, no timestamps, no network.
"""

import argparse
import math
import pathlib
import sys

try:
    from PIL import Image, ImageChops, ImageDraw, ImageFilter
except ImportError:
    print("error: Pillow is required (pip install Pillow)", file=sys.stderr)
    sys.exit(2)

SIZE = 1024
SUPERSAMPLE = 4
N = SIZE * SUPERSAMPLE

BG_GRADIENT = ("#3D9DFF", "#0A84FF", "#0060D6")
GAUGE_CENTER = (512, 530)
GAUGE_RADIUS = 330
GAUGE_STROKE = 96
TRACK_ARC = (135, 405)
FILL_ARC = (135, 330)
WRENCH = dict(a=(390, 660), b=(610, 420), width=84, head=112, ring=62, hole=26, jaw=80, depth=140)

# tune these if the depth looks too strong on device
LIGHT_HIGHLIGHT = (330, 230, 620, (255, 255, 255, 255), 70)
LIGHT_BOTTOM = (512, 1000, 700, (0, 40, 120, 255), 90)
LIGHT_TRACK_SHADOW = (6, 10, (0, 30, 90, 255), .25)
LIGHT_FG_SHADOW = (22, 26, (0, 25, 80, 255), .45)
LIGHT_FG_GRADIENT = ((255, 255, 255, 255), (214, 232, 255, 255))
DARK_FG_SHADOW = (20, 24, (0, 0, 0, 255), .55)
DARK_RING_GRADIENT = ((110, 182, 255, 255), (48, 140, 245, 255))
DARK_WRENCH_GRADIENT = ((250, 250, 252, 255), (214, 220, 232, 255))
TINTED_FG_SHADOW = (18, 22, (0, 0, 0, 255), .6)
TINTED_FG_GRADIENT = ((255, 255, 255, 255), (205, 205, 205, 255))

FILENAMES = {"light": "AppIcon-Light.png", "dark": "AppIcon-Dark.png", "tinted": "AppIcon-Tinted.png"}


def hexc(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def white(alpha=1.0):
    return (255, 255, 255, int(255 * alpha))


def colors(kind):
    return dict(
        track={"light": white(.30), "dark": white(.18), "tinted": hexc("#4D4D4D")}[kind],
        fill={"light": white(), "dark": hexc("#409CFF"), "tinted": white()}[kind],
        fg={"light": white(), "dark": hexc("#F2F2F7"), "tinted": hexc("#E6E6E6")}[kind])


def s(v):
    return int(v * SUPERSAMPLE)


def layer():
    return Image.new("RGBA", (N, N), (0, 0, 0, 0))


def over(base, lay):
    return Image.alpha_composite(base, lay)


def diagonal_gradient(c1, cm, c2):
    g = Image.new("RGBA", (N, N))
    a, m, b = hexc(c1), hexc(cm), hexc(c2)
    line = Image.new("RGBA", (2 * N, 1))
    for i in range(2 * N):
        t = i / (2 * N - 1)
        if t < .5:
            u = t * 2; p, q = a, m
        else:
            u = (t - .5) * 2; p, q = m, b
        line.putpixel((i, 0), tuple(int(p[k] + (q[k] - p[k]) * u) for k in range(4)))
    # diagonal: value depends on x + y
    for y in range(0, N, 1):
        g.paste(line.crop((y, 0, y + N, 1)), (0, y))
    return g


def background(kind):
    if kind == "light":
        return diagonal_gradient(*BG_GRADIENT)
    if kind == "dark":
        return Image.new("RGBA", (N, N), (0, 0, 0, 0))
    return Image.new("RGBA", (N, N), (0, 0, 0, 255))


def arc(lay, cx, cy, r, w, a0, a1, col):
    d = ImageDraw.Draw(lay)
    box = [s(cx - r - w / 2), s(cy - r - w / 2), s(cx + r + w / 2), s(cy + r + w / 2)]
    d.arc(box, a0, a1, fill=col, width=s(w))
    for a in (a0, a1):  # round caps
        x = cx + r * math.cos(math.radians(a)); y = cy + r * math.sin(math.radians(a))
        d.ellipse([s(x - w / 2), s(y - w / 2), s(x + w / 2), s(y + w / 2)], fill=col)


def wrench_mask(a, b, width, head, ring, hole, jaw, depth):
    m = Image.new("L", (N, N), 0); d = ImageDraw.Draw(m)
    ang = math.atan2(b[1] - a[1], b[0] - a[0])
    d.line([(s(a[0]), s(a[1])), (s(b[0]), s(b[1]))], fill=255, width=s(width))
    d.ellipse([s(b[0] - head), s(b[1] - head), s(b[0] + head), s(b[1] + head)], fill=255)
    d.ellipse([s(a[0] - ring), s(a[1] - ring), s(a[0] + ring), s(a[1] + ring)], fill=255)
    d.ellipse([s(a[0] - hole), s(a[1] - hole), s(a[0] + hole), s(a[1] + hole)], fill=0)
    ux, uy = math.cos(ang), math.sin(ang); vx, vy = -uy, ux; h = jaw / 2
    tip = (b[0] + ux * head, b[1] + uy * head); bot = (b[0] + ux * (head - depth), b[1] + uy * (head - depth))
    poly = [(tip[0] + vx * h + ux * 20, tip[1] + vy * h + uy * 20), (tip[0] - vx * h + ux * 20, tip[1] - vy * h + uy * 20),
            (bot[0] - vx * h, bot[1] - vy * h), (bot[0] + vx * h, bot[1] + vy * h)]
    d.polygon([(s(x), s(y)) for x, y in poly], fill=0)
    d.ellipse([s(bot[0] - h), s(bot[1] - h), s(bot[0] + h), s(bot[1] + h)], fill=0)
    return m


def vgrad(top, bottom):
    g = Image.new("RGBA", (1, 256))
    for y in range(256):
        u = y / 255; g.putpixel((0, y), tuple(int(top[k] + (bottom[k] - top[k]) * u) for k in range(4)))
    return g.resize((N, N))


def shade(fg, top, bottom):
    """Give white elements a light top-to-bottom gradient (keeps alpha)."""
    g = vgrad(top, bottom); g.putalpha(fg.getchannel("A")); return g


def shadow(fg, dy, blur, col, opacity):
    a = fg.getchannel("A").point(lambda v: int(v * opacity))
    sh = Image.new("RGBA", (N, N), col); sh.putalpha(a)
    sh = sh.filter(ImageFilter.GaussianBlur(s(blur)))
    out = layer(); out.paste(sh, (0, s(dy))); return out


def radial(cx, cy, r, col, maxa):
    m = Image.new("L", (256, 256), 0); d = ImageDraw.Draw(m)
    for i in range(128, 0, -1):
        d.ellipse([128 - i, 128 - i, 128 + i, 128 + i], fill=int(maxa * (1 - i / 128) ** 1.6))
    m = m.resize((s(2 * r), s(2 * r)))
    lay = Image.new("RGBA", (s(2 * r), s(2 * r)), col); lay.putalpha(m)
    out = layer(); out.paste(lay, (s(cx - r), s(cy - r))); return out


def gauge_arc(lay, arc_range, col):
    arc(lay, GAUGE_CENTER[0], GAUGE_CENTER[1], GAUGE_RADIUS, GAUGE_STROKE, arc_range[0], arc_range[1], col)


def foreground_layers(kind):
    """Return (track layer, foreground layer)."""
    c = colors(kind)
    t = layer(); gauge_arc(t, TRACK_ARC, c["track"])
    f = layer(); gauge_arc(f, FILL_ARC, c["fill"])
    m = wrench_mask(**WRENCH)
    w = Image.new("RGBA", (N, N), c["fg"]); w.putalpha(m)
    return t, Image.alpha_composite(f, w)


def render(kind):
    """Render one variant at SUPERSAMPLE x SIZE, RGBA."""
    img = background(kind)
    track, fg = foreground_layers(kind)
    if kind == "light":
        img = over(img, radial(*LIGHT_HIGHLIGHT))
        img = over(img, radial(*LIGHT_BOTTOM))
        img = over(img, shadow(track, *LIGHT_TRACK_SHADOW))
        img = over(img, track)
        img = over(img, shadow(fg, *LIGHT_FG_SHADOW))
        fg = shade(fg, *LIGHT_FG_GRADIENT)
    elif kind == "dark":
        img = over(img, track)
        img = over(img, shadow(fg, *DARK_FG_SHADOW))
        f = layer(); gauge_arc(f, FILL_ARC, (255, 255, 255, 255))
        ring = shade(f, *DARK_RING_GRADIENT)
        m = wrench_mask(**WRENCH)
        w = vgrad(*DARK_WRENCH_GRADIENT); w.putalpha(m)
        fg = Image.alpha_composite(ring, w)
    else:  # tinted: depth only through luminance, no colour
        img = over(img, track)
        img = over(img, shadow(fg, *TINTED_FG_SHADOW))
        fg = shade(fg, *TINTED_FG_GRADIENT)
    return over(img, fg)


def icon(kind):
    return render(kind).resize((SIZE, SIZE), Image.LANCZOS)


def to_output(kind, im):
    if kind == "light":
        return im.convert("RGB")
    if kind == "dark":
        return im
    r, g, b, a = im.split()
    if ImageChops.difference(r, g).getbbox() is not None or ImageChops.difference(g, b).getbbox() is not None:
        raise SystemExit("error: tinted render is not grayscale")
    if a.getextrema() != (255, 255):
        raise SystemExit("error: tinted render is not fully opaque")
    return im.convert("L")


# ---------- preview only (never applied to the outputs) ----------
def mask(img, size):
    im = img.resize((size, size), Image.LANCZOS)
    m = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=int(size * 4 * .225), fill=255)
    m = m.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0)); out.paste(im, (0, 0), ImageChops.multiply(m, im.getchannel("A")))
    return out


def present(kind, im):
    """Simulate how iOS shows each variant."""
    if kind == "dark":
        base = Image.new("RGBA", im.size, hexc("#1C1C1E")); return Image.alpha_composite(base, im)
    if kind == "tinted":
        g = im.convert("L"); tint = hexc("#FFB340")
        return Image.merge("RGBA", [g.point(lambda v, k=k: v * tint[k] // 255) for k in range(3)] + [Image.new("L", im.size, 255)])
    return im


def write_preview(icons, path):
    cell, pad = 300, 30
    panels = {"light": (233, 238, 245), "dark": (0, 0, 0), "tinted": (16, 16, 16)}
    sheet = Image.new("RGB", (pad + 3 * (cell + pad) + 2 * cell + pad, cell + 2 * pad), (245, 245, 247))
    d = ImageDraw.Draw(sheet)
    for ki, kind in enumerate(("light", "dark", "tinted")):
        x0 = pad + ki * (cell + pad)
        d.rectangle([x0, pad, x0 + cell, pad + cell], fill=panels[kind])
        shown = mask(present(kind, icons[kind]), 240); sheet.paste(shown, (x0 + 30, pad + 30), shown)
    xs = pad + 3 * (cell + pad)
    d.rectangle([xs, pad, xs + 2 * cell, pad + cell], fill=(120, 140, 170))
    x = xs + 20
    for size in (180, 120, 60, 40):  # home screen sizes
        sm = mask(icons["light"], size); sheet.paste(sm, (x, pad + (cell - size) // 2), sm); x += size + 20
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path, "PNG", optimize=True)
    return sheet


def main():
    repo = pathlib.Path(__file__).resolve().parent.parent
    ap = argparse.ArgumentParser(description="Generate the Overstint app icon PNGs.")
    ap.add_argument("--out", type=pathlib.Path, default=repo / "Resources/Assets.xcassets/AppIcon.appiconset")
    ap.add_argument("--preview", action="store_true", help="also write build/icon-preview/app-icon-preview.png")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    icons = {}
    for kind in ("light", "dark", "tinted"):
        icons[kind] = icon(kind)
        out = to_output(kind, icons[kind])
        path = args.out / FILENAMES[kind]
        out.save(path, "PNG", optimize=True)
        print(f"{path} {out.mode} {out.size[0]}x{out.size[1]}")
    if args.preview:
        path = repo / "build/icon-preview/app-icon-preview.png"
        sheet = write_preview(icons, path)
        print(f"{path} {sheet.mode} {sheet.size[0]}x{sheet.size[1]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
