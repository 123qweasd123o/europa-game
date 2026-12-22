class_name Beast
extends Node3D
## Одно животное. Поведение задаётся в data/world.json, раздел beasts:
## hunt охотится на тепло, ambush ждёт в засаде, net ловит сетью,
## walk бродит по дну, drift и school плавают рядом с домом.

const ACTIVE := 260.0 ## дальше этого от лодки животное спит

var id: String
var mode: String
var stuck := false ## присосалось к лодке

var _stats: Dictionary
var _boat: Boat
var _home: Vector3
var _target: Vector3
var _height: float
var _foot := 0.0
var _top := 1.0 ## сколько тела выше и ниже середины, чтобы не лезть в лёд и дно
var _belly := 1.0
var _rest := 0.0 ## сколько секунд ещё не нападает
var _stick_at: Vector3
var _hunting := false
var _away := Vector3.INF
var _players: Array[AnimationPlayer] = []


func setup(kind: String, stats: Dictionary, group: Dictionary, boat: Boat, rng: RandomNumberGenerator) -> void:
	id = kind
	_stats = stats
	_boat = boat
	mode = stats.mode
	_height = group.height
	for i in 10 if mode == "school" else 1:
		var model: Node3D = load("res://models/%s.glb" % kind).instantiate()
		model.rotation.y = -PI / 2 # в файлах головы смотрят в -X, в Godot вперёд это -Z
		if mode == "school":
			model.position = Vector3(rng.randfn(), rng.randfn() * 0.6, rng.randfn()) * 1.6
		add_child(model)
		if i == 0:
			var box := Map.bounds(model)
			_top = box.end.y
			_belly = -box.position.y
			_foot = _belly
		_players.append_array(model.find_children("*", "AnimationPlayer", true, false))
	var angle := rng.randf() * TAU
	var far: float = sqrt(rng.randf()) * group.spread
	_home = _settle(Vector3(group.x + cos(angle) * far, 0, group.z + sin(angle) * far))
	position = _home
	rotation.y = rng.randf() * TAU
	_target = _home
	visible = false


func _ready() -> void:
	add_to_group("beasts")
	_play("idle" if _stats.speed == 0 else "move")
	for player in _players:
		player.seek(randf() * 2.0)


func _physics_process(delta: float) -> void:
	var gap := global_position.distance_to(_boat.global_position)
	var awake := gap < ACTIVE
	if awake != visible:
		visible = awake
		for player in _players:
			player.active = awake
	if not awake:
		if position != _home:
			position = _home
			_hunting = false
		return
	_rest = maxf(_rest - delta, 0.0)
	if _away != Vector3.INF:
		_swim(_away, 26.0, delta)
		return
	if stuck and _warmest_lure():
		stuck = false
		_rest = 3.0
	if stuck:
		global_position = _boat.to_global(_stick_at)
		_boat.hurt(_stats.get("stick", 1.0) * delta, "")
		return
	match mode:
		"hunt": _hunt(delta, gap)
		"ambush", "net": _wait(delta, gap)
		_: _wander(delta, gap)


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


## Удар током: отпускает лодку и на время уходит.
func zap() -> void:
	stuck = false
	_rest = 14.0
	_hunting = false
	_target = _home
	_play("move" if _stats.speed > 0 else "idle")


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
			_boat.hurt(_stats.dmg, "bite")
			_rest = 6.0
		return
	var feels: float = _boat.heat_radius() * _stats.heat * (0.45 if behind(_boat.global_position) else 1.0)
	if _hunting and (gap > feels * 1.3 or _boat.hidden):
		_hunting = false
	elif not _hunting and _rest == 0.0 and gap < feels and not _boat.hidden:
		_hunting = true
		_boat.noticed.emit(id)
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
	if _stats.has("stick"):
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
	var flat := Vector2(position.x - _target.x, position.z - _target.z)
	if flat.length() < 3.0:
		var angle := randf() * TAU
		_target = _settle(_home + Vector3(cos(angle), 0, sin(angle)) * randf_range(0.3, 1.0) * _stats.get("far", 30.0))
	_swim(_target, _stats.speed * 0.6, delta)
	if _stats.has("dmg") and mode == "walk" and gap < _reach() and _rest == 0.0 and not _boat.hidden:
		_attack()
		_boat.hurt(_stats.dmg, "bite")
		_rest = 7.0


func _swim(to: Vector3, speed: float, delta: float) -> void:
	var way := to - position
	if way.length() < 0.5:
		return
	var level := Vector3(way.x, 0.0 if _height == 0.0 else clampf(way.y, -0.6 * way.length(), 0.6 * way.length()), way.z)
	if level.length() > 0.1:
		var facing := Basis.looking_at(level.normalized())
		basis = basis.orthonormalized().slerp(facing, minf(delta * 1.2, 1.0))
	position += way.normalized() * speed * delta
	var ground := Map.floor_at(position.x, position.z)
	if _height == 0.0:
		position.y = ground + _foot
	else:
		position.y = maxf(minf(position.y, Map.ice_at(position.x, position.z) - _top), ground + minf(3.0, _belly))


func _settle(point: Vector3) -> Vector3:
	point.x = clampf(point.x, 5.0, Map.data.width - 5.0)
	point.z = clampf(point.z, 5.0, Map.data.depth - 5.0)
	var ground := Map.floor_at(point.x, point.z)
	if _height == 0.0:
		point.y = ground + _foot
	else:
		point.y = maxf(minf(ground + _height, Map.ice_at(point.x, point.z) - _top), ground + _belly * 0.6)
	return point


func _reach() -> float:
	return _stats.get("reach", 0.0)


func _attack() -> void:
	_play("attack")
	for player in _players:
		player.queue("move" if _stats.speed > 0 else "idle")


func _play(clip: String) -> void:
	for player in _players:
		player.play(clip, 0.3)
