"""Draws the app icon from the app's own orb: the 1,500-point ice-blue swarm
joined into a mesh, with the glass core inside (Dylan, 2026-12-25: "update the
actual app icon as well so it shows the mesh"). 1024 px on the night sky, no
transparency (App Store Connect refuses an icon with alpha), for the iPhone,
iPad and Watch. Run: python3 scripts/make_icon.py (needs Pillow)"""
import math
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE = 1024
PHONE = 'App/Assets.xcassets/AppIcon.appiconset/icon-1024.png'
WATCH = 'Watch/Assets.xcassets/AppIcon.appiconset/icon-1024.png'
COUNT = 1500
ICE, ICE_GLOW = (205, 232, 255), (84, 160, 240)
# A line's light at the back, how much more at the front, and its width; a
# point's size at the back and how much more at the front (1024 px picture);
# the core's share of the orb's radius. Stronger than in the app, so the mesh
# still shows at home-screen size.
LINE_BACK, LINE_MORE, LINE_WIDTH = 0.18, 0.62, 2.7
DOT_BACK, DOT_MORE = 7, 13
CORE = 0.35
# Everything is drawn this many times larger, then shrunk, for smooth lines.
FINE = 2


def randoms(seed):
    """The app's repeatable random numbers (mulberry32, JarvisKit Mulberry)."""
    mask = 0xFFFFFFFF
    while True:
        seed = (seed + 0x6D2B79F5) & mask
        t = ((seed ^ seed >> 15) * (1 | seed)) & mask
        t = ((t + ((t ^ t >> 7) * (61 | t))) & mask) ^ t
        yield (t ^ t >> 14) / 4294967296


def swarm():
    """The app's points as (x, y, z, size), before any turn (JarvisKit SwarmLayout)."""
    r = randoms(7)
    out = []
    for i in range(COUNT):
        y = 1 - i / (COUNT - 1) * 2
        ring, a = math.sqrt(1 - y * y), i * 2.39996
        if next(r) < 0.42:
            depth = 0.86 + next(r) * 0.16
        else:
            depth = next(r) ** 0.5 * 0.92 + 0.04
        size = 2.1 if next(r) < 0.07 else 0.55 + next(r) * 0.7
        next(r)  # the wobble phase, which a still picture doesn't use
        out.append((math.cos(a) * ring * depth, y * depth, math.sin(a) * ring * depth, size))
    return out


def mesh(points):
    """Each point joined to its two nearest, as in the app."""
    pairs = set()
    for i, p in enumerate(points):
        near = sorted((math.dist(p[:3], q[:3]), j) for j, q in enumerate(points) if j != i)
        pairs.update((min(i, j), max(i, j)) for _, j in near[:2])
    return sorted(pairs)


def turned(points, turn=0.6, tilt=0.45):
    """The swarm turned about its axis and tipped toward the viewer, like OrbView."""
    out = []
    for x0, y0, z0, size in points:
        x, z = x0 * math.cos(turn) + z0 * math.sin(turn), z0 * math.cos(turn) - x0 * math.sin(turn)
        out.append((x, y0 * math.cos(tilt) - z * math.sin(tilt), y0 * math.sin(tilt) + z * math.cos(tilt), size))
    return out


def scaled(colour, k):
    """A colour dimmed to `k` of its light."""
    return tuple(int(v * min(1, k)) for v in colour)


def fade(side, colour, stops):
    """A round fade on black: `stops` are (distance 0-1, light 0-1)."""
    small = Image.new('RGB', (256, 256))
    d = ImageDraw.Draw(small)
    for ring in range(128, 0, -1):
        at = ring / 128
        for (a, ka), (b, kb) in zip(stops, stops[1:]):
            if a <= at <= b:
                d.ellipse([128 - ring, 128 - ring, 128 + ring, 128 + ring], fill=scaled(colour, ka + (kb - ka) * (at - a) / (b - a)))
    return small.resize((side, side), Image.LANCZOS)


