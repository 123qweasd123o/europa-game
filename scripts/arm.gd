class_name Arm
extends Node3D
## Манипулятор под носом лодки. Наводится взглядом, вытягивается W и S,
## левая кнопка мыши режет крышки и сжимает клешню.

signal took(id: String) ## чёрный ящик у нас
signal sparked
signal blocked ## лодка не смогла подойти к ящику
signal unsealed ## крышка срезана

const NEAR := 7.9 ## вылет сложенной и вытянутой стрелы, по модели
const FAR := 12.5
const GRIP := 1.7 ## с какого расстояния клешня достаёт
const CALL := 34.0 ## как далеко от ящика можно начать работу
const STAND := 19.0 ## на таком расстоянии от ящика встаёт лодка

@export var boat: Boat

var target: BlackBox
var working := false
var cutting := 0.0 ## готовность текущего реза, для полоски

var _reach := NEAR
var _tip := Vector3.ZERO ## клешня в координатах мира
var _held: BlackBox
var _busy := 0.0
var _late := 0.0 ## сколько секунд лодка не может встать на место
var _slide: Node3D ## выдвижная часть стрелы
var _claw_a: Node3D
var _claw_b: Node3D
var _work_light := OmniLight3D.new()


func _ready() -> void:
	var model: Node3D = load("res://models/manipulator.glb").instantiate()
	model.rotation.y = -PI / 2 # модель вытянута в -X, а look_at смотрит в -Z
	add_child(model)
	_slide = model.find_child("reach")
	_claw_a = model.find_child("claw_a")
	_claw_b = model.find_child("claw_b")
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
	_late = 0.0
	boat.look_from(0)
	boat.cruise = false
	boat.dock = _best_stand(box)
	boat.dock_at = box.global_position
	_tip = _root() - boat.basis.z * NEAR


## Место для лодки, откуда ящик ничем не закрыт. Из всех годных берём ближнее.
func _best_stand(box: BlackBox) -> Vector3:
	var free := stands(box)
	if free.is_empty():
		free = [boat.global_position]
	var best := free[0]
	for spot in free:
		if spot.distance_to(boat.global_position) + (0.0 if _clear(boat.global_position, spot) else 100.0) \
				< best.distance_to(boat.global_position) + (0.0 if _clear(boat.global_position, best) else 100.0):
			best = spot
	return best


func stands(box: BlackBox) -> Array[Vector3]:
	var free: Array[Vector3] = []
	var lid := box.global_position + Vector3.UP * 1.2
	for i in 24:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
		for lift: float in [3.2, 7.0]:
			var spot := box.global_position + way * STAND
			spot.y = maxf(box.global_position.y + lift, Map.floor_at(spot.x, spot.z) + 3.0)
			var nose := spot - way * 9.0 # камера на носу, она ближе к ящику
			var tail := spot + way * 8.0
			if nose.y < Map.floor_at(nose.x, nose.z) + 2.0 or tail.y < Map.floor_at(tail.x, tail.z) + 2.0:
				continue
			if nose.distance_to(lid) < FAR - 0.5 and _clear(nose, lid) and _clear(tail, nose):
				free.append(spot)
				break
	return free


func _clear(from: Vector3, to: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = [boat.get_rid()]
	return boat.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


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
		_held.position = Map.on_floor(Map.place(_held.id).box, 0.1)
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
	_late = _late + delta if boat.position.distance_to(boat.dock) > 3.0 else 0.0
	if _late > 14.0:
		stop()
		blocked.emit()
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
	_pose(0.1 if Input.is_action_pressed("photo") else 0.6)


func gap_to_box() -> float:
	return _tip.distance_to(target.global_position + Vector3.UP * 0.6) if target else INF


## Клешня с ящиком возвращается к шлюзу под носом.
func _bring_home(delta: float) -> void:
	_tip = _tip.move_toward(_root() - boat.basis.z * NEAR + boat.basis.y, delta * 4.0)
	_held.global_position = _tip - Vector3.UP * 0.4
	_pose(0.15)
	if _tip.distance_to(_root()) < NEAR + 0.6:
		var id := _held.id
		_held.queue_free()
		_held = null
		stop()
		took.emit(id)


func _root() -> Vector3:
	return boat.to_global(Vector3(1.1, -1.65, -8.4))


func _pose(open: float) -> void:
	var root := _root()
	global_position = root
	if root.distance_to(_tip) > 0.2:
		look_at(_tip)
	_slide.position.x = clampf(6.88 - root.distance_to(_tip), -5.6, -1.0)
	_claw_a.rotation.z = open
	_claw_b.rotation.z = -open
	_work_light.global_position = _tip + Vector3.UP * 1.5
