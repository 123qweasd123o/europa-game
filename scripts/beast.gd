class_name Beast
extends Node3D
## Одно животное. Поведение задаётся в data/world.json, раздел beasts:
## hunt охотится на тепло (а с пометкой light ещё и на свет фары), ambush ждёт в засаде, net ловит сетью,
## walk бродит по дну, drift и school плавают рядом с домом.
## Тело появляется, только когда лодка рядом, и убирается, когда она уплыла: животных в океане две сотни,
## а видно из них десяток. Какой клип играть, решает _act(): плыть, гнаться, поворачивать, оглядываться.

const ACTIVE := 260.0 ## дальше этого от лодки животное спит
const SEEN := 105.0 ## дальше муть, поэтому его не рисуем и клипы не играем. Для великанов втрое больше
const PACE := 0.5 ## лодка медленная, поэтому и животные не спешат
const TURNING := 0.16 ## с какой скорости поворота, рад/с, играет клип turn_l или turn_r
const ONCE := ["attack", "attack_2", "hit", "look", "start", "turn_l", "turn_r", "wake", "grab", "roll", "coil"] ## эти клипы идут один раз, остальные по кругу
const NAP := 0.5 ## раз во сколько секунд проверяет, где лодка, то животное, что далеко
## Изгиб поверх клипа: ось из beast.gdshaderinc, сила, сколько волн на теле, скорость волны.
## У моделей с клипами turn_l и turn_r волна уже в клипах, им достаётся только дуга на повороте.
const BEND := {
	zev = [0, 0.25, 0.75, 2.2], petlya = [0, 0.47, 1.0, 5.0], viselnik = [2, 0.20, 0.7, 1.3], zhilec = [1, 0.11, 0.6, 1.2],
	sachok = [2, 0.17, 0.6, 0.9], hodulya = [2, 0.04, 0.5, 1.4], chistilshchik = [0, 0.12, 0.9, 1.6], kochegar = [0, 0.15, 0.6, 0.7],
	skrebun = [0, 0.10, 0.9, 2.4], hvat = [0, 0.25, 0.9, 3.2], plasch = [1, 0.25, 0.8, 1.7], grebnevik = [2, 0.15, 0.7, 1.4],
	kupol = [2, 0.25, 0.8, 1.2], fonariki = [2, 0.23, 0.7, 1.5], iney = [2, 0.20, 0.8, 1.1], pancirnik = [0, 0.07, 0.7, 1.2],
	ulitka = [0, 0.10, 0.8, 0.7], rachki = [1, 0.40, 0.8, 7.0],
}

const CROWD := 3 ## больше петель разом на лодке не помещается
const AFRAID := 60.0 ## столько секунд после разряда животное держится подальше
const GIANTS := ["zev", "viselnik", "kochegar", "hodulya"] ## рядом с ними фонарики гаснут

static var _kinds := {} ## вид -> модель, её габариты и клипы. Один раз на всю игру
static var _skins := {} ## материал модели -> такой же, но с изгибом
static var _last_birth := -1 ## в каком кадре собрали последнее тело: по одному за кадр, чтобы не дёргалось
var id: String
var mode: String
var stuck := false ## присосалось к лодке
var lit := 1.0 ## насколько ярко светится, 0..1

var _stats: Dictionary
var _boat: Boat
var _home: Vector3
var _target: Vector3
var _height: float
var _foot := 0.0
var _top := 1.0 ## сколько тела выше и ниже середины, чтобы не лезть в свод и дно
var _belly := 1.0
var _rest := 0.0 ## сколько секунд ещё не нападает
var _stick_at: Vector3
var _hunting := false
var _scared := 0.0 ## сколько секунд ещё удирает
var _halo: Node3D
var _next_look := randf()
var _dark := false
var _away := Vector3.INF
var _wave := randf() * TAU ## где сейчас волна на теле
var _curve := 0.0
var _parts: Array[MeshInstance3D] = []
var _players: Array[AnimationPlayer] = []
var _bodies: Array[Node3D] = []
var _places: Array[Vector3] = [] ## где в стае каждая рыбка
var _clip := "" ## что сейчас играет
var _mood := "" ## чем животное занято: из этого выбирается клип
var _next_variant := 0.0 ## через сколько секунд сменить клип на похожий
var _once := 0.0 ## сколько секунд ещё идёт клип, который нельзя перебить
var _spin := 0.0 ## как быстро поворачивает, рад/с, влево больше нуля
var _still := 0.0 ## сколько секунд ещё стоит на месте
var _next_glance := randf_range(5.0, 20.0) ## через сколько секунд захочет оглядеться
var _nap := 0.0
var _hungry := false ## остановилось поесть, а не отдохнуть


