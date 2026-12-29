"""Makes the land of the Earth (data/earth/) from open data. Only needed to change
it: the results are in git. Plain Python 3, no extra packages, a minute or so.

    python tools/import_earth.py FOLDER

FOLDER must hold (all public domain):
    etopo60s.tif                 ETOPO 2022, 60 arc-seconds, ice surface (NOAA, CC0):
        https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/60s/60s_surface_elev_gtif/ETOPO_2022_v1_60s_N90W180_surface.tif
    NE2_50M_SR_W.tif             Natural Earth II, the land cover without people:
        https://naciscdn.org/naturalearth/50m/raster/NE2_50M_SR_W.zip
    ne_10m_land.geojson, ne_10m_minor_islands.geojson, ne_10m_lakes.geojson,
    ne_10m_rivers_lake_centerlines.geojson, ne_10m_geography_regions_polys.geojson:
        https://github.com/nvkelso/natural-earth-vector (folder geojson)

It writes (rows from north to south, columns from 180 degrees west to east):
    heights.bin   metres, 16 bits a pixel: the difference to the pixel on its left (in the
                  first column: above it), low bytes of all pixels first, then the high bytes; deflated
    kinds.bin     the kind of terrain, one byte a pixel (WorldMap.Terrain), deflated
    picture.png   the land and sea as they are painted. tools/pack_earth.gd makes picture.bin from it
    lines.json    rivers and mountain ranges
"""
import array, bisect, itertools, json, math, multiprocessing, os, struct, sys, time, zlib

# These must fit the entry "earth" in data/maps.json.
WIDE, HIGH = 8000, 3112      # pixels
KM = 5.0                     # km per pixel, everywhere (the north is stretched)
NORTH = 83.9                 # latitude of the upper edge
PER_DEGREE = WIDE / 360.0    # pixels
SEA, SHALLOW, BEACH, PLAINS, FOREST, HILLS, MOUNTAINS, PEAKS, DESERT, JUNGLE, TUNDRA, ICE = range(12)
SUB = 4                      # lines per pixel row when the coast is drawn
BAND = 104                   # rows that one process does at a time


def latitude(row):
    return NORTH - (row + 0.5) / PER_DEGREE


# ---------------------------------------------------------------- heights

class Tiff:
    def __init__(self, path):
        self.f = open(path, 'rb')
        head = self.f.read(8)
        self.f.seek(struct.unpack('<I', head[4:])[0])
        self.tags = {}
        for _ in range(struct.unpack('<H', self.f.read(2))[0]):
            tag, kind, count, value = struct.unpack('<HHII', self.f.read(12))
            self.tags[tag] = (count, value)
        self.wide, self.high = self.tags[256][1], self.tags[257][1]

    def longs(self, tag):
        count, value = self.tags[tag]
        self.f.seek(value)
        return struct.unpack('<%dI' % count, self.f.read(4 * count))


class Heights(Tiff):
    """ETOPO: tiles of 256 x 256 floats, deflated, with TIFF's "floating point predictor"."""

    def __init__(self, path):
        super().__init__(path)
        self.at, self.long = self.longs(324), self.longs(325)
        self.across = (self.wide + 255) // 256

    def rows_of_tiles(self, j):
        """256 rows of the picture, each an array of floats."""
        parts = [[] for _ in range(256)]
        for i in range(self.across):
            k = j * self.across + i
            self.f.seek(self.at[k])
            raw = zlib.decompress(self.f.read(self.long[k]))
            for r in range(256):
                line = bytes(v & 255 for v in itertools.accumulate(raw[r * 1024:r * 1024 + 1024]))
                mixed = bytearray(1024)
                for b in range(4):  # the highest bytes of all numbers come first
                    mixed[3 - b::4] = line[b * 256:b * 256 + 256]
                parts[r].append(bytes(mixed))
        out = []
        for p in parts:
            a = array.array('f')
            a.frombytes(b''.join(p))
            out.append(a[:self.wide])
        return out


def shrink_heights(job):
    """The average height of each pixel of rows first..last."""
    path, first, last = job
    tiff = Heights(path)
    scale = tiff.wide / WIDE
    top = (90.0 - NORTH) * tiff.wide / 360.0
    edges = [round(i * scale) for i in range(WIDE + 1)]
    tiles, out = {}, array.array('h')
    for row in range(first, last):
        a, b = round(top + row * scale), round(top + (row + 1) * scale)
        sums = [0.0] * WIDE
        for y in range(a, b):
            j = y // 256
            if j not in tiles:
                tiles = {k: v for k, v in tiles.items() if k == j - 1}
                tiles[j] = tiff.rows_of_tiles(j)
            run = [0.0] + list(itertools.accumulate(tiles[j][y % 256]))
            ends = [run[e] for e in edges]
            sums = [s + q - p for s, p, q in zip(sums, ends, ends[1:])]
        out.extend([max(-9000, min(9000, round(s / ((b - a) * (q - p))))) for s, p, q in zip(sums, edges, edges[1:])])
    return first, out.tobytes()


