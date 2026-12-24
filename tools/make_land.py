"""Лепит дно и скалы. Берёт гладкую карту высот tools/source/seabed_base.png и добавляет к ней
горы, уступы и осыпи, а из объёмного шума вырезает камни, арки и горы с пещерами.
Потом прокладывает маршрут 19-го экипажа по низинам от места к месту, поднимает вдоль него стены
ущелья и ставит чёрные ящики там, откуда к обломку приплывает игрок.

python3 tools/make_land.py          всё сразу (нужны numpy, scipy, pillow, scikit-image)
python3 tools/make_land.py look     ещё и картинка build/land.png, чтобы посмотреть сверху

Пишет data/seabed.png, data/route.json, models/rocks.glb и models/caves.glb, а в data/world.json места ящиков.
Места берёт оттуда же, поэтому после переноса обломка или тихого места запусти ещё раз."""
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage
from skimage import measure
from skimage.graph import MCP_Geometric

ROOT = Path(__file__).parent.parent
WORLD = json.loads((ROOT / "data/world.json").read_text(encoding="utf8"))
WIDE, LONG = WORLD["width"], WORLD["depth"]
BASE_HEIGHT = 119.7  # метров в исходной карте
HEIGHT = 140.0  # метров в новой, то же число стоит в map.gd
START = (WIDE * 0.045, LONG * 0.48)
CAVE_FLOOR = 19.0  # середина пещеры над дном, как в ocean.gd
GORGE = (21, 40)  # от скольких до скольких метров от маршрута поднимается стена ущелья
WALL = 42.0  # её высота над дном ущелья
SAFE = 27.0  # на сколько метров над дном ущелья можно подняться, чтобы скалы ещё прятали лодку
BROAD = {"kovcheg": 0.37, "korabl": 0.25}  # половина ширины обломка в долях длины
COARSE = 4  # во сколько раз грубее карты сетка, по которой ищем путь


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(shape, cell, wave, seed, octaves=1):
    """Плавный шум от -1 до 1 в любом числе измерений. wave это длина волны в метрах."""
    out = np.zeros(shape)
    power = 1.0
    total = 0.0
    for k in range(octaves):
        rng = np.random.default_rng(seed * 101 + k)
        size = [int(n * cell / wave) + 4 for n in shape]
        grid = rng.uniform(-1, 1, size)
        at = np.meshgrid(*[np.arange(n) * cell / wave + 1.0 for n in shape], indexing="ij", sparse=False)
        out += ndimage.map_coordinates(grid, at, order=3, mode="nearest") * power
        total += power
        power *= 0.5
        wave /= 2.1
    return out / total * 1.6


def ridged(n):
    return np.clip(1 - np.abs(n) * 1.7, 0, 1) ** 2


# --- места и путь ---

def place(name):
    for spot in WORLD["wrecks"] + WORLD["pockets"] + [WORLD["probe"]]:
        if spot["id"] == name:
            return spot
    return None


def before(name):
    """Откуда игрок приплывает в тихое место. То же самое считает ocean.gd."""
    last = WORLD["wrecks"][0]
    for task in WORLD["goals"]:
        if task.get("target") == name:
            return last
        last = place(task.get("target")) or last
    return last


def way(shape, cell):
    """Метры до пути игрока: он вьётся от места к месту."""
    rng = np.random.default_rng(5)
    stops = [START]
    for task in WORLD["goals"]:
        spot = place(task.get("target"))
        if spot and (spot["x"], spot["z"]) != stops[-1]:
            stops.append((spot["x"], spot["z"]))
    stops.append((WIDE - 4, WORLD["gate"]["z"]))
    free = np.ones(shape, bool)
    for a, b in zip(stops, stops[1:]):
        a, b = np.array(a), np.array(b)
        far = np.linalg.norm(b - a)
        side = np.array([a[1] - b[1], b[0] - a[0]]) / far
        t = np.linspace(0, 1, int(far) + 2)[:, None]
        wind = np.sin(np.pi * t) * (np.sin(t * far / 38 + rng.uniform(0, 6)) * 0.4 + rng.choice([-1, 1]) * 0.6) * min(36, far * 0.16)
        line = a + (b - a) * t + side * wind
        i = np.clip((line[:, 0] / cell).astype(int), 0, shape[1] - 1)
        j = np.clip((line[:, 1] / cell).astype(int), 0, shape[0] - 1)
        free[j, i] = False
    return ndimage.distance_transform_edt(free) * cell