def lit(img, light, x, y):
    """Adds a light to the picture, centred on x, y (glowing things add up)."""
    w, h = light.size
    box = (round(x - w / 2), round(y - h / 2))
    box += (box[0] + w, box[1] + h)
    img.paste(ImageChops.add(img.crop(box), light), box)


def half(img, points, pairs, radius, front):
    """The mesh and points behind the core, or the ones in front of it."""
    c, unit = img.width / 2, img.width / 1024
    layer = Image.new('RGB', img.size)
    d = ImageDraw.Draw(layer)
    for i, j in sorted(pairs, key=lambda e: points[e[0]][2] + points[e[1]][2]):
        a, b = points[i], points[j]
        z = (a[2] + b[2]) / 2
        if (z >= 0) == front:
            near = (z + 1) / 2
            d.line([(c + a[0] * radius, c + a[1] * radius), (c + b[0] * radius, c + b[1] * radius)], fill=scaled(ICE_GLOW, LINE_BACK + near * LINE_MORE), width=round(LINE_WIDTH * unit))
    img.paste(ImageChops.add(img, layer))
    for x, y, z, size in points:
        if (z >= 0) == front:
            near = (z + 1) / 2
            side = max(4, round((DOT_BACK + near * DOT_MORE) * size * unit))
            k = min(1, 0.16 + near * 0.8)
            lit(img, fade(side, ICE, [(0, k), (0.22, k * 0.85), (0.45, k * 0.22), (1, 0)]), c + x * radius, c + y * radius)


def core(img, r):
    """The glass core: a lit blue body, a thin bright rim and a highlight."""
    c = img.width / 2
    layer = Image.new('RGBA', img.size, ICE_GLOW + (0,))
    d = ImageDraw.Draw(layer)
    for ring in range(int(r), 0, -1):
        f = ring / r
        d.ellipse([c - ring, c - ring, c + ring, c + ring], fill=tuple(int(a + (b - a) * f) for a, b in zip((190, 222, 252), (58, 122, 196))) + (int(235 - 75 * f),))
    img.paste(Image.alpha_composite(img.convert('RGBA'), layer).convert('RGB'))
    shine = Image.new('RGBA', img.size, (255, 255, 255, 0))
    d = ImageDraw.Draw(shine)
    d.ellipse([c - r, c - r, c + r, c + r], outline=(255, 255, 255, 170), width=max(1, round(r * 0.03)))
    d.ellipse([c - r * 0.55, c - r * 0.74, c + r * 0.25, c - r * 0.3], fill=(255, 255, 255, 110))
    img.paste(Image.alpha_composite(img.convert('RGBA'), shine.filter(ImageFilter.GaussianBlur(r * 0.02))).convert('RGB'))


def draw_orb(img, radius):
    """The whole orb onto an RGB picture: glow, far half, core, near half."""
    c = img.width / 2
    points = swarm()
    pairs = mesh(points)
    points = turned(points)
    lit(img, fade(round(radius * 2.7), ICE_GLOW, [(0, 0.5), (0.5, 0.17), (1, 0)]), c, c)
    half(img, points, pairs, radius, front=False)
    core(img, radius * CORE)
    half(img, points, pairs, radius, front=True)


def sky(side):
    """The app's night gradient, top to bottom."""
    img = Image.new('RGB', (side, side))
    top, bottom = (0x0f, 0x17, 0x26), (0x1d, 0x2a, 0x40)
    draw = ImageDraw.Draw(img)
    for y in range(side):
        draw.line([(0, y), (side, y)], fill=tuple(int(a + (b - a) * y / side) for a, b in zip(top, bottom)))
    return img


def main():
    # The Watch's is smaller, so its round mask doesn't clip the swarm.
    for path, share in ((PHONE, 0.40), (WATCH, 0.34)):
        img = sky(SIZE * FINE)
        draw_orb(img, img.width * share)
        img.resize((SIZE, SIZE), Image.LANCZOS).save(path)


if __name__ == '__main__':
    main()
