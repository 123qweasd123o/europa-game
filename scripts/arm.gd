class_name Arm
extends Node3D
## Железная рука под носом лодки. Сначала лодка встаёт у ящика и замирает, потом рука вытягивается
## и ждёт. Дальше она двигается, только пока игрок держит кнопку или показывает место на экране:
## ни течения, ни разгона, отпустил и клешня стоит. Кнопки и место передаёт game.gd.

signal took(id: String) ## чёрный ящик у нас
signal unfolded ## рука вытянулась, можно работать
signal blocked ## лодка не смогла подойти к ящику

const NEAR := 7.9 ## вылет сложенной и вытянутой стрелы, по модели
const FAR := 12.5
const GRIP := 1.6 ## с какого расстояния клешня берёт
const SPEED := 2.6 ## м/с, с этой скоростью клешня идёт за кнопкой и за мышью
const HOME_SPEED := 4.0 ## м/с, с ящиком обратно к шлюзу
const CALL := 38.0 ## как далеко от ящика можно начать работу
const STAND := 19.0 ## на таком расстоянии от ящика встаёт лодка
const UNFOLD := 1.6 ## секунд рука вытягивается
const PATIENCE := 13.0 ## столько секунд лодка пробует встать на одно место, потом выбирает другое
const TRIES := 3
const ROOT := Vector3(1.1, -1.65, -8.4) ## где рука крепится к лодке

@export var boat: Boat

var target: BlackBox
var move := Vector3.ZERO ## какие кнопки держат: x вправо, y вверх, z вперёд
var point := Vector2.INF ## куда на экране показывают мышью, в долях экрана
var squeeze := false ## держат кнопку захвата
var working := false
var moving := false ## мотор руки сейчас работает
var step := "" ## dock лодка встаёт, unfold рука вытягивается, work слушается игрока, home несёт ящик

var _spots: Array[Vector3] = [] ## места, где лодка может встать, лучшее в конце
var _tries := 0
var _at := Vector3.ZERO ## клешня в координатах лодки
var _time := 0.0 ## сколько секунд идёт этот шаг
var _open := 0.6 ## насколько раскрыта клешня
var _held: BlackBox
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
	boat.watch("ArmView", true)
	boat.dock_at = box.global_position
	_tries = TRIES
	_spots = _sorted_stands(box)
	_next_spot()
	_film()


func _turn_to(next: String) -> void:
	step = next
	_time = 0.0
	visible = next in ["unfold", "work", "home"]
	boat.anchored = visible


## Следующее место из годных. Если не вышло встать на несколько подряд, говорим, что не подойти.
func _next_spot() -> void:
	if _tries == 0 or _spots.is_empty():
		stop()
		blocked.emit()
		return
	_tries -= 1
	boat.dock = _spots.pop_back()
	_turn_to("dock")


## Места, откуда ящик ничем не закрыт. Лучшие в конце: ближе к лодке и с прямой дорогой до них.
func _sorted_stands(box: BlackBox) -> Array[Vector3]:
	var costs := {}
	for spot in stands(box):
		var there := _stance(spot, box)
		if boat.test_move(there, Vector3.UP * 0.1):
			continue # корпус упрётся в скалу
		var straight := not boat.test_move(boat.global_transform, spot - boat.global_position)
		costs[spot] = spot.distance_to(boat.global_position) + (0.0 if straight else 60.0)
	var free: Array[Vector3] = []
	free.assign(costs.keys())
	free.sort_custom(func(a: Vector3, b: Vector3) -> bool: return costs[a] > costs[b])
	return free


## Лодка на этом месте носом к ящику.
func _stance(spot: Vector3, box: BlackBox) -> Transform3D:
	return Transform3D(Basis.looking_at(Vector3(box.global_position.x - spot.x, 0.0, box.global_position.z - spot.z)), spot)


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
	_turn_to("")
	working = false
	moving = false
	target = null
	move = Vector3.ZERO
	point = Vector2.INF
	squeeze = false
	boat.dock = Vector3.INF
	boat.watch("ArmView", false)


## Прервать работу в любой момент: ящик возвращается на своё место.
func abort() -> void:
	if _held:
		_held.put_back()
		_held = null
	stop()


