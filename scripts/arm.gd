class_name Arm
extends Node3D
## Манипулятор под носом лодки. Наводится взглядом, вытягивается W и S,
## левая кнопка мыши режет крышки и сжимает клешню.

signal took(id: String) ## чёрный ящик у нас
signal sparked
signal unsealed ## крышка срезана

const NEAR := 3.5
const FAR := 13.0
const GRIP := 1.7 ## с какого расстояния клешня достаёт
const CALL := 34.0 ## как далеко от ящика можно начать работу
const STAND := 15.5 ## на таком расстоянии от ящика встаёт лодка

@export var boat: Boat

var target: BlackBox
var working := false
var cutting := 0.0 ## готовность текущего реза, для полоски

var _reach := NEAR
var _tip := Vector3.ZERO ## клешня в координатах мира
var _held: BlackBox
var _busy := 0.0
var _model: Node3D
var _claws: Array[Node3D] = []
var _length := 1.0 ## длина модели при масштабе 1
var _work_light := OmniLight3D.new()


func _ready() -> void:
	_build()
	_work_light.light_color = Color(0.9, 0.95, 1.0)
	_work_light.light_energy = 2.5
	_work_light.omni_range = 11.0
	add_child(_work_light)
	visible = false


## Ближайший ящик, до которого можно дотянуться отсюда.
func nearest() -> BlackBox:
	var best: BlackBox = null
	var closest := CALL
	for box: BlackBox in get_tree().get_nodes_in_group("boxes"):
		var gap := boat.global_position.distance_to(box.global_position)
		if gap < closest:
			closest = gap
			best = box
	return best


func start(box: BlackBox) -> void:
	target = box
	working = true
	visible = true
	_reach = NEAR
	boat.look_from(0)
	boat.cruise = false
	var way := boat.global_position - box.global_position
	way.y = 0.0
	boat.dock = box.global_position + way.normalized() * STAND
	boat.dock.y = maxf(box.global_position.y + 3.2, Map.floor_at(boat.dock.x, boat.dock.z) + 3.0)
	boat.dock_at = box.global_position
	_tip = _root() - boat.basis.z * NEAR


func stop() -> void:
	if _held:
		return
	working = false
	visible = false
	target = null
	cutting = 0.0
	boat.dock = Vector3.INF


## Прервать работу в любой момент: ящик возвращается на дно.
func abort() -> void:
	if _held:
		_held.position = Map.on_floor(Map.place(_held.id).box, 0.9)
		_held.add_to_group("boxes")
		_held = null
	stop()


func _process(delta: float) -> void:
	if not working:
		return
	_busy = maxf(_busy - delta, 0.0)
	if _held:
		_bring_home(delta)
		return
	var eye := boat.camera.global_position
	var ray := -boat.camera.global_basis.z
	if boat.piloted:
		_reach = clampf(_reach + Input.get_axis("back", "forward") * delta * 5.0, NEAR, FAR)
	var t := Time.get_ticks_msec() * 0.001
	var sway := Vector3(sin(t * 1.1), sin(t * 1.7) * 0.6, cos(t * 0.9)) * 0.22 # течение
	_tip = _tip.lerp(eye + ray * _reach + sway, minf(delta * 3.0, 1.0))
	_tip.y = maxf(_tip.y, Map.floor_at(_tip.x, _tip.z) + 0.3)
	var gap := gap_to_box()
	cutting = 0.0
	if boat.piloted and gap < GRIP and Input.is_action_pressed("photo") and _busy == 0.0:
		if target.seals > 0:
			cutting = target.cut(delta)
			boat.loud = maxf(boat.loud, 2.0) # пила слышна далеко
			if randf() < delta * 14.0:
				sparked.emit()
			if cutting == 1.0:
				_busy = 0.5
				unsealed.emit()
		else:
			_held = target
			_held.remove_from_group("boxes")
	_pose(0.15 if Input.is_action_pressed("photo") else 0.7)


func gap_to_box() -> float:
	return _tip.distance_to(target.global_position + Vector3.UP * (0.3 + target.seals * 0.25)) if target else INF


## Клешня с ящиком возвращается к шлюзу под носом.
func _bring_home(delta: float) -> void:
	_tip = _tip.move_toward(_root() - boat.basis.z * 2.0, delta * 5.0)
	_held.global_position = _tip
	_pose(0.15)
	if _tip.distance_to(_root()) < 2.6:
		var id := _held.id
		_held.queue_free()
		_held = null
		stop()
		took.emit(id)


func _root() -> Vector3:
	return boat.to_global(Vector3(1.5, -1.4, -7.5))


func _pose(open: float) -> void:
	var root := _root()
	global_position = root
	if root.distance_to(_tip) > 0.2:
		look_at(_tip)
	_model.scale.z = root.distance_to(_tip) / _length
	for i in _claws.size():
		_claws[i].global_position = _tip
		_claws[i].rotation = Vector3(0, 0, i * TAU / 3.0)
		_claws[i].get_child(0).rotation.x = -open
	_work_light.global_position = _tip + Vector3.UP * 1.5


func _build() -> void:
	_model = Node3D.new()
	add_child(_model)
	var steel := StandardMaterial3D.new()
	steel.albedo_texture = load("res://textures/rust.png")
	steel.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	steel.metallic = 0.3
	# Три трубы одна в другой: чем дальше, тем тоньше.
	for i in 3:
		var tube := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = Vector3(0.34 - i * 0.08, 0.34 - i * 0.08, 0.36)
		tube.mesh = shape
		tube.material_override = steel
		tube.position.z = -0.17 - i * 0.33
		_model.add_child(tube)
	for i in 3:
		var root := Node3D.new()
		var finger := Node3D.new()
		var bone := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = Vector3(0.14, 0.14, 0.95)
		bone.mesh = shape
		bone.material_override = steel
		bone.position = Vector3(0, 0.12, -0.45)
		finger.add_child(bone)
		root.add_child(finger)
		add_child(root)
		_claws.append(root)
