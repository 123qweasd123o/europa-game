class_name Arm
extends Node3D
## Железная рука под носом лодки. Кнопки её пульта передаёт game.gd: move и squeeze.

signal took(id: String) ## чёрный ящик у нас
signal sparked
signal blocked ## лодка не смогла подойти к ящику
signal unsealed ## крышка срезана

const NEAR := 7.9 ## вылет сложенной и вытянутой стрелы, по модели
const FAR := 12.5
const GRIP := 1.5 ## с какого расстояния клешня достаёт
const SWING := 0.32 ## рад/с, поворот руки
const STRETCH := 1.3 ## м/с, вылет
const CALL := 34.0 ## как далеко от ящика можно начать работу
const STAND := 19.0 ## на таком расстоянии от ящика встаёт лодка

@export var boat: Boat

var target: BlackBox
var move := Vector3.ZERO ## какие кнопки держат: x вправо, y вверх, z вперёд
var squeeze := false ## держат кнопку захвата
var working := false
var cutting := 0.0 ## готовность текущего реза, для полоски

var _aim := Vector2.ZERO ## поворот вбок и наклон руки, рад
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
	_aim = Vector2(0.0, 0.05)
	_late = 0.0
	boat.watch("ArmView", true)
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
	move = Vector3.ZERO
	squeeze = false
	boat.dock = Vector3.INF
	boat.watch("ArmView", false)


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
	if _late > 25.0:
		stop()
		blocked.emit()
		return
	_aim.x = clampf(_aim.x + move.x * SWING * delta, -0.9, 0.9)
	_aim.y = clampf(_aim.y + move.y * SWING * delta, -1.1, 0.5)
	_reach = clampf(_reach + move.z * STRETCH * delta, NEAR, FAR)
	var way := Basis.from_euler(Vector3(_aim.y, -_aim.x, 0)) * Vector3.FORWARD
	var t := Time.get_ticks_msec() * 0.001
	var sway := Vector3(sin(t * 0.9), sin(t * 1.3) * 0.6, cos(t * 0.7)) * 0.1 # течение
	_tip = _tip.lerp(_root() + boat.basis * way * _reach + sway, minf(delta * 2.5, 1.0))
	_tip.y = maxf(_tip.y, Map.floor_at(_tip.x, _tip.z) + 0.3)
	cutting = 0.0
	if squeeze and gap_to_box() < GRIP and _busy == 0.0:
		if target.seals > 0:
			cutting = target.cut(delta)
			boat.loud = maxf(boat.loud, 2.0) # пила слышна далеко
			if randf() < delta * 14.0:
				sparked.emit()
			if cutting == 1.0:
				_busy = 0.8
				unsealed.emit()
		else:
			_held = target
			_held.remove_from_group("boxes")
	_pose(0.1 if squeeze else 0.6)
	_film()


## Стоит ли лодка на месте, чтобы можно было работать.
func ready_to_work() -> bool:
	return working and boat.position.distance_to(boat.dock) < 1.0


func gap_to_box() -> float:
	return _tip.distance_to(target.global_position + Vector3.UP * 0.6) if target else INF


## Клешня с ящиком возвращается к шлюзу под носом.
func _bring_home(delta: float) -> void:
	_tip = _tip.move_toward(_root() - boat.basis.z * NEAR + boat.basis.y, delta * 2.2)
	_held.global_position = _tip - Vector3.UP * 0.4
	_pose(0.15)
	_film()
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


## Камера руки висит над её корнем и поворачивается за клешнёй.
func _film() -> void:
	var from := boat.to_global(Vector3(-0.2, 0.7, -9.4))
	var look := from.lerp(_tip, 0.9) + Vector3.UP * 0.2
	boat.arm_camera.global_transform = Transform3D(Basis.looking_at(look - from), from)
