extends Node
## Карта мира. Читает data/world.json (места, животные, реплики) и карту высот.
## Доступна из любого скрипта как Map.

const HEIGHT := 140.0 ## метров в карте высот от чёрного до белого, то же число в tools/make_land.py

const DEEP := 98400.0 ## глубина у самой низкой точки дна: над ней сто километров воды и лёд
const COARSE := 60.0 ## шаг грубой сетки, по которой считается опасная высота
## Насколько можно подняться над дном в каждой зоне, от Полюса до Сердца.
## Лодка построена под давление дна, выше её раздует изнутри.
const RISE: Array[float] = [72.0, 78.0, 92.0, 80.0, 84.0, 115.0]

## Рубикон и озеро дорисованы кодом к востоку от карты высот.
const GATE := Vector2(2400, 600) ## вход в Рубикон
const LAKE := Vector2(2790, 600) ## середина озера в Кармане
const END := 2880.0 ## восточный край мира
const SURFACE := 84.0 ## высота воды в озере
const NO_ROOF := 100000.0
const DEPTH_CELL := 6.0 ## метров в одной точке карты глубин для радара

var data: Dictionary
var _limit: PackedFloat32Array
var _columns: int
var _rows: int
var _rough := FastNoiseLite.new()
var _bytes: PackedByteArray
var _w: int
var _h: int
var _depths: ImageTexture


func _enter_tree() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/world.json"))
	var image: Image = load("res://data/seabed.png")
	image.convert(Image.FORMAT_RGB8)
	_bytes = image.get_data()
	_w = image.get_width()
	_h = image.get_height()
	_measure()


## Высота дна в метрах в точке мира.
func floor_at(x: float, z: float) -> float:
	var passed := smoothstep(GATE.x - 70.0, GATE.x, x)
	if passed == 0.0:
		return _sea_floor(x, z)
	return lerpf(_sea_floor(x, z), _passage_floor(x, z), passed)


func _sea_floor(x: float, z: float) -> float:
	var u := clampf(x / data.width, 0.0, 1.0) * (_w - 1)
	var v := clampf(z / data.depth, 0.0, 1.0) * (_h - 1)
	var i := mini(int(u), _w - 2)
	var j := mini(int(v), _h - 2)
	var fu := u - i
	var fv := v - j
	return lerpf(lerpf(_raw(i, j), _raw(i + 1, j), fu), lerpf(_raw(i, j + 1), _raw(i + 1, j + 1), fu), fv)


## Горы с пещерами стоят на дне отдельными моделями, карта знает о них из синего канала.
## Первое число: верх камня над уровнем моря карты. Второе: свод, если под горой можно пройти.
func rock_at(x: float, z: float) -> Vector2:
	var bottom := floor_at(x, z)
	if x < 0.0 or z < 0.0 or x >= data.width or z >= data.depth:
		return Vector2(bottom, roof_at(x, z))
	var mark := _bytes[(int(z / data.depth * (_h - 1)) * _w + int(x / data.width * (_w - 1))) * 3 + 2]
	if mark == 0:
		return Vector2(bottom, roof_at(x, z))
	if mark < 128:
		return Vector2(bottom + mark * 0.5, NO_ROOF)
	return Vector2(bottom, bottom + (mark - 128) * 0.5)


## Дно вместе с горами и свод одной картинкой, для радара. Считаем один раз.
func depths() -> ImageTexture:
	if not _depths:
		var image := Image.create(int(END / DEPTH_CELL), int(data.depth / DEPTH_CELL), false, Image.FORMAT_RGH)
		for j in image.get_height():
			for i in image.get_width():
				var x := (i + 0.5) * DEPTH_CELL
				var z := (j + 0.5) * DEPTH_CELL
				var rock := rock_at(x, z)
				image.set_pixel(i, j, Color(rock.x, minf(rock.y, 1000.0), 0.0))
		_depths = ImageTexture.create_from_image(image)
	return _depths


## Потолок над головой. В открытой воде его нет, каменный свод только в Рубиконе и над озером.
func roof_at(x: float, z: float) -> float:
	if x < GATE.x - 24.0:
		return NO_ROOF
	return lerpf(170.0, _passage_roof(x, z), smoothstep(GATE.x - 24.0, GATE.x - 4.0, x))


## Выше этой высоты корпус начинает раздувать.
func limit_at(x: float, z: float) -> float:
	return _rise_limit(x, z) if x < GATE.x - 70.0 else NO_ROOF


