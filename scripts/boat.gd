class_name Boat
extends CharacterBody3D
## Лодка снаружи: ход, корпус, батарея, реактор, тепло, камера и фара.

signal noticed(beast: String) ## животное почуяло лодку
signal grabbed(beast: String) ## животное вцепилось
signal damaged(amount: float, kind: String)
signal shocked
signal pulsed ## игрок послал импульс эха
signal sunk
signal lured(done: bool) ## приманка пошла или их больше нет

const SPEED: Array[float] = [5.2, 6.8, 8.4, 10.0] ## м/с для ступеней реактора 0..3
const HEAT: Array[float] = [6.0, 62.0, 105.0, 175.0] ## на сколько метров чувствуют тепло
const CHARGE: Array[float] = [-0.3, 0.15, 0.55, 1.1] ## заряд батареи, % в секунду
const SHOCK_COST := 18.0
const PULSE_COST := 3.0
const BOOST := 1.6 ## во сколько раз быстрее на рывке
const DRIFT_SPEED := 4.2 ## рубка без реактора, на аварийной батарее
const DOCK_SPEED := 3.5
const LURES := 3 ## сколько приманок помещается в трубу
const BOOST_COST := 2.5 ## % батареи в секунду
## Куда смотрит каждая из трёх камер: место на корпусе, поворот и наклон в градусах.
const EYES: Array[Dictionary] = [
	{ name = "ui_eye_bow", at = Vector3(0, 1.2, -9), turn = 0.0, tilt = -4.0 },
	{ name = "ui_eye_belly", at = Vector3(0, -2.8, -1), turn = 0.0, tilt = -24.0 },
	{ name = "ui_eye_stern", at = Vector3(0, 1.6, 9), turn = 180.0, tilt = -4.0 },
]

var reactor := 1
var heat := 1.0 ## 0..3, догоняет ступень реактора не сразу
var hull := 100.0
var _touching := 0.0 ## сколько секунд ещё считаем, что лодка трётся о камень
var battery := 80.0
var hidden := false ## лодка в тихом кармане
var netted := false
var piloted := false ## игрок сидит за экраном и держит управление
var cruise := false ## ход вперёд держится сам
var boosting := false
var leaks := 0 ## сколько пробоин сейчас течёт
var loud := 0.0 ## сколько секунд лодку ещё слышно после импульса
var trauma := 0.0 ## тряска, 0..1
var look := Vector2.ZERO ## куда игрок повернул камеру, в радианах
var eye := 0
var adrift := false ## осталась одна рубка: ни реактора, ни двух других модулей
var lures := 0
var cooling := false ## улучшения из архива
var big_battery := false
var dock := Vector3.INF ## куда лодка встаёт для работы манипулятором
var dock_at := Vector3.INF ## на что при этом смотрит

var _turn := 0.0
var _flicker := 0.0
var _lamp_power: float

@onready var head: Node3D = %Head
@onready var lamp: SpotLight3D = %Lamp
@onready var arc: OmniLight3D = %Arc
@onready var camera: Camera3D = %OutsideCamera


func _ready() -> void:
	# Свою лодку наружная камера не видит: корпус лежит на втором слое.
	for mesh: MeshInstance3D in $Lodka.find_children("*", "MeshInstance3D"):
		mesh.layers = 2
	_lamp_power = lamp.light_energy
	look_from(0)


func _unhandled_input(event: InputEvent) -> void:
	if not piloted:
		return
	for i in EYES.size():
		if event.is_action_pressed("answer_%d" % (i + 1)) and dock == Vector3.INF:
			look_from(i)
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look_by(Settings.aim(event.relative))
	elif event.is_action_pressed("lamp") and battery > 0.0:
		lamp.visible = not lamp.visible
	elif event.is_action_pressed("shock"):
		shock()
	elif dock != Vector3.INF:
		return
	elif event.is_action_pressed("pulse"):
		pulse()
	elif event.is_action_pressed("lure"):
		drop_lure()
	elif event.is_action_pressed("cruise"):
		cruise = not cruise