func setup(kind: String, stats: Dictionary, group: Dictionary, boat: Boat, rng: RandomNumberGenerator) -> void:
	id = kind
	_stats = stats
	_boat = boat
	mode = stats.mode
	_height = group.height
	for i in 10 if mode == "school" else 1:
		_places.append(Vector3(rng.randfn(), rng.randfn() * 0.6, rng.randfn()) * 1.6 if mode == "school" else Vector3.ZERO)
	var box: AABB = _kind(kind).box
	_top = box.end.y
	_belly = -box.position.y
	_foot = _belly
	var angle := rng.randf() * TAU
	var far: float = sqrt(rng.randf()) * group.spread
	_home = _settle(Vector3(group.x + cos(angle) * far, 0, group.z + sin(angle) * far))
	position = _home
	rotation.y = rng.randf() * TAU
	_target = _home
	visible = false


static func _kind(name: String) -> Dictionary:
	if not _kinds.has(name):
		var scene: PackedScene = load("res://models/%s.glb" % name)
		var model: Node3D = scene.instantiate()
		model.rotation.y = -PI / 2
		var clips := {}
		for player: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
			for clip in player.get_animation_list():
				clips[clip] = player.get_animation(clip).length
				player.get_animation(clip).loop_mode = Animation.LOOP_NONE if clip in ONCE else Animation.LOOP_LINEAR
		_kinds[name] = { scene = scene, box = Map.bounds(model), clips = clips }
		model.free()
	return _kinds[name]


## Собирает тело. В файлах головы смотрят в -X, в Godot вперёд это -Z.
func _dress() -> void:
	for place in _places:
		var model: Node3D = _kind(id).scene.instantiate()
		model.rotation.y = -PI / 2
		model.position = place
		add_child(model)
		_bodies.append(model)
		_soften(model)
		_players.append_array(model.find_children("*", "AnimationPlayer", true, false))
	_clip = ""
	_mood = ""
	_once = 0.0
	_act(0.0)
	for player in _players:
		player.speed_scale = randf_range(0.9, 1.1)
		player.seek(randf() * player.current_animation_length)
	for part in _parts:
		part.set_instance_shader_parameter("lit", lit)


func _undress() -> void:
	for model in _bodies:
		model.queue_free()
	_bodies.clear()
	_parts.clear()
	_players.clear()


## Своё свечение: лампа, пока лодка рядом, и ореол, который видно издалека.
func shine(glow: Glow) -> void:
	var light: Array = _stats.get("shine", [])
	if light.is_empty():
		return
	var colour := Color(String(light[0]))
	glow.add(self, Vector3(0, minf(_top, 6.0) + 0.6, -minf(_top, 4.0)), colour, light[1] * 20.0, light[2])
	_halo = Glow.halos(PackedVector3Array([Vector3.ZERO]), PackedColorArray([Color(colour, 0.9)]), PackedFloat32Array([light[3]]))
	add_child(_halo)


## Фонарики гаснут все разом, когда рядом кто-то большой.
func _look_around(delta: float) -> void:
	_next_look -= delta
	if _next_look < 0.0:
		_next_look = 0.6
		_dark = get_tree().get_nodes_in_group("beasts").any(func(other: Beast) -> bool:
			return other.id in GIANTS and other.global_position.distance_to(global_position) < 60.0)
	var before := lit
	lit = move_toward(lit, 0.0 if _dark else 1.0, delta * 1.5)
	if lit != before:
		_halo.visible = lit > 0.5
		for part in _parts:
			part.set_instance_shader_parameter("lit", lit)


## Только модель для заставки: само не плавает, никого не ищет.
func pose(kind: String) -> void:
	id = kind
	_stats = { speed = 1.0 }
	_places = [Vector3.ZERO]


func sway(delta: float) -> void:
	_flex(delta)
	_act(delta)


func _ready() -> void:
	if _boat:
		add_to_group("beasts")
	else:
		set_physics_process(false)
		_dress()