# ---------------------------------------------------------------- coasts

def rings(shape):
    if shape is None:
        return []
    return shape['coordinates'] if shape['type'] == 'Polygon' else [r for p in shape['coordinates'] for r in p]


def load_shapes(folder, name, keep=lambda p: True):
    data = json.load(open(os.path.join(folder, name), encoding='utf8'))
    return [f for f in data['features'] if keep(f['properties'])]


def lines_of(shapes):
    """Where each fine line (SUB per pixel row) crosses the outlines: line -> x of the crossings."""
    out = {}
    for f in shapes:
        for ring in rings(f['geometry']):
            for p, q in zip(ring, ring[1:]):
                y0, y1 = (NORTH - p[1]) * PER_DEGREE * SUB - 0.5, (NORTH - q[1]) * PER_DEGREE * SUB - 0.5
                if y0 == y1:
                    continue
                x0, x1 = p[0], q[0]
                if y0 > y1:
                    y0, y1, x0, x1 = y1, y0, x1, x0
                for r in range(max(0, math.ceil(y0)), min(HIGH * SUB - 1, math.ceil(y1) - 1) + 1):
                    out.setdefault(r, []).append((x0 + (x1 - x0) * (r - y0) / (y1 - y0) + 180.0) * PER_DEGREE)
    return out


