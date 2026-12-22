class_name Lure
extends Node3D
## Тепловая приманка: горячий буй, на который хищники идут вместо лодки.

const REACH := 190.0 ## с какого расстояния её чуют
const LIFE := 18.0

var _left := LIFE
var _speed := Vector3.ZERO
var _light := OmniLight3D.new()


func _ready() -> void:
	add_to_group("lures")
	var model: Node3D = load("res://models/lure.glb").instantiate()
	model.scale = Vector3.ONE * 1.6
	add_child(model)
	_light.light_color = Color(1.0, 0.45, 0.15)
	_light.omni_range = 34.0
	add_child(_light)


func launch(from: Vector3, speed: Vector3) -> void:
	global_position = from
	_speed = speed


func _process(delta: float) -> void:
	_left -= delta
	_speed = _speed.lerp(Vector3.DOWN * 0.8, minf(delta * 0.5, 1.0))
	position += _speed * delta
	position.y = maxf(position.y, Map.floor_at(position.x, position.z) + 1.0)
	rotate_y(delta)
	_light.light_energy = (6.0 + sin(_left * 14.0) * 2.0) * minf(_left / 3.0, 1.0)
	if _left <= 0.0:
		queue_free()