# --- дно ---

def land():
    raw = np.asarray(Image.open(ROOT / "tools/source/seabed_base.png")).astype(float)
    base = (raw[..., 0] * 256 + raw[..., 1]) / 65535 * BASE_HEIGHT
    shape = base.shape
    cell = WIDE / (shape[1] - 1)
    x = np.arange(shape[1])[None, :] * cell
    z = np.arange(shape[0])[:, None] * cell
    flat = 1 - step(520, 860, x)  # запад исходной карты был совсем плоским, там гор больше
    path = way(shape, cell) + noise(shape, cell, 40, 1, 2) * 11
    walls = step(17, 50, path)

    peaks = ridged(noise(shape, cell, 150, 2, 3)) * (0.5 + 0.5 * noise(shape, cell, 260, 3))
    mesas = step(0.02, 0.2, noise(shape, cell, 95, 4, 3))
    mesas = mesas * (0.75 + 0.35 * noise(shape, cell, 60, 5, 2))
    high = peaks * (44 * flat + 13) + mesas * (21 * flat + 6)
    # стены ущелья: вдоль пути дно поднимается уступами
    gorge = step(20, 46, path) * (1 - step(70, 150, path)) * step(-0.35, 0.35, noise(shape, cell, 120, 6, 2))
    high += gorge * (17 * flat + 6)
    ledge = 6.5
    terraced = (np.floor(high / ledge) + step(0.55, 1.0, high / ledge % 1)) * ledge
    high = high * 0.35 + terraced * 0.65
    middle = noise(shape, cell, 42, 7, 3) * 4.6
    small = noise(shape, cell, 12, 8, 2) * 1.3
    dunes = np.sin((x * 0.6 + z + noise(shape, cell, 60, 9) * 26) / 5.2) * 0.35 * (1 - walls) * flat
    relief = high * walls + middle * (0.45 + 0.55 * walls) + small + dunes

    # У обломков и в пещерах дно почти ровное, иначе они повиснут в воздухе. У входа в Рубикон всё как было.
    keep = np.ones(shape)
    level = base.copy()
    spots = [(w["x"], w["z"], w["length"] * 0.55 + 7, 34) for w in WORLD["wrecks"] + [WORLD["probe"]]]
    spots += [(*START, 16, 40), (WORLD["nest"]["x"], WORLD["nest"]["z"], 60, 50), (WORLD["vent"]["x"], WORLD["vent"]["z"], 25, 40)]
    for px, pz, near, soft in spots:
        keep = np.minimum(keep, step(near, near + soft, np.hypot(x - px, z - pz)))
    keep = np.minimum(keep, 1 - step(2290, 2350, x))
    out = level + relief * (0.10 + 0.90 * keep)
    for pocket in WORLD["pockets"]:
        d = np.hypot(x - pocket["x"], z - pocket["z"])
        middle_of = base[int(pocket["z"] / cell), int(pocket["x"] / cell)]
        inside = 1 - step(52, 92, d)
        out = out * (1 - inside) + (middle_of + small * 0.7) * inside
    return np.clip(out, 0.5, HEIGHT - 0.5), cell


# --- маршрут ---

def wreck_map(shape, cell, grow, wrecks):
    """Где стоят обломки, чтобы путь их обходил."""
    jj, ii = np.indices(shape)
    busy = np.zeros(shape, bool)
    for w in wrecks:
        dx, dz = ii * cell - w["x"], jj * cell - w["z"]
        turn = w.get("turn", 0.0)
        along = dx * np.cos(turn) - dz * np.sin(turn)
        across = dx * np.sin(turn) + dz * np.cos(turn)
        busy |= np.hypot(along / (w["length"] * 0.5 + grow), across / (w["length"] * BROAD.get(w["model"], 0.2) + grow)) < 1
    return busy