func _process(delta: float) -> void:
	if not working:
		return
	_time += delta
	var before := _at
	match step:
		"dock":
			if boat.docked():
				_turn_to("unfold")
			elif _time > PATIENCE:
				_next_spot()
				if not working:
					return
		"unfold":
			var share := smoothstep(0.0, 1.0, _time / UNFOLD)
			var tilt := lerpf(-1.35, 0.2, share) # снизу вперёд, чуть выше и правее ящика
			_at = ROOT + Vector3(0, sin(tilt), -cos(tilt)).rotated(Vector3.UP, -0.28 * share) * lerpf(NEAR, NEAR + 0.6, share)
			if _time > UNFOLD:
				_turn_to("work")
				unfolded.emit()
		"work":
			_work(delta)
		"home":
			_bring_home(delta)
			if not working:
				return
	moving = visible and _at.distance_to(before) > delta * 0.4
	if visible:
		_pose()
	_film()


## Рука слушается только кнопок и мыши.
func _work(delta: float) -> void:
	var to := _at + Vector3(move.x, move.y, -move.z).normalized() * SPEED * delta
	if point != Vector2.INF:
		to = _at.move_toward(boat.to_local(_under(point)), SPEED * delta)
	var arm := to - ROOT
	arm.z = minf(arm.z, -3.0) # назад, под брюхо, она не гнётся
	_at = ROOT + arm.limit_length(FAR)
	if arm.length() < NEAR:
		_at = ROOT + arm.normalized() * NEAR
	var tip := boat.to_global(_at)
	tip.y = maxf(tip.y, Map.floor_at(tip.x, tip.z) + 0.3)
	_at = boat.to_local(tip)
	_open = move_toward(_open, 0.1 if squeeze else 0.6, delta * 2.5)
	if squeeze and gap_to_box() < GRIP:
		_held = target
		_held.lift()
		_turn_to("home")


## Место в море под курсором: сам ящик, дно или точка на том же удалении, что клешня.
func _under(spot: Vector2) -> Vector3:
	var camera := boat.arm_camera
	var on_glass := spot * Vector2((camera.get_viewport() as SubViewport).size)
	var from := camera.project_ray_origin(on_glass)
	var way := camera.project_ray_normal(on_glass)
	var grip := target.grip()
	if (from + way * way.dot(grip - from)).distance_to(grip) < 1.5:
		return grip
	var far := from.distance_to(tip())
	for i in range(8, 60):
		var here := from + way * i * 0.4
		if here.y < Map.floor_at(here.x, here.z) + 0.4:
			return here
	return from + way * far


## Рука вытянута и ждёт игрока.
func ready_to_work() -> bool:
	return step == "work"


func tip() -> Vector3:
	return boat.to_global(_at)


func gap_to_box() -> float:
	return tip().distance_to(target.grip()) if target else INF


## Клешня с ящиком возвращается к шлюзу под носом.
func _bring_home(delta: float) -> void:
	_at = _at.move_toward(ROOT + Vector3(0, 1.0, -NEAR), delta * HOME_SPEED)
	_open = 0.15
	_held.hang(tip())
	if _at.distance_to(ROOT) < NEAR + 0.6:
		var id := _held.id
		_held.empty()
		_held = null
		stop()
		took.emit(id)


func _pose() -> void:
	var root := boat.to_global(ROOT)
	var claw := tip()
	global_position = root
	look_at(claw, boat.basis.y if absf((claw - root).normalized().y) < 0.99 else boat.basis.z)
	_slide.position.x = clampf(6.88 - root.distance_to(claw), -5.6, -1.0)
	_claw_a.rotation.z = _open
	_claw_b.rotation.z = -_open
	_work_light.global_position = claw + Vector3.UP * 1.5


## Камера руки смотрит на ящик и клешню и сама не двигается: всё движение на экране от игрока.
func _film() -> void:
	var from := boat.to_global(Vector3(-0.6, 1.0, -9.2))
	var look := (target.grip() if target and step != "home" else tip()) + Vector3.UP * 0.4
	if step == "home":
		look = boat.arm_camera.global_position - boat.arm_camera.global_basis.z * 10.0
	boat.arm_camera.global_transform = Transform3D(Basis.looking_at(look - from), from)
