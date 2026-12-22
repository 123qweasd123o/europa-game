extends Node
## Карта мира. Читает data/world.json (места, животные, реплики) и карту высот.
## Доступна из любого скрипта как Map.

const HEIGHT := 119.7 ## метров от самой низкой точки дна до самой высокой

var data: Dictionary
var _bytes: PackedByteArray
var _w: int
var _h: int


func _enter_tree() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/world.json"))
	var image: Image = load("res://data/seabed.png")
	image.convert(Image.FORMAT_RGB8)
	_bytes = image.get_data()
	_w = image.get_width()
	_h = image.get_height()


## Высота дна в метрах в точке мира.
func floor_at(x: float, z: float) -> float:
	var u := clampf(x / data.width, 0.0, 1.0) * (_w - 1)
	var v := clampf(z / data.depth, 0.0, 1.0) * (_h - 1)
	var i := mini(int(u), _w - 2)
	var j := mini(int(v), _h - 2)
	var fu := u - i
	var fv := v - j
	return lerpf(lerpf(_raw(i, j), _raw(i + 1, j), fu), lerpf(_raw(i, j + 1), _raw(i + 1, j + 1), fu), fv)


func on_floor(spot: Dictionary, above := 0.0) -> Vector3:
	return Vector3(spot.x, floor_at(spot.x, spot.z) + above, spot.z)


func zone_at(x: float) -> Dictionary:
	for zone: Dictionary in data.zones:
		if x < zone.to:
			return zone
	return data.zones[-1]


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