def find_route(height, blue, cell):
    """Путь по низинам от старта через все задания до Рубикона. Возвращает точки в метрах,
    номер точки для каждого задания и места ящиков: они стоят у обломка со стороны, откуда приплываем."""
    small = height[::COARSE, ::COARSE]
    mark = blue[::COARSE, ::COARSE]
    cell *= COARSE
    low = ndimage.gaussian_filter(ndimage.percentile_filter(small, 20, size=45), 8)
    top = ndimage.maximum_filter(small, 5)
    cost = 1 + (np.clip(top - low, 0, None) / 7) ** 2
    hill = (mark > 0) & (mark < 128)
    cost += 7 * np.clip(1 - ndimage.distance_transform_edt(~hill) / 4, 0, 1)  # в пещере держимся середины
    cost[hill] = 900
    cost[:3], cost[-3:], cost[:, :3] = 900, 900, 900
    cost[wreck_map(small.shape, cell, 5, WORLD["wrecks"] + [WORLD["probe"]])] = 900
    index = lambda x, z: (min(int(round(z / cell)), small.shape[0] - 1), min(int(round(x / cell)), small.shape[1] - 1))

    def leg(a, b, extra):
        search = MCP_Geometric(cost + extra)
        search.find_costs([a], [b])
        return search.traceback(b)

    path, stops, boxes = [index(*START)], {}, {}
    used = np.zeros(small.shape)
    for k, task in enumerate(WORLD["goals"]):
        spot = place(task.get("target"))
        if task["kind"] == "box":
            stops[k] = len(path) - 1
            continue
        if not spot or task["kind"] in ("bomb", "away"):
            continue
        found = leg(path[-1], index(spot["x"], spot["z"]), used)
        if "length" in spot:  # до обломка не доплываем: ящик стоит перед ним
            near = wreck_map(small.shape, cell, 11, [spot])
            stop = next((i for i, p in enumerate(found) if near[p]), len(found) - 1)
            found = found[: max(stop, 1) + 1]
            if "box" in spot:
                last = np.array([found[-1][1] * cell, found[-1][0] * cell])
                boxes[spot["id"]] = last
        path += found[1:]
        stops[k] = len(path) - 1
        for i, j in found:  # второй раз тем же ущельем лучше не плыть
            used[max(i - 6, 0) : i + 7, max(j - 6, 0) : j + 7] = 1.6
    path += leg(path[-1], index(WIDE - 14, WORLD["gate"]["z"]), used)[1:]
    line = np.array([(j * cell, i * cell) for i, j in path], float)
    kept = {stops[k] for k in stops}
    smooth = np.stack([ndimage.gaussian_filter1d(line[:, a], 2.2, mode="nearest") for a in (0, 1)], axis=1)
    fixed = np.array([min((abs(i - k) for k in kept), default=9) for i in range(len(line))])
    line = line + (smooth - line) * np.clip(fixed / 4, 0, 1)[:, None]
    return line, stops, boxes


def gorge(height, cell, line):
    """Стены вдоль маршрута. Дно под ним ровняем, чтобы лодке хватало места по высоте."""
    shape = height.shape
    free = np.ones(shape, bool)
    bed = np.zeros(shape)
    for a, b in zip(line, line[1:]):
        for t in np.linspace(0, 1, int(np.hypot(*(b - a)) / cell) + 2):
            x, z = a + (b - a) * t
            free[min(int(z / cell), shape[0] - 1), min(int(x / cell), shape[1] - 1)] = False
    gap, (jj, ii) = ndimage.distance_transform_edt(free, return_indices=True)
    gap = gap * cell
    calm = ndimage.minimum_filter(ndimage.gaussian_filter(height, 6), 9)
    bed = ndimage.gaussian_filter(calm[jj, ii], 14)  # высота дна ущелья, протянутая в стороны
    wide = gap + noise(shape, cell, 55, 21, 2) * 7
    # Стены поднимаются не везде: есть боковые проходы и низкие места.
    closed = step(-0.42, 0.05, noise(shape, cell, 130, 22, 2))
    rise = step(*GORGE, wide) * (1 - step(80, 135, wide)) * closed
    crest = WALL * (0.86 + 0.22 * noise(shape, cell, 45, 23, 3))
    ledge = 7.0
    tall = rise * crest
    tall = tall * 0.45 + (np.floor(tall / ledge) + step(0.5, 1.0, tall / ledge % 1)) * ledge * 0.55
    # У обломков и пещер остаются открытые поляны.
    x = np.arange(shape[1])[None, :] * cell
    z = np.arange(shape[0])[:, None] * cell
    open_here = np.ones(shape)
    spots = [(w["x"], w["z"], w["length"] * 0.55 + 14, 26) for w in WORLD["wrecks"] + [WORLD["probe"]]] + [(p["x"], p["z"], 84, 30) for p in WORLD["pockets"]]
    spots += [(*START, 26, 30), (WORLD["nest"]["x"], WORLD["nest"]["z"], 62, 40), (WORLD["vent"]["x"], WORLD["vent"]["z"], 32, 30)]
    for px, pz, near, soft in spots:
        open_here = np.minimum(open_here, step(near, near + soft, np.hypot(x - px, z - pz)))
    open_here = np.minimum(open_here, 1 - step(2290, 2345, x))
    walled = height + np.clip(bed + tall - height, 0, None) * step(0.0, 0.25, rise)
    out = height + (walled - height) * open_here
    under = np.minimum(out, bed + 3.5 + np.clip(gap - 9, 0, None) * 0.9)  # бугры прямо на пути срезаем
    return np.clip(out + (under - out) * open_here, 0.5, HEIGHT - 0.5), bed, gap


