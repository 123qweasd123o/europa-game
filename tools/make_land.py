"""Лепит дно и скалы. Берёт гладкую карту высот tools/source/seabed_base.png и добавляет к ней
горы, уступы, ущелья вдоль пути и осыпи, а из объёмного шума вырезает камни, арки и горы с пещерами.

python3 tools/make_land.py          всё сразу (нужны numpy, scipy, pillow, scikit-image)
python3 tools/make_land.py look     ещё и картинка build/land.png, чтобы посмотреть сверху

Пишет data/seabed.png, models/rocks.glb и models/caves.glb. Места берёт из data/world.json,
поэтому после переноса обломка или тихого места запусти ещё раз."""
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage
from skimage import measure

ROOT = Path(__file__).parent.parent
WORLD = json.loads((ROOT / "data/world.json").read_text(encoding="utf8"))
WIDE, LONG = WORLD["width"], WORLD["depth"]
BASE_HEIGHT = 119.7  # метров в исходной карте
HEIGHT = 140.0  # метров в новой, то же число стоит в map.gd
START = (WIDE * 0.045, LONG * 0.48)
CAVE_FLOOR = 19.0  # середина пещеры над дном, как в ocean.gd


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


def main():
    height, cell = land()
    blue, caves = mark_caves(cell, height.shape)
    whole = np.round(height / HEIGHT * 65535).astype(np.uint32)
    rgb = np.stack([whole >> 8, whole & 255, blue], axis=-1).astype(np.uint8)
    Image.fromarray(rgb).save(ROOT / "data/seabed.png")
    write_glb(ROOT / "models/caves.glb", caves)
    write_glb(ROOT / "models/rocks.glb", {name: rock(i + 1, wide, tall, deep, size, kind) for i, (name, kind, wide, tall, deep, size) in enumerate(ROCKS)})
    if "look" in sys.argv:
        gz, gx = np.gradient(height, cell)
        light = np.clip(0.55 - gx * 0.35 - gz * 0.35, 0, 1) * (0.4 + 0.6 * height / HEIGHT)
        picture = np.stack([light + (blue > 127) * 0.3, light, light + (blue > 0) * 0.25], axis=-1)
        (ROOT / "build").mkdir(exist_ok=True)
        Image.fromarray((np.clip(picture, 0, 1) * 255).astype(np.uint8)).save(ROOT / "build/land.png")


if __name__ == "__main__":
    main()