## Середина Рубикона: проход петляет между скалами.
func lane(x: float) -> float:
	return GATE.y + sin((x - GATE.x) / 55.0) * 26.0 * smoothstep(GATE.x, GATE.x + 40.0, x) * (1.0 - smoothstep(LAKE.x - 130.0, LAKE.x - 90.0, x))


func _passage_floor(x: float, z: float) -> float:
	var out := Vector2(x, z).distance_to(LAKE)
	var wall := smoothstep(72.0, 90.0, out)
	if x < LAKE.x - 20.0:
		wall = minf(wall, smoothstep(11.0, 24.0, absf(z - lane(x))))
	var bottom := lerpf(44.0, 58.0, smoothstep(55.0, 88.0, out)) + _rough.get_noise_2d(x * 2.0, z * 2.0) * 4.0
	bottom = lerpf(bottom, SURFACE + 3.0, smoothstep(LAKE.x + 22.0, LAKE.x + 56.0, x)) # берег
	return lerpf(bottom, 140.0, wall)


func _passage_roof(x: float, z: float) -> float:
	var out := Vector2(x, z).distance_to(LAKE) / 90.0
	var dome := SURFACE + 55.0 * sqrt(maxf(1.0 - out * out, 0.0))
	return lerpf(77.0, dome, 1.0 - smoothstep(0.84, 0.97, out)) + _rough.get_noise_2d(x * 2.0, z * 2.0) * 3.0


func _rise_limit(x: float, z: float) -> float:
	var u := clampf(x / COARSE, 0.0, _columns - 1.001)
	var v := clampf(z / COARSE, 0.0, _rows - 1.001)
	var i := int(u)
	var j := int(v)
	var k := j * _columns + i
	var smooth := lerpf(lerpf(_limit[k], _limit[k + 1], u - i), lerpf(_limit[k + _columns], _limit[k + _columns + 1], u - i), v - j)
	return maxf(smooth, _sea_floor(x, z) + 26.0)


func on_floor(spot: Dictionary, above := 0.0) -> Vector3:
	return Vector3(spot.x, floor_at(spot.x, spot.z) + above, spot.z)


func zone_at(x: float) -> Dictionary:
	if x > LAKE.x - 90.0:
		return { name = "ui_zone_lake", growth = [], music = "m_lake" }
	if x > GATE.x:
		return { name = "ui_zone_rubicon", growth = [], music = "m_rubicon" }
	for zone: Dictionary in data.zones:
		if x < zone.to:
			return zone
	return data.zones[-1]


func _measure() -> void:
	_rough.frequency = 0.03
	_columns = int(data.width / COARSE) + 2
	_rows = int(data.depth / COARSE) + 2
	var tops := PackedFloat32Array()
	for j in _rows:
		for i in _columns:
			var top := 0.0
			for a in 5:
				for b in 5:
					top += _sea_floor((i + a / 4.0 - 0.5) * COARSE, (j + b / 4.0 - 0.5) * COARSE)
			tops.append(top / 25.0)
	for j in _rows:
		for i in _columns:
			var sum := 0.0
			for a in range(-1, 2):
				for b in range(-1, 2):
					sum += tops[clampi(j + a, 0, _rows - 1) * _columns + clampi(i + b, 0, _columns - 1)]
			_limit.append(sum / 9.0 + _rise(i * COARSE))


## Плавный переход опасной высоты между зонами.
func _rise(x: float) -> float:
	var depth := RISE[0]
	for i in range(1, RISE.size()):
		depth = lerpf(depth, RISE[i], smoothstep(-70.0, 70.0, x - data.zones[i - 1].to))
	return depth


## Место из world.json по его id: обломок, зонд или карман.
func place(id: String) -> Dictionary:
	for spot: Dictionary in data.wrecks + data.pockets + [data.probe]:
		if spot.id == id:
			return spot
	return {}


func _raw(i: int, j: int) -> float:
	var k := (j * _w + i) * 3
	return (_bytes[k] * 256 + _bytes[k + 1]) / 65535.0 * HEIGHT


## Габариты модели целиком, в её собственных координатах.
static func bounds(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var t := Transform3D.IDENTITY
		var node: Node3D = mesh
		while node != model:
			t = node.transform * t
			node = node.get_parent()
		var part := t * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box