def clearing(height, cell, boxes):
    """Вокруг каждого ящика ровная поляна: лодке нужно место, чтобы встать и вытянуть руку."""
    x = np.arange(height.shape[1])[None, :] * cell
    z = np.arange(height.shape[0])[:, None] * cell
    calm = ndimage.gaussian_filter(height, 5)
    for bx, bz in boxes.values():
        level = calm[int(bz / cell), int(bx / cell)]
        far = np.hypot(x - bx, z - bz) + noise(height.shape, cell, 24, 31, 2) * 5
        bumps = noise(height.shape, cell, 18, 32, 2) * 0.7
        height = height + (level + bumps - height) * (1 - step(23, 50, far))
    return height


def hideout(height, cell, line):
    """Выше этой высоты скалы лодку уже не прячут. Грубая сетка с шагом 60 метров, её читает map.gd."""
    size = 60.0
    columns, rows = int(WIDE / size) + 2, int(LONG / size) + 2
    small = height[::8, ::8]
    low = ndimage.gaussian_filter(ndimage.percentile_filter(small, 25, size=23), 4)
    at = np.clip((line / (cell * 8)).astype(int), 0, [small.shape[1] - 1, small.shape[0] - 1])
    bottom = height[np.clip((line[:, 1] / cell).astype(int), 0, height.shape[0] - 1), np.clip((line[:, 0] / cell).astype(int), 0, height.shape[1] - 1)]
    need = np.zeros_like(low)
    np.maximum.at(need, (at[:, 1], at[:, 0]), ndimage.gaussian_filter1d(ndimage.maximum_filter1d(bottom, 5), 2))
    need = ndimage.maximum_filter(need, 11)
    level = np.maximum(low, need)
    level = np.maximum(ndimage.gaussian_filter(level, 3), need) + SAFE
    grid = [[float(level[min(int(j * size / cell / 8), small.shape[0] - 1), min(int(i * size / cell / 8), small.shape[1] - 1)]) for i in range(columns)] for j in range(rows)]
    return {"step": size, "columns": columns, "values": [round(v, 1) for row in grid for v in row]}


# --- камни из объёмного шума ---

def box_grid(size, cell):
    """Решётка вокруг начала координат: x, y, z в метрах, size это половины сторон и низ с верхом."""
    axes = [np.arange(-size[0], size[0] + cell, cell), np.arange(size[1], size[2] + cell, cell), np.arange(-size[3], size[3] + cell, cell)]
    return np.meshgrid(*axes, indexing="ij"), [a[0] for a in axes]


def whole(solid):
    """Оставляет самый большой кусок: отколотые крошки иначе висели бы в воде."""
    parts, count = ndimage.label(solid > 0)
    if count < 2:
        return solid
    biggest = np.argmax(np.bincount(parts.ravel())[1:]) + 1
    return np.where((parts > 0) & (parts != biggest), -0.5, solid)


def carve(solid, origin, cell):
    """Поверхность, где solid переходит через ноль. Внутри камня solid больше нуля."""
    solid = np.pad(solid, 1, constant_values=-5.0)
    solid = whole(solid)
    points, faces, normals, _ = measure.marching_cubes(solid, 0.0, spacing=(cell,) * 3, gradient_direction="ascent")
    return points + np.array(origin) - cell, faces, -normals


