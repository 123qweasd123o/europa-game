class_name Boat
extends CharacterBody3D
## Лодка снаружи: ход, корпус, батарея, реактор, тепло, фара и три камеры.
## Клавиш у неё нет. Что нажато на пульте, сюда передаёт game.gd: drive, steer, lift.

signal noticed(beast: String) ## животное почуяло лодку
signal grabbed(beast: String) ## животное вцепилось
signal damaged(amount: float, kind: String)
signal shocked
signal sunk
signal overheated ## трансформатор не выдержал третьей мощности
signal dazzled(beast: String) ## животное увидело фару
signal blinded ## на ночное зрение не хватило заряда
signal lured(done: bool) ## приманка пошла или их больше нет

const SPEED: Array[float] = [1.2, 1.9, 2.8, 3.9] ## м/с для ступеней реактора 0..3
const HEAT: Array[float] = [6.0, 42.0, 80.0, 140.0] ## на сколько метров чувствуют тепло
const CHARGE: Array[float] = [0.0, 0.12, 0.3, 0.6] ## заряд батареи, % в секунду
const SHOCK_COST := 18.0
const STRAIN := 80.0 ## столько секунд трансформатор держит третью мощность
const REST := 35.0 ## а столько секунд остывает на меньшей
const LAMP_COST := 0.12 ## % в секунду
const NIGHT_COST := 1.1 ## полной батареи хватает на полторы минуты: глянул и выключил
const NIGHT_LOW := 12.0 ## при таком заряде ночное зрение гаснет само, чтобы хватило доплыть
const GLARE := 95.0 ## с какого расстояния видят фару те, кто идёт на свет. Сбоку и сзади вдвое ближе
const ZOOM := [74.0, 34.0] ## угол носовой камеры: обычный и вблизи
const DRIFT_SPEED := 2.7 ## реактор мёртв, плывём на батарее
const DOCK_SPEED := 3.6
const RISE_SPEED := 2.4
const TURN_SPEED := 0.3
const LURES := 3 ## сколько приманок помещается в трубу
const SENSOR := 13.0 ## с какого расстояния пищат датчики стен

var drive := 0.0 ## 1 вперёд, -1 назад
var steer := 0.0 ## 1 влево, -1 вправо
var lift := 0.0 ## 1 вверх, -1 вниз
var reactor := 1
var heat := 1.0 ## 0..3, догоняет ступень реактора не сразу
var hull := 100.0
var battery := 80.0
var hidden := false ## лодка в тихом кармане
var netted := false
var foe := "" ## кто ударил последним, помним сорок секунд
var _foe_left := 0.0
var leaks := 0 ## сколько пробоин сейчас течёт
var strain := 0.0 ## перегрев трансформатора, 0..1
var anchored := false ## стоит как вкопанная, пока работает рука
var trauma := 0.0 ## тряска, 0..1
var night := false ## ночное зрение: видит дальше фары, и его никто не замечает
var zoomed := false ## камера приблизила
var adrift := false ## реактор мёртв
var lures := 0
var cooling := false ## улучшения из ящиков
var big_battery := false
var dock := Vector3.INF ## куда лодка встаёт для работы манипулятором
var dock_at := Vector3.INF ## на что при этом смотрит
var above := 0.0 ## на сколько метров поднялись над укрытием скал, меньше нуля значит прячут
var walls: Array[float] = [1.0, 1.0, 1.0, 1.0, 1.0] ## датчики 0..1: нос, корма, левый борт, правый, дно

var _turn := 0.0
var _flicker := 0.0
var _touching := 0.0 ## сколько секунд ещё считаем, что лодка трётся о камень
var _lamp_power: float
var _near := 1.0
var _night := 0.0 ## насколько ночное зрение уже разгорелось
var _probe := 0

@onready var head: Node3D = %Head
@onready var lamp: SpotLight3D = %Lamp
@onready var arc: OmniLight3D = %Arc
@onready var camera: Camera3D = %BowCamera ## её видно на большом экране
@onready var arm_camera: Camera3D = %ArmCamera
@onready var window: Camera3D = %WindowCamera ## вид из окошек


func _ready() -> void:
	# Свою лодку камеры не видят: корпус лежит на втором слое.
	for mesh: MeshInstance3D in %Hull.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 2
	_lamp_power = lamp.light_energy