func _process(delta: float) -> void:
	if piloted:
		_look_by(Settings.stick_look(delta))
	trauma = maxf(trauma - delta * 0.8, 0.0)
	_flicker = maxf(_flicker - delta, 0.0)
	var base := EYES[eye]
	var shake := trauma * trauma * Settings.shake
	var t := Time.get_ticks_msec() * 0.001
	head.position = base.at + Vector3(0, sin(t * 0.7) * 0.08, 0)
	head.rotation = Vector3(
		deg_to_rad(base.tilt) + look.y + sin(t * 31.0) * 0.05 * shake,
		deg_to_rad(base.turn) + look.x + sin(t * 27.0) * 0.05 * shake,
		-_turn * 0.12 + sin(t * 0.55) * 0.012 + sin(t * 23.0) * 0.06 * shake)
	var weak := 0.55 if battery < 15.0 else 1.0
	lamp.light_energy = _lamp_power * weak * (randf_range(0.1, 0.9) if _flicker > 0.0 else 1.0)
	%Beam.visible = lamp.visible and _flicker == 0.0
	arc.light_energy = move_toward(arc.light_energy, 0.0, delta * 60.0)
	var depth := position.y - Map.floor_at(position.x, position.z)
	%Silt.emitting = depth < 7.0 and velocity.length() > 2.0
	%Silt.global_position = Vector3(position.x, position.y - depth + 0.5, position.z)
	%Wake.emitting = velocity.length() > 4.0


func _physics_process(delta: float) -> void:
	heat = move_toward(heat, reactor, delta * (0.5 if cooling and heat > reactor else 0.25))
	loud = maxf(loud - delta, 0.0)
	_touching = maxf(_touching - delta, 0.0)
	var charge := CHARGE[reactor]
	if adrift:
		charge = -0.05 - 0.02 * velocity.length() / DRIFT_SPEED
	if lamp.visible:
		charge -= 0.1
	spend(-charge * delta)
	if hull > 0.0 and leaks == 0 and not adrift:
		hull = minf(hull + 0.1 * delta, 100.0) # механик понемногу латает
	if battery == 0.0:
		lamp.visible = false
	var ahead := 0.0
	var rise := 0.0
	var want_turn := 0.0
	boosting = false
	if piloted and dock == Vector3.INF:
		ahead = Input.get_axis("back", "forward")
		if ahead < -0.1:
			cruise = false
		rise = Input.get_axis("down", "up")
		want_turn = Input.get_axis("right", "left")
		boosting = Input.is_action_pressed("boost") and battery > 0.0 and absf(ahead) > 0.1 and not adrift
	if cruise:
		ahead = maxf(ahead, 1.0)
	var top := DRIFT_SPEED if adrift else SPEED[reactor]
	if battery == 0.0:
		top = 1.5
	if boosting:
		top *= BOOST
		spend(BOOST_COST * delta)
	if netted:
		top *= 0.08
	# Не даём лодке самой зарыться в дно или лёд: у края её мягко отжимает.
	var ground := Map.floor_at(position.x, position.z)
	var gap_below := position.y - ground
	var gap_above := Map.ice_at(position.x, position.z) - position.y
	var ease_off := maxf(0.0, 1.0 - gap_below / 5.0) - maxf(0.0, 1.0 - gap_above / 5.0)
	var push := -basis.z * (ahead * top * (1.0 if ahead > 0.0 else 0.6))
	push.y = (rise * 5.0 * (0.15 if netted else 1.0)) + ease_off * 3.0
	if dock != Vector3.INF:
		push = ((dock - position) * 0.8).limit_length(DOCK_SPEED)
		var way := to_local(Vector3(dock_at.x, position.y, dock_at.z))
		want_turn = clampf(-atan2(way.x, -way.z) * 2.0, -1.0, 1.0)
	velocity = velocity.lerp(push, 1.0 - exp(-delta * (1.3 if push.length() > 0.1 else 0.9)))
	_turn = lerpf(_turn, want_turn * (0.15 if netted else 1.0), 1.0 - exp(-delta * 4.0))
	rotate_y(_turn * 0.75 * delta)
	var before := velocity
	move_and_slide()
	if get_slide_collision_count() > 0:
		var normal := get_slide_collision(0).get_normal()
		var blow := -before.dot(normal)
		# Больно только от удара с разгона. Пока лодка трётся о камень, корпус цел.
		if blow > 3.0 and _touching == 0.0:
			hurt(blow * 1.2, "stone")
			velocity += normal * 2.0
		_touching = 2.0
	_keep_inside()