def rock(seed, wide, tall, deep, cell, kind):
    (x, y, z), origin = box_grid((wide * 1.5, -tall * 0.35, tall * 1.25, deep * 1.5), cell)
    n = lambda wave, k, o=2: noise(x.shape, cell, wave, seed * 7 + k, o)
    big = max(wide, deep, tall)
    x = x + n(big * 0.8, 1) * wide * 0.28
    z = z + n(big * 0.8, 2) * deep * 0.28
    rough = n(big * 0.42, 3, 3) * big * 0.10
    up = np.clip(y / tall, -0.5, 1.5)
    if kind == "boulder":
        solid = (1 - np.sqrt((x / wide) ** 2 + ((y - tall * 0.35) / tall / 0.7) ** 2 + (z / deep) ** 2)) * min(wide, tall, deep)
        solid = np.minimum(solid, tall * (0.72 + 0.12 * n(big, 6)) - y + x * 0.25)  # сколотый верх
    elif kind == "spire":
        thin = 1.0 - 0.82 * np.clip(up, 0, 1) ** 0.75 + 0.10 * np.sin(up * 17 + seed)
        solid = (thin - np.sqrt((x / wide) ** 2 + (z / deep) ** 2)) * wide * 0.7
        solid = np.minimum(solid, (tall - y) * 0.6)
    elif kind == "stack":  # плиты друг на друге, сдвинутые вбок
        layer = np.clip(np.floor(up * 6).astype(int), -2, 7) + 2
        rng = np.random.default_rng(seed)
        shift = rng.uniform(-0.17, 0.17, (10, 2))
        width = np.linspace(1.12, 0.5, 10) * rng.uniform(0.82, 1.12, 10)
        slab = np.maximum(np.abs(x / wide - shift[layer, 0]) + 0.12 * np.abs(z / deep), np.abs(z / deep - shift[layer, 1])) / width[layer]
        crack = 0.10 * step(0.36, 0.5, np.abs(up * 6 % 1 - 0.5))  # щели между плитами
        solid = np.minimum((1 - slab - crack) * wide * 0.6, (tall - y) * 0.7)
        rough = rough * 0.6
    elif kind == "arch":
        ring = np.hypot(x / wide, np.clip(y, -99, None) / tall)
        solid = np.minimum((0.2 + 0.10 * n(big * 0.6, 5) - np.abs(ring - 0.80)) * wide, (1 - np.abs(z) / deep / (1.35 - 0.6 * np.clip(up, 0, 1))) * deep)
    elif kind == "cliff":  # стена с нависшим верхом
        lean = 0.42 * step(0.2, 0.9, up) - 0.12
        front = z / deep - lean + 0.25 * np.sin(x / wide * 5 + seed)
        solid = np.minimum((0.62 - np.abs(front)) * deep, (1 - np.abs(x / wide)) * wide * 0.6)
        solid = np.minimum(solid, (tall * (0.8 + 0.3 * n(wide * 0.7, 6)) - y) * 0.8)
        ribs = np.abs(up * 6 % 1 - 0.5) * deep * 0.16
        solid = solid + ribs
    return carve(solid + rough, origin, cell)


ROCKS = [
    # имя, вид, полуширина, высота, полуглубина, ячейка
    ("stone_1", "boulder", 1.0, 1.1, 0.8, 0.36), ("stone_2", "boulder", 0.8, 0.8, 1.2, 0.36), ("stone_3", "boulder", 1.2, 1.5, 1.0, 0.42),
    ("boulder_1", "boulder", 4.5, 5.0, 3.6, 1.0), ("boulder_2", "boulder", 3.4, 6.5, 3.8, 1.0), ("boulder_3", "boulder", 6.5, 5.0, 4.6, 1.2),
    ("spire_1", "spire", 5.0, 24.0, 4.2, 1.4), ("spire_2", "spire", 6.5, 34.0, 5.5, 1.8), ("spire_3", "spire", 3.4, 15.0, 3.6, 1.1),
    ("stack_1", "stack", 7.0, 15.0, 6.0, 1.2), ("stack_2", "stack", 5.5, 22.0, 6.5, 1.4),
    ("arch_1", "arch", 17.0, 19.0, 5.0, 1.6), ("arch_2", "arch", 13.0, 24.0, 5.5, 1.6),
    ("cliff_1", "cliff", 24.0, 24.0, 9.0, 2.0), ("cliff_2", "cliff", 17.0, 31.0, 9.0, 2.0), ("cliff_3", "cliff", 30.0, 18.0, 10.0, 2.2),
]


