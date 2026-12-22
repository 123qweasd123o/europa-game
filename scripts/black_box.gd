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
	position = Map.on_floor(place.box, 0.1)
	var model: Node3D = load("res://models/black_box.glb").instantiate()
	model.scale = Vector3.ONE * 2.0
	add_child(model)
	for i in range(1, 4):
		var plate: Node3D = model.find_child("seal_%d" % i)
		if i > seals:
			plate.queue_free()
		else:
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

