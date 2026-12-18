"""Check dumped OLED frames against a pixel-exact model of Top_Student and save them as PNGs.

usage: python3 scripts/render_frames.py <dir with *.hex> <png output dir>
Needs Pillow (pip install pillow).
"""
import glob
import os
import sys

from PIL import Image

SCALE = 6


def mask(n):
    return (1 << n) - 1


def bar_geom(px, py):
    dy = (py - 8) & mask(6)
    top = ((dy * 683) >> 11) & mask(4)
    rem = (dy - 3 * top) & mask(2)
    return (40 <= px <= 55 and 8 <= py <= 54 and rem < 2), (15 - top) & mask(4)


def expected(px, py, sw, vol):
    mode = (sw >> 14) & 3
    if mode == 0:
        return [0x07E0, 0xF800, 0x001F, 0xFFE0, 0x07FF, 0xF81F, 0xFFFF, 0xFD20][(sw >> 1) & 7]
    if mode == 1:
        return None                      # depends on the live microphone sample
    bw = 3 if mode == 3 else (1 if (sw >> 4) & 1 else 0)
    if bw and (px < bw or px >= 96 - bw or py < bw or py >= 64 - bw):
        return 0xFFFF
    inside, idx = bar_geom(px, py)
    if inside:
        if idx < vol:
            return 0x07E0 if idx <= 4 else (0xFFE0 if idx <= 10 else 0xF800)
        return 0x1082
    return 0x0000


def rgb888(c):
    return ((c >> 11) * 255 // 31, ((c >> 5) & 63) * 255 // 63, (c & 31) * 255 // 31)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    os.makedirs(dst, exist_ok=True)
    bad_total = 0
    for path in sorted(glob.glob(os.path.join(src, "*.hex"))):
        lines = open(path).read().split("\n")
        hdr = dict(kv.split("=") for kv in lines[0][2:].split())
        pix = [int(x, 16) for x in lines[1:6145]]
        sw, vol = int(hdr["sw"], 16), int(hdr["vol"])
        bad = []
        for i, c in enumerate(pix):
            if i == 6143:
                continue                 # the course driver never sends the last pixel
            e = expected(i % 96, i // 96, sw, vol)
            if e is not None and e != c:
                bad.append((i % 96, i // 96))
        bad_total += len(bad)
        img = Image.new("RGB", (96, 64))
        img.putdata([rgb888(c) for c in pix])
        name = os.path.splitext(os.path.basename(path))[0] + ".png"
        img.resize((96 * SCALE, 64 * SCALE), Image.NEAREST).save(os.path.join(dst, name))
        print(f"{name:32s} sw={hdr['sw']} vol={vol:2d} mismatches={len(bad)}")
    print("FRAMES OK" if bad_total == 0 else f"FRAME MISMATCHES: {bad_total}")


if __name__ == "__main__":
    main()