def cave(seed):
    """Гора, сквозь которую проходит пещера. Проход идёт вдоль z, середина в начале координат."""
    cell = 3.2
    (x, y, z), origin = box_grid((92, -34, 64, 86), cell)
    n = lambda wave, k, o=2: noise(x.shape, cell, wave, seed * 13 + k, o)
    ground = -CAVE_FLOOR
    up = y - ground
    wx = x + n(70, 1) * 13
    wz = z + n(70, 2) * 11
    tall = 68 + 7 * n(60, 3)
    hill = (1 - np.sqrt((wx / 78) ** 2 + (np.clip(up, 0, None) / tall) ** 2 + (wz / 64) ** 2)) * 52
    ledges = (np.abs(up / 9 % 1 - 0.5) - 0.25) * 7
    hill = hill + ridged(n(38, 4, 2)) * 9 - 4 + n(17, 5, 2) * 4.5 + ledges * step(6, 20, np.abs(x) + up * 0.6)
    # Внутри просторно, а входы узкие и неровные.
    deep = np.clip(np.abs(z) / 50, 0, 1.6)
    bow = (n(90, 6, 1)) * 9 * step(24, 60, np.abs(z))
    half = 33.5 - 15.5 * step(0.45, 1.0, deep) + n(22, 7, 2) * 2.6
    top = 21 - 5.5 * step(0.45, 1.0, deep) + n(20, 8, 2) * 2.2
    rim = np.sqrt(((x - bow) / half) ** 2 + ((y + 2 * step(0.4, 1, deep)) / top) ** 2)
    hole = (rim - 1) * np.minimum(half, top)
    solid = np.minimum(hill, hole)
    solid = whole(np.where(y < ground - 13, -4.0, solid))
    points, faces, normals = carve(solid, origin, cell)
    # Карта для радара: где гора, а где под сводом можно пройти.
    rock_there = solid > 0
    above = np.where(rock_there, y, -99).max(axis=1) - ground  # верх горы над дном
    free = ~rock_there & (np.abs(y) < cell)
    tunnel = free.any(axis=1) & (above > 0)
    roof = np.where(rock_there & (y > 0), y, 99).min(axis=1) - ground
    return (points, faces, normals), (above, tunnel, roof, origin, cell)


def mark_caves(height_cell, shape):
    """Синий канал карты: 0 ничего, до 127 гора такой высоты, дальше проход под сводом. Шаг полметра."""
    blue = np.zeros(shape, np.uint8)
    shapes = {}
    jj, ii = np.indices(shape)
    for k, pocket in enumerate(WORLD["pockets"]):
        shapes["cave_" + pocket["id"]], (above, tunnel, roof, origin, cell) = cave(k + 1)
        came = before(pocket["id"])
        turn = np.arctan2(came["x"] - pocket["x"], came["z"] - pocket["z"])
        dx, dz = ii * height_cell - pocket["x"], jj * height_cell - pocket["z"]
        lx = dx * np.cos(turn) - dz * np.sin(turn)
        lz = dx * np.sin(turn) + dz * np.cos(turn)
        i = np.round((lx - origin[0]) / cell).astype(int)
        j = np.round((lz - origin[2]) / cell).astype(int)
        good = (i >= 0) & (j >= 0) & (i < above.shape[0]) & (j < above.shape[1])
        i, j = np.clip(i, 0, above.shape[0] - 1), np.clip(j, 0, above.shape[1] - 1)
        mark = np.where(tunnel[i, j], 128 + np.clip(roof[i, j] * 2, 0, 127), np.clip(above[i, j] * 2, 0, 127))
        blue = np.where(good & (above[i, j] > 1), mark.astype(np.uint8), blue)
    return blue, shapes


# --- запись ---

