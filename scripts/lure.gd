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
	if ResourceLoader.exists("res://models/lure.glb"):
		add_child((load("res://models/lure.glb") as PackedScene).instantiate())
	else:
		var body := MeshInstance3D.new()
		var shape := CylinderMesh.new()
		shape.top_radius = 0.35
		shape.bottom_radius = 0.35
		shape.height = 1.4
		shape.radial_segments = 8
		body.mesh = shape
		var hot := StandardMaterial3D.new()
		hot.emission_enabled = true
		hot.emission = Color(1.0, 0.35, 0.08)
		hot.emission_energy_multiplier = 3.0
		body.material_override = hot
		add_child(body)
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
