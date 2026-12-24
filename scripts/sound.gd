class_name Sound
extends Node
## Звуки лодки и приборов. Все лежат в папке sounds/, их делает tools/make_sounds.py.
## Звуки темноты вокруг ведёт dread.gd. Резких быть не должно: мягкое начало, глухая середина, эхо.
## Чтобы поставить свой звук, замени файл в sounds/ другим с тем же именем.

const HEARING := 90.0 ## с какого расстояния слышны щелчки хищника
const SILENT := -60.0
## Короткий звук: громкость и сколько у него разных записей, 0 значит одна.
const ONCE := {
	button = [-13.0, 3], step = [-17.0, 3], lever = [-10.0, 0], paper = [-14.0, 0], pencil = [-13.0, 0], seat = [-12.0, 0], photo = [-13.0, 0],
	tape = [-13.0, 0], beep = [-23.0, 0], click = [-16.0, 0], screen = [-18.0, 0], night = [-19.0, 0], zoom = [-17.0, 0], found = [-13.0, 0],
	chime = [-20.0, 0], blip = [-31.0, 0], contact = [-20.0, 0], bite = [-6.0, 2], stone = [-9.0, 2], shock = [-10.0, 0], roar = [-7.0, 0],
	jaws = [-3.0, 0], boom = [-4.0, 0], beat = [-10.0, 0], heart = [-3.0, 0], moan = [-7.0, 3],
	sun = [-7.0, 0], fall = [-7.0, 0], melt = [-9.0, 0], plunge = [-7.0, 0],
}

@export var boat: Boat
@export var inside: Interior

var _hum: AudioStreamPlayer
var _water: AudioStreamPlayer
var _hiss: AudioStreamPlayer
var _chase: AudioStreamPlayer ## гул погони
var _servo: AudioStreamPlayer ## мотор руки
var arm: Arm
var _once := {}
var _next_click := 1.0
var _next_beat := 0.0
var _next_beep := 0.0
var _next_ring := 3.0
var _silence := {} ## звук -> его обычная громкость


func _ready() -> void:
	_hum = _loop("hum", -13.0)
	_water = _loop("water", -14.0)
	_hiss = _loop("hiss", -60.0)
	_chase = _loop("chase", -60.0)
	_servo = _loop("servo", -60.0)
	for id: String in ONCE:
		var files := range(1, int(ONCE[id][1]) + 1).map(func(n: int) -> String: return "%s_%d" % [id, n]) if ONCE[id][1] else [id]
		_once[id] = _player(pick(files), ONCE[id][0])
	_once.creak = _player(pick(["groan_1", "groan_2", "groan_3"]), -15.0)
	boat.damaged.connect(func(_amount: float, kind: String) -> void: play(kind))
	boat.shocked.connect(play.bind("shock"))
	boat.noticed.connect(func(beast: String) -> void:
		if beast == "kochegar":
			play("roar", 0.02))


## Каждый раз играет одна из записей наугад.
static func pick(files: Array) -> AudioStreamRandomizer:
	var any := AudioStreamRandomizer.new()
	for file: String in files:
		any.add_stream(-1, load("res://sounds/%s.ogg" % file))
	return any


func stop(id: String) -> void:
	_once[id].stop()


func play(id: String, spread := 0.1) -> void:
	if _once.has(id):
		_once[id].pitch_scale = randf_range(1.0 - spread, 1.0 + spread)
		_once[id].play()


## Тот же звук, но издалека: чем дальше, тем тише.
func play_at(id: String, distance: float, hearing: float, fade := 34.0) -> void:
	if not _silence.has(id):
		_silence[id] = _once[id].volume_db
	if distance < hearing:
		_once[id].volume_db = _silence[id] - fade * distance / hearing
		play(id, 0.03)


func _process(delta: float) -> void:
	_hum.pitch_scale = 0.8 + boat.heat * 0.2 + boat.velocity.length() * 0.02
	# Лодка гудит тихо, чтобы стуки и стоны снаружи были слышны. В заставке её нет совсем.
	_hum.volume_db = -36.0 if boat.adrift or boat.battery == 0.0 else -25.0 + boat.heat * 3.0
	_water.volume_db = -27.0 + boat.velocity.length() * 1.6
	if not inside.awake:
		_hum.volume_db = -60.0
		_water.volume_db = -60.0
	_hiss.volume_db = -60.0 if boat.leaks == 0 else -22.0 + boat.leaks * 3.0
	var closest: Beast = null
	var gap := HEARING
	var chased := false
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.mode == "hunt":
			var far := beast.global_position.distance_to(boat.global_position)
			chased = chased or beast.hunting()
			if far < gap:
				gap = far
				closest = beast
	_chase.volume_db = move_toward(_chase.volume_db, -13.0 if chased else SILENT, delta * (22.0 if chased else 8.0))
	var working := arm and arm.moving
	_servo.volume_db = move_toward(_servo.volume_db, -21.0 if working else SILENT, delta * (260.0 if working else 120.0))
	_ring(delta)
	_clicks(delta, closest, 1.0 - gap / HEARING)
	_beeps(delta)
	_next_beat -= delta
	if _next_beat < 0.0 and boat.hull < 35.0 and boat.hull > 0.0:
		_next_beat = lerpf(0.55, 1.0, boat.hull / 35.0)
		play("beat", 0.02)


## Веха с чёрным ящиком тихо звенит, чем ближе, тем слышнее.
func _ring(delta: float) -> void:
	_next_ring -= delta
	if _next_ring > 0.0:
		return
	_next_ring = 4.0
	if boat.anchored or boat.adrift or not inside.awake:
		return
	var gap := BlackBox.RING
	for box: BlackBox in get_tree().get_nodes_in_group("boxes"):
		gap = minf(gap, box.global_position.distance_to(boat.global_position))
	if gap < BlackBox.RING:
		play_at("chime", gap, BlackBox.RING, 14.0)


## Датчики стен пищат, чем ближе камень, тем чаще.
func _beeps(delta: float) -> void:
	_next_beep -= delta
	var near: float = boat.walls.slice(0, 4).min()
	near = minf(near, boat.walls[4] * 2.0)
	if _next_beep > 0.0 or near > 0.75 or not inside.powered() or boat.dock != Vector3.INF or boat.hidden:
		return
	_next_beep = lerpf(0.34, 1.7, near)
	play("beep", 0.0)


## Хищники щёлкают: чем ближе, тем чаще, громче и тем лучше видно на эхо-экране.
func _clicks(delta: float, beast: Beast, near: float) -> void:
	_next_click -= delta
	if _next_click > 0.0:
		return
	_next_click = 0.3
	if beast:
		_once.click.volume_db = lerpf(-36.0, -17.0, near)
		play("click", 0.03)
		inside.echo.flash(beast.global_position, 0.25 + near * 0.6)
		_next_click = lerpf(2.6, 0.22, near)


func _player(stream: AudioStream, volume: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume
	player.max_polyphony = 3
	add_child(player)
	return player


## Звук, который идёт по кругу всё время, меняется только громкость.
func _loop(file: String, volume: float) -> AudioStreamPlayer:
	var stream: AudioStreamOggVorbis = load("res://sounds/%s.ogg" % file)
	stream.loop = true
	var player := _player(stream, volume)
	player.play()
	return player