func _keep_inside() -> void:
	var east := Map.END - 14.0 if adrift else Map.GATE.x - 14.0
	position.x = clampf(position.x, 10.0, east)
	position.z = clampf(position.z, 10.0, Map.data.depth - 10.0)
	if position.x > Map.LAKE.x - 66.0:
		var out := Vector2(position.x, position.z) - Map.LAKE
		out = out.limit_length(66.0)
		position.x = Map.LAKE.x + minf(out.x, 24.0) # дальше берег
		position.z = Map.LAKE.y + out.y
	elif position.x > Map.GATE.x:
		var middle := Map.lane(position.x)
		position.z = clampf(position.z, middle - 13.0, middle + 13.0)
	var top := Map.ice_at(position.x, position.z) - 2.0
	if position.x > Map.LAKE.x - 76.0:
		top = Map.SURFACE
	position.y = maxf(minf(position.y, top), Map.floor_at(position.x, position.z) + 1.5)


func surfaced() -> bool:
	return position.x > Map.LAKE.x - 76.0 and position.y > Map.SURFACE - 0.6


## Тратит заряд. Усиленной батареи хватает вдвое дольше.
func spend(amount: float) -> void:
	if amount > 0.0 and big_battery:
		amount /= 2.0
	battery = clampf(battery - amount, 0.0, 100.0)


## Горячий буй вбок от лодки: хищники идут на него вместо нас.
func drop_lure() -> void:
	if adrift:
		return
	if lures <= 0:
		lured.emit(false)
		return
	lures -= 1
	var lure := Lure.new()
	get_parent().add_child(lure)
	lure.launch(global_position - basis.y * 3.0, basis.x * 9.0 - basis.z * 5.0 + velocity)
	lured.emit(true)


## Остаётся одна рубка: прячем чужие модули и живём на батарее.
func lose_modules() -> void:
	adrift = true
	reactor = 0
	heat = 0.0
	cruise = false
	netted = false
	lamp.visible = false


## Переключает наружную камеру вместе с фарой: 0 нос, 1 брюхо, 2 корма.
func look_from(index: int) -> void:
	eye = index
	look = Vector2.ZERO


func heat_radius() -> float:
	var step := mini(int(heat), 2)
	var far := lerpf(HEAT[step], HEAT[step + 1], heat - step)
	return far * (1.5 if loud > 0.0 else 1.0) * (1.25 if boosting else 1.0)


## Картинка с наружной камеры, её показывают экраны внутри лодки.
func picture() -> Texture2D:
	return (%View as SubViewport).get_texture()


func shock() -> void:
	if battery < SHOCK_COST:
		return
	spend(SHOCK_COST)
	netted = false
	arc.light_energy = 40.0
	%Burst.restart()
	trauma = minf(trauma + 0.3, 1.0)
	shocked.emit()
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.stuck or beast.global_position.distance_to(global_position) < 30.0:
			beast.zap()


## Импульс эха: видно всё вокруг, но и нас слышно дальше.
func pulse() -> void:
	if battery < PULSE_COST:
		return
	spend(PULSE_COST)
	loud = 5.0
	pulsed.emit()


func hurt(amount: float, kind: String) -> void:
	if hull <= 0.0 or amount <= 0.0:
		return
	hull = maxf(hull - amount, 0.0)
	if kind:
		trauma = minf(trauma + 0.25 + amount * 0.02, 1.0)
		_flicker = 0.4 + amount * 0.03
		%Burst.restart()
		damaged.emit(amount, kind)
	if hull == 0.0:
		sunk.emit()


func _look_by(angle: Vector2) -> void:
	look.x = clampf(look.x - angle.x, -1.3, 1.3)
	look.y = clampf(look.y - angle.y, -0.9, 0.9)


## Модели снаружи: рубка (true) или два модуля, которые мы теряем (false).
func modules(cabin: bool) -> Node3D:
	return $Lodka if not cabin else null
