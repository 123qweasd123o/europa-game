class_name BlackBox
extends Node3D
## Чёрный ящик у обломка. Мигает, пока его не заберут. Крышки сверху надо сначала срезать.

const CUT_TIME := 1.6

var id: String ## id обломка
var seals := 0

var _plates: Array[Node3D] = []
var _cut := 0.0
var _light := OmniLight3D.new()


func setup(place: Dictionary) -> void:
	id = place.id
	seals = int(place.box.get("seals", 0))
	position = Map.on_floor(place.box, 0.9)
	if ResourceLoader.exists("res://models/black_box.glb"):
		add_child((load("res://models/black_box.glb") as PackedScene).instantiate())
	else:
		add_child(_block(Vector3(1.5, 0.9, 1.0), Color(0.95, 0.36, 0.08), "rust"))
	for i in seals:
		var plate := _block(Vector3(2.4 - i * 0.2, 0.12, 1.9 - i * 0.2), Color(0.5, 0.55, 0.55), "metal")
		plate.position = Vector3(0, 0.75 + i * 0.22, 0)
		plate.rotation = Vector3(0.05 * i, 0.5 * i, 0.06)
		add_child(plate)
		_plates.append(plate)
	_light.light_color = Color(1.0, 0.45, 0.1)
	_light.omni_range = 13.0
	_light.position.y = 1.4
	add_child(_light)


func _process(_delta: float) -> void:
	_light.light_energy = 5.0 if fmod(Time.get_ticks_msec() * 0.001, 1.6) < 0.25 else 0.4


## Режем верхнюю крышку. Возвращает долю готовности, 1 когда крышка снята.
func cut(delta: float) -> float:
	_cut += delta
	if _cut < CUT_TIME:
		return _cut / CUT_TIME
	_cut = 0.0
	seals -= 1
	var plate: Node3D = _plates.pop_back()
	var tween := create_tween().set_parallel()
	tween.tween_property(plate, "position", plate.position + Vector3(2.6, -0.8, 0.4), 1.2)
	tween.tween_property(plate, "rotation", Vector3(0.4, 1.0, 2.6), 1.2)
	return 1.0


func _block(size: Vector3, colour: Color, paper: String) -> MeshInstance3D:
	var block := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	block.mesh = shape
	var look := StandardMaterial3D.new()
	look.albedo_color = colour
	if ResourceLoader.exists("res://textures/%s.png" % paper):
		look.albedo_texture = load("res://textures/%s.png" % paper)
	look.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	block.material_override = look
	return block