def write_glb(path, shapes):
    """Самый простой GLB: каждая форма отдельным узлом, без материалов, их ставит игра."""
    data, views, accessors, meshes, nodes = b"", [], [], [], []

    def add(array, kind, target):
        nonlocal data
        views.append({"buffer": 0, "byteOffset": len(data), "byteLength": array.nbytes, "target": target})
        flat = array.reshape(-1, 3) if kind == "VEC3" else array.reshape(-1, 1)
        accessors.append({"bufferView": len(views) - 1, "componentType": 5126 if kind == "VEC3" else 5125, "count": len(flat), "type": kind,
            "min": flat.min(axis=0).tolist(), "max": flat.max(axis=0).tolist()})
        data += array.tobytes()
        return len(accessors) - 1

    for name, (points, faces, normals) in shapes.items():
        length = np.linalg.norm(normals, axis=1, keepdims=True)
        part = {"POSITION": add(points.astype("<f4"), "VEC3", 34962), "NORMAL": add((normals / np.maximum(length, 1e-6)).astype("<f4"), "VEC3", 34962)}
        meshes.append({"name": name, "primitives": [{"attributes": part, "indices": add(faces.astype("<u4"), "SCALAR", 34963)}]})
        nodes.append({"name": name, "mesh": len(meshes) - 1})
        print(f"  {name:10} {len(faces):6} граней")
    head = json.dumps({"asset": {"version": "2.0", "generator": "make_land.py"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}],
        "nodes": nodes, "meshes": meshes, "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(data)}]}).encode()
    head += b" " * (-len(head) % 4)
    with open(path, "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(head) + len(data)))
        file.write(struct.pack("<I4s", len(head), b"JSON") + head + struct.pack("<I4s", len(data), b"BIN\0") + data)


def write_route(height, cell, line, stops, boxes):
    file = ROOT / "data/route.json"
    marks = json.loads(file.read_text(encoding="utf8")).get("marks", []) if file.exists() else []
    limit = hideout(height, cell, line)
    route = {"path": [[round(float(x), 1), round(float(z), 1)] for x, z in line], "stops": {str(k): int(v) for k, v in stops.items()}, "limit": limit, "marks": marks}
    file.write_text(json.dumps(route, ensure_ascii=False), encoding="utf8")
    for wreck in WORLD["wrecks"]:
        if wreck["id"] in boxes:
            wreck["box"]["x"], wreck["box"]["z"] = (round(float(v), 1) for v in boxes[wreck["id"]])
            wreck["box"].pop("seals", None)
    (ROOT / "data/world.json").write_text(json.dumps(WORLD, ensure_ascii=False, indent=1), encoding="utf8")
    long = np.hypot(*np.diff(line, axis=0).T).sum()
    print(f"  маршрут {long / 1000:.1f} км, {len(line)} точек")


def main():
    height, cell = land()
    blue, caves = mark_caves(cell, height.shape)
    line, stops, boxes = find_route(height, blue, cell)
    height, bed, gap = gorge(height, cell, line)
    height = clearing(height, cell, boxes)
    write_route(height, cell, line, stops, boxes)
    whole = np.round(height / HEIGHT * 65535).astype(np.uint32)
    rgb = np.stack([whole >> 8, whole & 255, blue], axis=-1).astype(np.uint8)
    Image.fromarray(rgb).save(ROOT / "data/seabed.png")
    write_glb(ROOT / "models/caves.glb", caves)
    write_glb(ROOT / "models/rocks.glb", {name: rock(i + 1, wide, tall, deep, size, kind) for i, (name, kind, wide, tall, deep, size) in enumerate(ROCKS)})
    if "look" in sys.argv:
        gz, gx = np.gradient(height, cell)
        light = np.clip(0.55 - gx * 0.35 - gz * 0.35, 0, 1) * (0.4 + 0.6 * height / HEIGHT)
        picture = np.stack([light + (blue > 127) * 0.3, light, light + (blue > 0) * 0.25], axis=-1)
        size = 60 / cell
        rows, columns = np.indices(height.shape) / size
        values = np.array(json.loads((ROOT / "data/route.json").read_text(encoding="utf8"))["limit"]["values"]).reshape(int(LONG / 60) + 2, -1)
        over = height > ndimage.map_coordinates(values, [rows, columns], order=1)
        picture[over] *= [1, 0.45, 0.35]  # красным то, что выше укрытия
        for x, z in line:
            picture[max(int(z / cell) - 1, 0) : int(z / cell) + 2, max(int(x / cell) - 1, 0) : int(x / cell) + 2] = [1, 0.9, 0.2]
        for x, z in boxes.values():
            picture[int(z / cell) - 5 : int(z / cell) + 6, int(x / cell) - 5 : int(x / cell) + 6] = [0.2, 1, 0.4]
        (ROOT / "build").mkdir(exist_ok=True)
        Image.fromarray((np.clip(picture, 0, 1) * 255).astype(np.uint8)).save(ROOT / "build/land.png")


if __name__ == "__main__":
    main()
