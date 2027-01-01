"""Create tileable menu materials and crop replaceable dossier portraits."""
import argparse
import random
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/ui/menu_prototype"


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)


def save_png(path, width, height, rgb):
    rows = b"".join(b"\0" + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                     chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def read_rgb(path):
    data = path.read_bytes()
    w, h, depth, colour, _, _, interlace = struct.unpack(">IIBBBBB", data[16:29])
    if depth != 8 or colour not in (2, 6) or interlace:
        raise ValueError("Expected non-interlaced 8-bit RGB/RGBA PNG")
    channels = 3 if colour == 2 else 4
    compressed, offset = bytearray(), 8
    while offset < len(data):
        length = struct.unpack(">I", data[offset:offset + 4])[0]
        if data[offset + 4:offset + 8] == b"IDAT":
            compressed.extend(data[offset + 8:offset + 8 + length])
        offset += length + 12
    raw, stride = zlib.decompress(compressed), w * channels
    pixels = bytearray(stride * h)
    for y in range(h):
        filt = raw[y * (stride + 1)]
        for x in range(stride):
            i = y * stride + x
            a = pixels[i - channels] if x >= channels else 0
            b = pixels[i - stride] if y else 0
            c = pixels[i - stride - channels] if y and x >= channels else 0
            p = a + b - c
            pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
            predict = (0, a, b, (a + b) // 2, a if pa <= pb and pa <= pc else b if pb <= pc else c)[filt]
            pixels[i] = (raw[y * (stride + 1) + x + 1] + predict) & 255
    return w, h, channels, pixels


def material(name, base, seed, weave=0):
    rng = random.Random(seed)
    size = 384
    grids = [(n, [[rng.uniform(-1, 1) for _ in range(n)] for _ in range(n)]) for n in (4, 12, 48)]

    def noise(x, y, n, grid):
        u, v = x * n / size, y * n / size
        ix, iy = int(u), int(v)
        fx, fy = u - ix, v - iy
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        a = grid[iy % n][ix % n] * (1 - fx) + grid[iy % n][(ix + 1) % n] * fx
        b = grid[(iy + 1) % n][ix % n] * (1 - fx) + grid[(iy + 1) % n][(ix + 1) % n] * fx
        return a * (1 - fy) + b * fy

    rgb = bytearray()
    for y in range(size):
        for x in range(size):
            v = 9 * noise(x, y, *grids[0]) + 6 * noise(x, y, *grids[1])
            v += 3 * noise(x, y, *grids[2]) + rng.uniform(-4, 4)
            if weave:
                v += weave * (1 if (x + y) % 4 < 2 else -1)
            rgb.extend(max(0, min(255, round(c + v))) for c in base)
    # Fine wear runs across the weave rather than looking like large clouds.
    for _ in range(95 if name == "desk" else 40):
        x, y = rng.randrange(size), rng.randrange(size)
        length = rng.randrange(4, 46)
        slope = rng.uniform(-0.12, 0.12)
        strength = rng.choice((-9, 8, 12, 16))
        for step in range(length):
            xx, yy = (x + step) % size, (y + round(step * slope)) % size
            fade = min(1.0, step / 4, (length - step) / 4)
            at = (yy * size + xx) * 3
            for channel in range(3):
                rgb[at + channel] = max(0, min(255, round(rgb[at + channel] + strength * fade)))
    save_png(OUT / (name + ".png"), size, size, rgb)


def portraits(path):
    w, h, channels, pixels = read_rgb(path)
    # Crop only the photographs, not the surrounding reference UI.
    for name, rect in (("warden", (89, 935, 245, 1144)), ("liquidator", (658, 935, 801, 1144))):
        x0, y0, x1, y1 = rect
        x0, x1 = round(x0 * w / 1182), round(x1 * w / 1182)
        y0, y1 = round(y0 * h / 1330), round(y1 * h / 1330)
        rgb = bytearray()
        for y in range(y0, y1):
            for x in range(x0, x1):
                i = (y * w + x) * channels
                rgb.extend(pixels[i:i + 3])
        save_png(OUT / ("portrait_" + name + ".png"), x1 - x0, y1 - y0, rgb)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference", type=Path)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    for name, colour, seed, weave in (
        ("desk", (52, 64, 47), 21, 1),
        ("paper", (190, 166, 128), 37, 0),
        ("cover_warden", (103, 84, 57), 42, 2),
        ("cover_liquidator", (84, 44, 42), 63, 2),
        ("metal", (82, 84, 73), 91, 0),
    ):
        material(name, colour, seed, weave)
    if args.reference:
        portraits(args.reference)