func _process(delta: float) -> void:
	trauma = maxf(trauma - delta * 0.8, 0.0)
	_flicker = maxf(_flicker - delta, 0.0)
	var shake := trauma * trauma * Settings.shake
	var t := Time.get_ticks_msec() * 0.001
	head.rotation = Vector3(-0.07 + sin(t * 31.0) * 0.05 * shake, sin(t * 27.0) * 0.05 * shake,
		-_turn * 0.2 + sin(t * 0.55) * 0.012 + sin(t * 23.0) * 0.06 * shake)
	var weak := 0.55 if battery < 15.0 else 1.0
	_near = lerpf(_near, lerpf(0.22, 1.0, walls[0]), minf(delta * 3.0, 1.0)) # у самой скалы фара приглушается, чтобы не слепить
	lamp.light_energy = _lamp_power * weak * _near * (randf_range(0.1, 0.9) if _flicker > 0.0 else 1.0)
	%Beam.visible = lamp.visible and _flicker == 0.0
	%SideLight.visible = lamp.visible
	var ahead := -basis.z
	RenderingServer.global_shader_parameter_set("haze_way", Vector4(ahead.x, ahead.y, ahead.z, weak if lamp.visible else 0.0))
	_night = move_toward(_night, float(night), delta * 1.8)
	RenderingServer.global_shader_parameter_set("night", _night)
	%Infra.visible = _night > 0.0
	%Infra.light_energy = _night * 150.0
	arc.light_energy = move_toward(arc.light_energy, 0.0, delta * 60.0)
	camera.fov = lerpf(camera.fov, ZOOM[int(zoomed)], minf(delta * 3.0, 1.0))
	var depth := position.y - Map.floor_at(position.x, position.z)
	%Silt.emitting = depth < 7.0 and velocity.length() > 1.0
	%Silt.global_position = Vector3(position.x, position.y - depth + 0.5, position.z)
	%Wake.emitting = velocity.length() > 2.0


func _physics_process(delta: float) -> void:
	heat = move_toward(heat, reactor, delta * (0.4 if cooling and heat > reactor else 0.2))
	_foe_left -= delta
	if _foe_left < 0.0:
		foe = ""
	_touching = maxf(_touching - delta, 0.0)
	var charge := CHARGE[reactor]
	if adrift:
		charge = -0.04 - 0.03 * velocity.length() / DRIFT_SPEED
	if lamp.visible:
		charge -= LAMP_COST
	if night:
		charge -= NIGHT_COST
	spend(-charge * delta)
	if battery == 0.0:
		lamp.visible = false
	if night and battery < NIGHT_LOW:
		night = false
		blinded.emit()
	_heat_up(delta)
	above = position.y - Map.limit_at(position.x, position.z)
	_sense()
	if anchored:
		velocity = Vector3.ZERO
		_turn = 0.0
		return
	var ahead := drive if dock == Vector3.INF else 0.0
	var want_turn := steer
	var top := DRIFT_SPEED if adrift else SPEED[reactor]
	if battery == 0.0:
		top = SPEED[0]
	if netted:
		top *= 0.08
	# У самого дна и под сводом лодку мягко отжимает.
	var gap_below := position.y - Map.floor_at(position.x, position.z)
	var gap_above := Map.roof_at(position.x, position.z) - position.y
	var ease_off := maxf(0.0, 1.0 - gap_below / 5.0) - maxf(0.0, 1.0 - gap_above / 5.0)
	var push := -basis.z * (ahead * top * (1.0 if ahead > 0.0 else 0.6))
	push.y = lift * RISE_SPEED * (0.15 if netted else 1.0) + ease_off * 3.0
	if dock != Vector3.INF:
		push = ((dock - position) * 0.9).limit_length(DOCK_SPEED)
		var way := to_local(Vector3(dock_at.x, position.y, dock_at.z))
		want_turn = clampf(-atan2(way.x, -way.z) * 2.2, -1.0, 1.0)
	# Лодка тяжёлая: разгоняется и останавливается несколько секунд.
	velocity = velocity.lerp(push, 1.0 - exp(-delta * (1.2 if dock != Vector3.INF else 0.35)))
	velocity.y = lerpf(velocity.y, push.y, 1.0 - exp(-delta * 0.9))
	_turn = lerpf(_turn, want_turn * (0.15 if netted else 1.0), 1.0 - exp(-delta * 1.4))
	rotate_y(_turn * TURN_SPEED * (2.0 if dock != Vector3.INF else 1.0) * delta) # у ящика помогают боковые винты
	var before := velocity
	move_and_slide()
	if get_slide_collision_count() > 0:
		var normal := get_slide_collision(0).get_normal()
		var blow := -before.dot(normal)
		# Больно только от удара с разгона. Пока лодка трётся о камень, корпус цел.
		if blow > 1.4 and _touching == 0.0:
			hurt(blow * 3.0, "stone")
			velocity += normal * 1.2
		_touching = 2.0
	_keep_inside()


## Третья мощность греет трансформатор, с фарой и ночным зрением быстрее. На меньшей он остывает.
func _heat_up(delta: float) -> void:
	if reactor < 3:
		strain = maxf(strain - delta / REST, 0.0)
		return
	strain += delta / STRAIN * (1.0 + 0.35 * float(lamp.visible) + 0.6 * float(night)) * (0.7 if cooling else 1.0)
	if strain >= 1.0:
		strain = 0.6
		overheated.emit()


