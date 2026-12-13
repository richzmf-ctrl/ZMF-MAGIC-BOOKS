"""Procedurally renders the 1024x1024 app icon (midnight library, gold book, stars). Pure Python."""
import math, struct, zlib, random, sys

W = H = 1024
random.seed(7)
px = bytearray(W * H * 3)

def put(x, y, c, a=1.0):
    if 0 <= x < W and 0 <= y < H:
        i = (y * W + x) * 3
        for k in range(3):
            px[i + k] = int(px[i + k] * (1 - a) + c[k] * a)

# Midnight-blue radial gradient
for y in range(H):
    for x in range(W):
        d = math.hypot(x - W * 0.5, y - H * 0.42) / (W * 0.75)
        t = min(1, d)
        c = (int(28 * (1 - t) + 8 * t), int(36 * (1 - t) + 12 * t), int(92 * (1 - t) + 34 * t))
        i = (y * W + x) * 3
        px[i:i + 3] = bytes(c)

# Stars
for _ in range(260):
    x, y = random.randrange(W), random.randrange(int(H * 0.62))
    r = random.choice([1, 1, 1, 2, 2, 3])
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx * dx + dy * dy <= r * r:
                put(x + dx, y + dy, (255, 240, 200), 0.6 + 0.4 * random.random())

GOLD = (214, 175, 72)
BURG = (122, 31, 43)
EMER = (31, 94, 72)

def rect(x0, y0, x1, y1, c, a=1.0):
    for y in range(int(y0), int(y1)):
        for x in range(int(x0), int(x1)):
            put(x, y, c, a)

# Open book: two burgundy pages with gold edges, emerald spine
cx, by = W // 2, 690
for side in (-1, 1):
    for y in range(0, 300):
        lift = 40 * math.sin(math.pi * (y / 300.0)) * 0
        for x in range(0, 330):
            curve = 30 * math.sin(math.pi * x / 330.0)
            yy = by - y - int(curve)
            xx = cx + side * (x + 14)
            put(xx, yy, (245, 232, 205))
        # page lines
    for k in range(9):
        yline = by - 50 - k * 26
        for x in range(40, 300):
            curve = 30 * math.sin(math.pi * x / 330.0)
            put(cx + side * (x + 14), yline - int(curve), (170, 150, 120), 0.55)
    # cover edge
    for x in range(0, 350):
        curve = 30 * math.sin(math.pi * x / 350.0)
        for t in range(18):
            put(cx + side * (x + 4), by - int(curve) + t, BURG)
            put(cx + side * (x + 4), by - int(curve) + 18 + (t // 6), GOLD)
rect(cx - 14, by - 310, cx + 14, by + 30, EMER)
rect(cx - 4, by - 310, cx + 4, by + 30, GOLD)

# Golden crescent + sparkle rising from the book
for y in range(H):
    for x in range(W):
        d1 = math.hypot(x - cx, y - 300)
        d2 = math.hypot(x - cx - 38, y - 280)
        if d1 < 110 and d2 > 96:
            put(x, y, GOLD)
for ang in range(0, 360, 45):
    L = 70 if ang % 90 == 0 else 34
    for r in range(L):
        a = math.radians(ang)
        for w in range(-3, 4):
            put(int(cx + 150 + r * math.cos(a) - w * math.sin(a)), int(205 + r * math.sin(a) + w * math.cos(a)), (255, 236, 170), 0.9)

def png(path):
    raw = b''.join(b'\x00' + bytes(px[y * W * 3:(y + 1) * W * 3]) for y in range(H))
    def chunk(t, d):
        c = struct.pack('>I', len(d)) + t + d
        return c + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')
    open(path, 'wb').write(data)

png(sys.argv[1])