func _physics_process(delta: float) -> void:
	_nap -= delta
	if _nap > 0.0:
		return
	var gap := global_position.distance_to(_boat.global_position)
	var sight := SEEN * (3.0 if id == "kochegar" else 1.35)
	var awake := gap < maxf(ACTIVE, sight + 20.0)
	var near := gap < sight
	if near and _bodies.is_empty() and _last_birth != Engine.get_physics_frames():
		_last_birth = Engine.get_physics_frames()
		_dress()
	near = near and not _bodies.is_empty()
	if near != visible:
		visible = near
		for player in _players:
			player.active = near
	if not awake:
		_nap = NAP * randf_range(0.8, 1.2)
		if not _bodies.is_empty():
			_undress()
		if position != _home:
			position = _home
			_hunting = false
		return
	if near:
		_flex(delta)
		_act(delta)
	_rest = maxf(_rest - delta, 0.0)
	_scared = maxf(_scared - delta, 0.0)
	_still = maxf(_still - delta, 0.0)
	if near and id == "fonariki" and _halo:
		_look_around(delta)
	if _away != Vector3.INF:
		_swim(_away, 26.0, delta)
		return
	if stuck and _warmest_lure():
		stuck = false
		_rest = 3.0
	if stuck:
		global_position = _boat.to_global(_stick_at)
		_boat.blame(id)
		_boat.hurt(_stats.get("stick", 1.0) * delta, "")
		return
	match mode:
		"hunt": _hunt(delta, gap)
		"ambush", "net": _wait(delta, gap)
		_: _wander(delta, gap)