def cover(rows, lines, sign):
    """Adds to each pixel how much of it lies inside (0 to 1)."""
    for r, xs in lines.items():
        row = rows[r // SUB]
        xs.sort()
        for a, b in zip(xs[::2], xs[1::2]):
            a, b = max(0.0, a), min(float(WIDE), b)
            if b <= a:
                continue
            i, j = int(a), min(int(b), WIDE - 1)
            if i == j:
                row[i] += sign * (b - a) / SUB
                continue
            row[i] += sign * (i + 1 - a) / SUB
            for k in range(i + 1, j):
                row[k] += sign / SUB
            row[j] += sign * (b - j) / SUB


def coast(folder):
    land = lines_of(load_shapes(folder, 'ne_10m_land.geojson'))
    islands = lines_of(load_shapes(folder, 'ne_10m_minor_islands.geojson'))
    lakes = lines_of(load_shapes(folder, 'ne_10m_lakes.geojson', lambda p: p['scalerank'] <= 4))
    rows = [array.array('f', bytes(4 * WIDE)) for _ in range(HIGH)]
    cover(rows, land, 1.0)
    cover(rows, islands, 1.0)
    cover(rows, lakes, -1.0)
    return rows


# ---------------------------------------------------------------- terrain and colours

def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def paint(job):
    """Kinds of terrain and colours of rows first..last."""
    folder, first, last, heights, covers = job
    tiff = Tiff(os.path.join(folder, 'NE2_50M_SR_W.tif'))
    begin = tiff.longs(273)[0]
    step = tiff.wide / WIDE
    top = (90.0 - NORTH) * tiff.wide / 360.0
    columns = [3 * min(tiff.wide - 1, int((i + 0.5) * step)) for i in range(WIDE)]
    kinds, colours, metres = bytearray(), bytearray(), array.array('h')
    for row in range(first, last):
        tiff.f.seek(begin + int(top + (row + 0.5) * step) * tiff.wide * 3)
        line = tiff.f.read(tiff.wide * 3)
        lat = abs(latitude(row))
        # Two rows and columns around this one: how rough the ground is.
        near = [heights[max(0, min(len(heights) - 1, row - first + 2 + d))] for d in (-2, -1, 0, 1, 2)]
        farms = 6.0 * smooth(12.0, 20.0, lat) * smooth(61.0, 53.0, lat)
        middle, above, below = near[2], near[1], near[3]
        covered = covers[row - first]
        last_land = (200, 210, 170)
        for x in range(WIDE):
            m, share = middle[x], covered[x]
            if share < 0.5:
                # Water: never above the sea, and shallow beside the coast.
                m = min(m, -3)
                if share > 0.02:
                    m = max(m, -30)
                h = 0.3 + m / 12000.0 * (3.0 if m > -200 else 1.0) - (0.033 if m <= -200 else 0.0)
                c = mix((14, 34, 56), (40, 90, 122), min(1.0, max(0.0, (h - 0.08) / 0.22)))
                if m > -200:
                    c = mix(c, (96, 146, 154), 0.45 * (1.0 + m / 200.0))
                kinds.append(SHALLOW if m > -200 else SEA)
                metres.append(m)
                colours += bytes((int(c[0]), int(c[1]), int(c[2])))
                continue
            m = max(m, 2)  # (parts of the Netherlands lie lower than the sea)
            i = columns[x]
            r, g, b = line[i], line[i + 1], line[i + 2]
            if b > g and g > r + 8 and b > r + 25:
                r, g, b = last_land  # the source has water here: go on with the land beside it
            else:
                last_land = (r, g, b)
            west, east = middle[x - 1], middle[x + 1 - WIDE]
            green, warm = g - r, r - b
            around = [n[(x + d) % WIDE] for n in near for d in (-2, 0, 2)]
            rough = max(around) - max(min(around), 0)
            # (Where people live and farm, less of it is still forest.)
            wood = smooth(13.0 + farms, 31.0 + farms, green)
            dry = 0.0 if lat > 55 else max(smooth(-6.0, -14.0, green) if warm > 8 else 0.0,
                    smooth(38.0, 30.0, warm) * smooth(3.0, -2.0, green) if warm > 8 else 0.0)
            if lat > 36 and 170 * PER_DEGREE < x < 215 * PER_DEGREE:
                dry *= 0.3  # southern Europe and Asia Minor: dry, but no desert
            cold = max(smooth(54.0, 66.0, lat) * smooth(20.0, 4.0, green), smooth(3000.0, 4200.0, m) * smooth(24.0, 12.0, warm))
            icy = smooth(1.0, 9.0, b - r) * smooth(14.0, 9.0, green) * smooth(190.0, 215.0, r)
            # The kind of terrain: how rough first, then what grows.
            if icy > 0.6 and (lat > 58 or m > 2500):
                kind = ICE
            elif rough > 1500 and m > 2300:
                kind = PEAKS
            elif rough > 750 and m > 500:
                kind = MOUNTAINS
            elif rough > 330 and m > 150:
                kind = HILLS
            elif wood > 0.5:
                kind = JUNGLE if lat < 16 else FOREST
            elif cold > 0.5:
                kind = TUNDRA
            elif dry > 0.5:
                kind = DESERT
            elif share < 0.95 and m < 12:
                kind = BEACH
            else:
                kind = PLAINS
            kinds.append(kind)
            metres.append(m)
            # The colour goes over smoothly from one to the next.
            c = mix((150, 176, 98), (186, 186, 112), smooth(9.0, -4.0, green))
            c = mix(c, (44, 96, 48) if lat < 16 else (52, 92, 52), wood * 0.95)
            c = mix(c, (214, 190, 136), dry)
            c = mix(c, (150, 150, 128), cold * (1.0 - icy))
            c = mix(c, (r * 0.9, g * 0.9, b * 0.9), 0.25)
            high = smooth(400.0, 1500.0, rough) * 0.55
            c = mix(c, (138, 122, 102), high)
            c = mix(c, (236, 240, 246), max(icy, smooth(3600.0, 5200.0, m) * smooth(300.0, 1200.0, rough)))
            # Light from the top left, stronger where the land is flat, or it would show nothing.
            slope = (east - west) + (below[x] - above[x])
            light = 1.0 + 0.42 * math.tanh(slope / (170.0 + 0.22 * rough))
            colours += bytes((min(255, int(c[0] * light)), min(255, int(c[1] * light)), min(255, int(c[2] * light))))
    return first, bytes(kinds), bytes(colours), metres.tobytes()


# ---------------------------------------------------------------- rivers and ranges

def lines(folder):
    def place(p):
        return [round((p[0] + 180.0) * PER_DEGREE * KM, 1), round((NORTH - p[1]) * PER_DEGREE * KM, 1)]
    out = {'rivers': [], 'ranges': []}
    for f in load_shapes(folder, 'ne_10m_rivers_lake_centerlines.geojson', lambda p: p['scalerank'] <= 7 and 'Lake' not in p['featurecla']):
        if f['geometry'] is None:
            continue
        parts = [f['geometry']['coordinates']] if f['geometry']['type'] == 'LineString' else f['geometry']['coordinates']
        for part in parts:
            points = [place(p) for p in part]
            thin = [points[0]]
            for p in points[1:-1]:  # a point every 8 km is plenty
                if math.dist(p, thin[-1]) >= 8.0:
                    thin.append(p)
            thin.append(points[-1])
            if len(thin) >= 2 and all(0 < p[1] < HIGH * KM for p in thin):
                out['rivers'].append({'name': f['properties']['name'] or '', 'rank': f['properties']['scalerank'], 'points': thin})
    for f in load_shapes(folder, 'ne_10m_geography_regions_polys.geojson', lambda p: p['FEATURECLA'] == 'Range/mtn' and p['SCALERANK'] <= 5):
        ring = max(rings(f['geometry']), key=len)
        points = [place(p) for p in ring]
        # Its length: the two points of the outline furthest apart, a third in from each end.
        a = max(points, key=lambda p: math.dist(p, points[0]))
        b = max(points, key=lambda p: math.dist(p, a))
        if a[0] > b[0]:
            a, b = b, a
        n = len(points)
        mid = [sum(p[0] for p in points) / n, sum(p[1] for p in points) / n]
        way = [(b[0] - a[0]) / 6.0, (b[1] - a[1]) / 6.0]
        name = f['properties']['NAME_EN'] or f['properties']['NAME']
        out['ranges'].append({'name': name.title() if name.isupper() else name, 'rank': f['properties']['SCALERANK'],
                              'points': [[round(mid[0] - way[0]), round(mid[1] - way[1])], [round(mid[0]), round(mid[1])], [round(mid[0] + way[0]), round(mid[1] + way[1])]],
                              'width': round(min(300.0, math.dist(a, b) / 6.0))})
    return out


# ---------------------------------------------------------------- all of it

def rounded(m):
    """As exact as the map can show: 1 m near the coast, 20 m in the mountains."""
    step = 1 if 0 < m < 60 else 4 if 0 < m < 400 else 10 if 0 < m < 1500 else 20 if m > 0 else 5 if m > -200 else 50
    return max(1, round(m / step) * step) if m > 0 else min(-1, round(m / step) * step)


def pack_heights(raw):
    table = {m: rounded(m) & 65535 for m in range(-9000, 9001)}
    a = array.array('h')
    a.frombytes(raw)
    a = array.array('H', [table[m] for m in a])
    out = array.array('H')
    above = 0
    for r in range(HIGH):
        row = a[r * WIDE:(r + 1) * WIDE]
        out.append((row[0] - above) & 65535)
        out.extend([(q - p) & 65535 for p, q in zip(row, row[1:])])
        above = row[0]
    b = out.tobytes()
    return zlib.compress(b[::2] + b[1::2], 6)


def main():
    folder = sys.argv[1]
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data', 'earth')
    os.makedirs(here, exist_ok=True)
    began = time.time()

    def say(what):
        print('%5.1f s  %s' % (time.time() - began, what), flush=True)
    bands = [(a, min(HIGH, a + BAND)) for a in range(0, HIGH, BAND)]
    with multiprocessing.Pool(max(1, min(16, os.cpu_count() - 4))) as pool:
        waiting = pool.map_async(shrink_heights, [(os.path.join(folder, 'etopo60s.tif'), a, b) for a, b in bands], 1)
        more = pool.apply_async(lines, (folder,))
        covers = coast(folder)
        say('coasts')
        rough = b''.join(part for _, part in sorted(waiting.get()))
        say('heights')
        rows = []
        for r in range(HIGH):
            a = array.array('h')
            a.frombytes(rough[r * WIDE * 2:(r + 1) * WIDE * 2])
            rows.append(a)

        def around(a, b):
            return [rows[max(0, min(HIGH - 1, r))] for r in range(a - 2, b + 2)]
        done = sorted(pool.imap_unordered(paint, ((folder, a, b, around(a, b), covers[a:b]) for a, b in bands), 1))
        say('terrain and colours')
        with open(os.path.join(here, 'lines.json'), 'w', encoding='utf8') as f:
            json.dump(more.get(), f, ensure_ascii=False, separators=(',', ':'))
    kinds = b''.join(d[1] for d in done)
    with open(os.path.join(here, 'heights.bin'), 'wb') as f:
        f.write(pack_heights(b''.join(d[3] for d in done)))
    with open(os.path.join(here, 'kinds.bin'), 'wb') as f:
        f.write(zlib.compress(kinds, 9))
    colours = b''.join(d[2] for d in done)
    chunk = lambda k, d: struct.pack('>I', len(d)) + k + d + struct.pack('>I', zlib.crc32(k + d))
    with open(os.path.join(here, 'picture.png'), 'wb') as f:
        raw = b''.join(b'\0' + colours[r * WIDE * 3:(r + 1) * WIDE * 3] for r in range(HIGH))
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', WIDE, HIGH, 8, 2, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(raw, 1)) + chunk(b'IEND', b''))
    say('written')
    names = ['deep sea', 'shallow sea', 'beach', 'plains', 'forest', 'hills', 'mountains', 'peaks', 'desert', 'jungle', 'tundra', 'ice']
    land = sum(kinds.count(k) for k in range(2, 12))
    print('land %.1f%% of the map: ' % (100.0 * land / len(kinds)) + ', '.join('%s %.1f%%' % (names[k], 100.0 * kinds.count(k) / land) for k in range(2, 12)))


if __name__ == '__main__':
    main()