## Встала ли лодка на место у ящика и перестала ли качаться.
func docked() -> bool:
	var way := to_local(Vector3(dock_at.x, position.y, dock_at.z))
	return dock != Vector3.INF and position.distance_to(dock) < 0.9 and velocity.length() < 0.4 and absf(atan2(way.x, -way.z)) < 0.07


## Датчики стен: по одному лучу за кадр, чтобы ничего не стоило.
func _sense() -> void:
	_probe = (_probe + 1) % walls.size()
	var way: Vector3 = [-basis.z, basis.z, -basis.x, basis.x, Vector3.DOWN][_probe]
	var start: float = [8.0, 8.0, 1.8, 1.8, 1.8][_probe]
	var from := position + way * start
	var ray := PhysicsRayQueryParameters3D.create(from, from + way * SENSOR)
	ray.exclude = [get_rid()]
	var found := get_world_3d().direct_space_state.intersect_ray(ray)
	walls[_probe] = from.distance_to(found.position) / SENSOR if found else 1.0


func _keep_inside() -> void:
	position.x = clampf(position.x, 10.0, Map.END - 14.0 if adrift else Map.GATE.x - 14.0)
	position.z = clampf(position.z, 10.0, Map.data.depth - 10.0)
	if position.x > Map.LAKE.x - 66.0:
		var out := Vector2(position.x, position.z) - Map.LAKE
		out = out.limit_length(66.0)
		position.x = Map.LAKE.x + minf(out.x, 24.0) # дальше берег
		position.z = Map.LAKE.y + out.y
	elif position.x > Map.GATE.x:
		var middle := Map.lane(position.x)
		position.z = clampf(position.z, middle - 13.0, middle + 13.0)
	var top := Map.roof_at(position.x, position.z) - 2.0
	if position.x > Map.LAKE.x - 76.0:
		top = Map.SURFACE
	position.y = maxf(minf(position.y, top), Map.floor_at(position.x, position.z) + 1.5)


func surfaced() -> bool:
	return position.x > Map.LAKE.x - 76.0 and position.y > Map.SURFACE - 0.6


## Глубина от поверхности льда в метрах, как на приборе.
func depth() -> int:
	return roundi(Map.DEEP - position.y)


## Курс в градусах по часовой стрелке, 0 это север карты.
func course() -> int:
	return posmod(roundi(-rad_to_deg(rotation.y)), 360)


func course_to(x: float, z: float) -> int:
	return posmod(roundi(rad_to_deg(atan2(x - position.x, position.z - z))), 360)


## Тратит заряд. Усиленной батареи хватает вдвое дольше.
func spend(amount: float) -> void:
	if amount > 0.0 and big_battery:
		amount /= 2.0
	var last := minf(battery, 3.0) if adrift else 0.0 # на последних процентах лодка доползёт всегда
	battery = clampf(battery - amount, last, 100.0)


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


## Реактор погас навсегда, живём на батарее.
func lose_reactor() -> void:
	adrift = true
	reactor = 0
	heat = 0.0
	netted = false
	lamp.visible = false


## С какого расстояния нас чуют. Зависит от мощности реактора, над скалами заметнее.
func heat_radius() -> float:
	var step := mini(int(heat), 2)
	return lerpf(HEAT[step], HEAT[step + 1], heat - step) * (1.6 if above > 0.0 else 1.0)


## Фара и ночное зрение работают по очереди: на свету чувствительный глаз слепнет.
func switch_lamp() -> void:
	lamp.visible = not lamp.visible
	night = false


func switch_night() -> void:
	if not night and battery < NIGHT_LOW:
		blinded.emit()
		return
	night = not night
	lamp.visible = false


## Видно ли из этой точки свет фары.
func glaring(point: Vector3) -> bool:
	if not lamp.visible or hidden:
		return false
	var way := point - global_position
	return way.length() < GLARE * (1.0 if way.normalized().dot(-global_basis.z) > 0.6 else 0.5)


## Камеры рисуют море, только пока на них смотрят.
func watch(view: String, on: bool) -> void:
	(get_node("%" + view) as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED


func picture(view := "BowView") -> Texture2D:
	return (get_node("%" + view) as SubViewport).get_texture()


func shock() -> bool:
	if battery < SHOCK_COST:
		return false
	spend(SHOCK_COST)
	netted = false
	arc.light_energy = 40.0
	%Burst.restart()
	trauma = minf(trauma + 0.3, 1.0)
	shocked.emit()
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.stuck or beast.global_position.distance_to(global_position) < (60.0 if beast.id == "petlya" else 30.0):
			beast.zap()
	return true


func blame(beast: String) -> void:
	foe = beast
	_foe_left = 40.0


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