## Меняет материалы модели на гибкие. Одинаковые животные делят их между собой.
func _soften(model: Node3D) -> void:
	var bend: Array = BEND[id].duplicate()
	if _kind(id).clips.has("turn_l"):
		bend[1] = 0.0
	var body := Map.bounds(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var plain := mesh.mesh.surface_get_material(0) as StandardMaterial3D
		if not _skins.has(plain):
			var soft := ShaderMaterial.new()
			var glass := plain.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
			soft.shader = load("res://shaders/beast_glass.gdshader" if glass else "res://shaders/beast.gdshader")
			soft.set_shader_parameter("skin", plain.albedo_texture)
			soft.set_shader_parameter("colour", plain.albedo_color)
			if plain.emission_enabled:
				soft.set_shader_parameter("shine", plain.emission_texture)
				soft.set_shader_parameter("shine_power", plain.emission_energy_multiplier)
			soft.set_shader_parameter("axis", bend[0])
			soft.set_shader_parameter("amount", bend[1])
			soft.set_shader_parameter("waves", bend[2])
			soft.set_shader_parameter("half_length", maxf(-body.position.y, 0.5) if bend[0] == 2 else body.size.x * 0.5)
			_skins[plain] = soft
		mesh.set_surface_override_material(0, _skins[plain])
		mesh.extra_cull_margin = body.size.length() * 0.3
		_parts.append(mesh)


## Волна по телу бежит всё время, на охоте чаще. Каждая рыбка в стае сдвинута по-своему.
func _flex(delta: float) -> void:
	_wave = fmod(_wave + delta * BEND[id][3] * (1.8 if _hunting or _away != Vector3.INF else 1.0), TAU * 100.0)
	_curve = lerpf(_curve, 0.0, minf(delta * 0.8, 1.0))
	for i in _parts.size():
		_parts[i].set_instance_shader_parameter("beat", _wave + (floorf(i / 5.0) * 1.7 if mode == "school" else 0.0))
		_parts[i].set_instance_shader_parameter("curve", _curve)


## Может ли это животное навредить лодке.
func dangerous() -> bool:
	return mode in ["hunt", "ambush", "net"]


## Слепая зона: сзади животное чует тепло вдвое хуже.
func behind(point: Vector3) -> bool:
	return basis.z.normalized().dot((point - global_position).normalized()) > 0.5


func hunting() -> bool:
	return _hunting


## Уйти в точку и больше не возвращаться: так Брудер бросается за реактором.
func chase_away(point: Vector3) -> void:
	stuck = false
	_hunting = false
	_away = point


func go_home() -> void:
	_away = Vector3.INF
	position = _home


## Удар током: отпускает лодку, удирает и минуту не возвращается.
func zap() -> void:
	stuck = false
	_rest = AFRAID
	_scared = 9.0
	_hunting = false
	var away := global_position - _boat.global_position
	_target = _settle(global_position + (away.normalized() if away.length() > 0.5 else Vector3.RIGHT) * 75.0)
	_show("start" if _has("start") else "hit")


func _hunt(delta: float, gap: float) -> void:
	var lure := _warmest_lure()
	if lure:
		_hunting = false
		if position.distance_to(lure.global_position) > _reach() * 0.7:
			_swim(lure.global_position, _stats.speed, delta)
		return
	if id == "kochegar" and _boat.global_position.x > Map.GATE.x - 42.0 and not _boat.hidden:
		if _rest == 0.0: # вход в Рубикон он сторожит даже от холодной лодки
			_boat.noticed.emit(id)
			_attack()
			_boat.blame(id)
			_boat.hurt(_stats.dmg, "bite")
			_rest = 6.0
		return
	var feels: float = _boat.heat_radius() * _stats.heat * (0.45 if behind(_boat.global_position) else 1.0)
	var dazzled: bool = _stats.get("light", false) and _boat.glaring(global_position)
	if dazzled and gap > feels:
		feels = gap + 1.0 # тепла ещё не чует, зато видит фару
	if _hunting and (gap > feels * 1.3 or _boat.hidden):
		_hunting = false
	elif not _hunting and _rest == 0.0 and gap < feels and not _boat.hidden:
		_hunting = true
		_boat.noticed.emit(id)
		if dazzled:
			_boat.dazzled.emit(id)
	if not _hunting:
		_wander(delta, gap)
		return
	if gap < _reach():
		_bite()
		return
	_swim(_boat.global_position, _stats.speed, delta)


## Приманка греет сильнее лодки, поэтому хищник выбирает её.
func _warmest_lure() -> Node3D:
	for lure: Node3D in get_tree().get_nodes_in_group("lures"):
		if lure.global_position.distance_to(global_position) < Lure.REACH:
			return lure
	return null


func _bite() -> void:
	_attack()
	_hunting = false
	_boat.blame(id)
	if _stats.has("stick"):
		if get_tree().get_nodes_in_group("beasts").filter(func(other: Beast) -> bool: return other.stuck).size() >= CROWD:
			_rest = 15.0 # места нет, плавает рядом
			return
		stuck = true
		var side := Vector3.RIGHT.rotated(Vector3.FORWARD, randf() * TAU)
		_stick_at = side * 3.2 + Vector3.BACK * randf_range(-3.0, 5.0)
		look_at(_boat.to_global(_stick_at - side), Vector3.UP if absf(side.y) < 0.9 else Vector3.RIGHT)
		_boat.grabbed.emit(id)
	else:
		_boat.hurt(_stats.dmg, "bite")
		_rest = 9.0
		_target = _home


func _wait(delta: float, gap: float) -> void:
	if _boat.hidden or _rest > 0.0 or gap > _reach():
		return
	_boat.blame(id)
	if mode == "net":
		if not _boat.netted:
			_attack()
			_boat.netted = true
			_boat.grabbed.emit(id)
		_boat.hurt(_stats.dmg * delta, "")
	elif _boat.heat > 0.1:
		_attack()
		_boat.hurt(_stats.dmg, "bite")
		_rest = 6.0


func _wander(delta: float, gap: float) -> void:
	if _still > 0.0 and _scared == 0.0: # остановилось: ест, отдыхает или смотрит на лодку
		if _clip == "look":
			_face(_boat.global_position - position, delta * 0.7)
		return
	_next_glance -= delta
	if _next_glance < 0.0:
		_next_glance = randf_range(9.0, 26.0)
		if mode != "school" and gap < 60.0 and _stats.speed > 0:
			_hungry = randf() < 0.5
			_still = _show("look" if randf() < 0.75 or not _has("roll") else "roll") if gap < 40.0 and randf() < 0.6 else randf_range(3.0, 8.0)
	var flat := Vector2(position.x - _target.x, position.z - _target.z)
	if flat.length() < 3.0:
		var angle := randf() * TAU
		_target = _settle(_home + Vector3(cos(angle), 0, sin(angle)) * randf_range(0.3, 1.0) * _stats.get("far", 30.0))
	_swim(_target, _stats.speed * (1.6 if _scared > 0.0 else 0.6), delta)
	if _stats.has("dmg") and mode == "walk" and gap < _reach() and _rest == 0.0 and not _boat.hidden:
		_attack()
		_boat.blame(id)
		_boat.hurt(_stats.dmg, "bite")
		_rest = 7.0


func _swim(to: Vector3, speed: float, delta: float) -> void:
	var way := to - position
	if way.length() < 0.5:
		return
	var level := Vector3(way.x, 0.0 if _height == 0.0 else clampf(way.y, -0.6 * way.length(), 0.6 * way.length()), way.z)
	if level.length() > 0.1:
		_face(level, delta)
	# Плывёт рывками, в такт волне, и только туда, куда повёрнут.
	var stroke := 0.75 + 0.5 * maxf(sin(_wave), 0.0)
	var ahead := way.normalized().lerp(-basis.z, 0.0 if _height == 0.0 else 0.6)
	position += ahead * speed * PACE * stroke * delta
	var ground := Map.floor_at(position.x, position.z)
	if _height == 0.0:
		position.y = lerpf(position.y, ground + _foot, minf(delta * 3.0, 1.0)) # по уступам шагает, а не прыгает
	else:
		var rock := Map.rock_at(position.x, position.z)
		var bottom := rock.x + minf(3.0, _belly)
		if position.y < bottom: # впереди скала: всплываем вдоль неё
			position.y = minf(position.y + maxf(speed, 3.0) * delta * 2.0, bottom)
		position.y = maxf(minf(position.y, rock.y - _top), ground + minf(3.0, _belly))


## Поворачивает к way. Куда поворачивает, туда же выгибается тело.
func _face(way: Vector3, delta: float) -> void:
	var to := way.normalized()
	if absf(to.y) > 0.98:
		return
	var side := basis.x.dot(to)
	_curve = lerpf(_curve, clampf(side * 1.4, -1.1, 1.1), minf(delta * 1.5, 1.0))
	var before := basis.z
	basis = basis.orthonormalized().slerp(Basis.looking_at(to), minf(delta * 0.8, 1.0))
	if delta > 0.0:
		_spin = lerpf(_spin, before.signed_angle_to(basis.z, Vector3.UP) / delta, minf(delta * 3.0, 1.0))


func _settle(point: Vector3) -> Vector3:
	point.x = clampf(point.x, 5.0, Map.data.width - 5.0)
	point.z = clampf(point.z, 5.0, Map.data.depth - 5.0)
	var ground := Map.floor_at(point.x, point.z) if _height == 0.0 else Map.rock_at(point.x, point.z).x
	if _height == 0.0:
		point.y = ground + _foot
	else:
		point.y = maxf(minf(ground + _height, Map.roof_at(point.x, point.z) - _top), ground + _belly * 0.6)
	return point


func _reach() -> float:
	return _stats.get("reach", 0.0)


func _attack() -> void:
	_show("grab" if id == "kochegar" and randf() < 0.5 else "attack")


## Что сейчас делает тело. У каждого дела несколько похожих клипов, они сменяют друг друга,
## а если клипа у вида нет, берётся замена попроще.
func _act(delta: float) -> void:
	_spin = lerpf(_spin, 0.0, minf(delta * 1.5, 1.0))
	_once -= delta
	_next_variant -= delta
	if _once > 0.0:
		return
	if stuck:
		_do("stick", ["stick", "attack", "move"])
	elif _away != Vector3.INF or _hunting:
		_do("fast", ["fast", "move"])
	elif _scared > 0.0:
		_do("flee", ["flee", "fast", "move"])
	elif _stats.speed == 0:
		_do("idle", ["idle"])
	elif _still > 0.0:
		_do("rest", ["feed", "rest", "idle", "move"] if _hungry else ["rest", "idle", "move"])
	elif absf(_spin) > TURNING and _clip != "turn_l" and _clip != "turn_r" and _has("turn_l"):
		_show("turn_l" if _spin > 0.0 else "turn_r")
	else:
		_do("move", ["move"])


func _has(clip: String) -> bool:
	return _kind(id).clips.has(clip)


## Включает первый из клипов, который есть у этого вида, или его второй и третий вариант.
func _do(mood: String, clips: Array) -> void:
	if mood == _mood and _next_variant > 0.0:
		return
	_mood = mood
	_next_variant = randf_range(5.0, 13.0)
	for clip: String in clips:
		if _has(clip):
			_play(_variant(clip))
			return


## clip, clip_2 или clip_3, что найдётся.
func _variant(clip: String) -> String:
	var all := [clip, clip, clip + "_2", clip + "_3"].filter(_has)
	return all.pick_random()


func _play(clip: String) -> void:
	if clip == _clip:
		return
	_clip = clip
	for player in _players:
		player.play(clip, 0.5)


## Клип, который играет один раз до конца. Возвращает, сколько он длится.
func _show(clip: String) -> float:
	if not _has(clip) or _players.is_empty():
		return 0.0
	_clip = _variant(clip)
	_mood = ""
	for player in _players:
		player.play(_clip, 0.2)
		player.seek(0.0)
	_once = _kind(id).clips[_clip] - 0.25
	return _once
