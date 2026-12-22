class_name Sound
extends Node
## Звуки лодки и приборов. Короткие собираются прямо здесь при запуске, остальные лежат
## в папке sounds/, их делает tools/make_sounds.py. Звуки темноты вокруг ведёт dread.gd.
## Чтобы поставить свой звук, замени файл в sounds/ другим с тем же именем.

const RATE := 22050
const HEARING := 160.0 ## с какого расстояния слышны щелчки хищника

@export var boat: Boat
@export var inside: Interior

var _hum: AudioStreamPlayer
var _water: AudioStreamPlayer
var _hiss: AudioStreamPlayer
var _dread: AudioStreamPlayer
var _once := {}
var _next_click := 1.0
var _next_creak := 12.0
var _next_beat := 0.0
var _next_beep := 0.0
var _silence := {} ## звук -> его обычная громкость


func _ready() -> void:
	_hum = _player(_loop(2.0, func(t: float) -> float:
		return 0.5 * sin(TAU * 41 * t) + 0.3 * sin(TAU * 62 * t) + 0.15 * sin(TAU * 123 * t)), -16.0)
	_water = _player(_loop(4.0, _murmur(90, 700, 14.0)), -14.0)
	_hiss = _player(_loop(1.0, _murmur(1500, 6000, 500.0)), -60.0)
	_dread = _player(_loop(4.0, func(t: float) -> float:
		return (sin(TAU * 27.5 * t) + 0.7 * sin(TAU * 29.0 * t) + 0.3 * sin(TAU * 58.25 * t)) * 0.45), -60.0)
	for loop: AudioStreamPlayer in [_hum, _water, _hiss, _dread]:
		loop.play()
	_add("click", 0.05, -12.0, func(t: float) -> float: return sin(TAU * 1900 * t) * exp(-t * 110))
	_add("bite", 1.3, -2.0, func(t: float) -> float:
		return (randf_range(-0.5, 0.5) + sin(TAU * (90 - 45 * t) * t)) * exp(-t * 3.5))
	_add("stone", 0.7, -4.0, func(t: float) -> float:
		return (randf_range(-0.4, 0.4) + sin(TAU * 52 * t)) * exp(-t * 6))
	_add("shock", 0.5, -8.0, func(t: float) -> float:
		return randf_range(-1, 1) * signf(sin(TAU * 60 * t)) * exp(-t * 7))
	_add("lever", 0.3, -8.0, func(t: float) -> float:
		return (randf_range(-0.6, 0.6) + sin(TAU * 85 * t)) * exp(-t * 18))
	_add("photo", 0.18, -8.0, func(t: float) -> float:
		return randf_range(-1, 1) * (exp(-t * 90) + (exp(-(t - 0.09) * 90) if t > 0.09 else 0.0)))
	_add("found", 0.9, -12.0, func(t: float) -> float:
		return (sin(TAU * 520 * t) + (sin(TAU * 780 * t) if t > 0.14 else 0.0)) * 0.5 * exp(-t * 5))
	_add("step", 0.12, -20.0, func(t: float) -> float:
		return (randf_range(-0.5, 0.5) + sin(TAU * 95 * t)) * exp(-t * 45))
	_add("button", 0.09, -10.0, func(t: float) -> float:
		return (randf_range(-0.5, 0.5) + sin(TAU * 240 * t)) * exp(-t * 70))
	_add("beep", 0.09, -24.0, func(t: float) -> float: return signf(sin(TAU * 880 * t)) * 0.5 * exp(-t * 12))
	_add("paper", 0.35, -16.0, func(t: float) -> float: return randf_range(-1, 1) * sin(PI * t / 0.35) * (0.4 + 0.6 * sin(t * 60)))
	_add("tape", 1.1, -14.0, func(t: float) -> float:
		return (randf_range(-0.3, 0.3) + (sin(TAU * 160 * t) if t < 0.06 else 0.0)) * (1.0 if t < 0.1 else 0.35) * (1.1 - t))
	_add("heart", 1.4, 0.0, func(t: float) -> float:
		return clampf(sin(TAU * 34 * t) * (exp(-t * 7) + (0.8 * exp(-(t - 0.42) * 7) if t > 0.42 else 0.0)) * 1.5, -1, 1))
	_add("screen", 0.6, -18.0, func(t: float) -> float:
		return (randf_range(-0.4, 0.4) * exp(-t * 14) + 0.3 * sin(TAU * (200 + 2400 * t) * t)) * exp(-t * 6))
	_add("beat", 0.4, -8.0, func(t: float) -> float:
		return sin(TAU * 48 * t) * (exp(-t * 26) + (0.7 * exp(-(t - 0.18) * 26) if t > 0.18 else 0.0)))
	_add("night", 1.1, -20.0, func(t: float) -> float: # заряжается трубка ночного зрения
		return sin(TAU * (900 + 2600 * (1.0 - exp(-t * 2.2))) * t) * 0.35 * minf(t * 8.0, 1.0) * exp(-t * 2.4) + randf_range(-0.12, 0.12) * exp(-t * 9))
	_add("roar", 4.0, -4.0, func(t: float) -> float:
		return (sin(TAU * (38 - 3 * t) * t + 2.0 * sin(TAU * 5.5 * t)) + randf_range(-0.15, 0.15)) * sin(PI * t / 4.0))
	_add("boom", 4.0, 0.0, func(t: float) -> float:
		return clampf((randf_range(-0.8, 0.8) + 1.6 * sin(TAU * (44 - 5 * t) * t)) * exp(-t * 1.1), -1, 1))
	_take("creak", ["groan_1", "groan_2", "groan_3"], -13.0)
	_take("moan", ["moan_1", "moan_2", "moan_3"], -5.0)
	_take("blip", ["blip"], -30.0)
	_take("contact", ["contact"], -17.0)
	_take("zoom", ["zoom"], -16.0)
	_take("seat", ["seat"], -10.0)
	_take("pencil", ["pencil"], -10.0)
	for id: String in ["sun", "fall", "melt", "plunge"]:
		_take(id, [id], -6.0)
	boat.damaged.connect(func(_amount: float, kind: String) -> void: play(kind))
	boat.shocked.connect(play.bind("shock"))
	boat.noticed.connect(func(beast: String) -> void:
		if beast == "kochegar":
			play("roar", 0.02))


## Звук из файлов: каждый раз играет один из них наугад.
func _take(id: String, files: Array, volume: float) -> void:
	_once[id] = _player(Sound.pick(files), volume)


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
func play_at(id: String, distance: float, hearing: float) -> void:
	if not _silence.has(id):
		_silence[id] = _once[id].volume_db
	if distance < hearing:
		_once[id].volume_db = _silence[id] - 34.0 * distance / hearing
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
	_dread.volume_db = move_toward(_dread.volume_db, -10.0 if chased else -60.0, delta * (30.0 if chased else 8.0))
	_clicks(delta, closest, 1.0 - gap / HEARING)
	_beeps(delta)
	_next_creak -= delta
	if _next_creak < 0.0:
		_next_creak = randf_range(14.0, 40.0)
		play("creak", 0.35)
	_next_beat -= delta
	if _next_beat < 0.0 and boat.hull < 35.0 and boat.hull > 0.0:
		_next_beat = lerpf(0.55, 1.0, boat.hull / 35.0)
		play("beat", 0.02)


## Датчики стен пищат, чем ближе камень, тем чаще.
func _beeps(delta: float) -> void:
	_next_beep -= delta
	var near: float = boat.walls.slice(0, 4).min()
	near = minf(near, boat.walls[4] * 2.0)
	if _next_beep > 0.0 or near > 0.75 or not inside.powered() or boat.dock != Vector3.INF or boat.hidden:
		return
	_next_beep = lerpf(0.16, 1.5, near)
	play("beep", 0.0)


## Хищники щёлкают: чем ближе, тем чаще, громче и тем лучше видно на эхо-экране.
func _clicks(delta: float, beast: Beast, near: float) -> void:
	_next_click -= delta
	if _next_click > 0.0:
		return
	_next_click = 0.3
	if beast:
		_once.click.volume_db = lerpf(-34.0, -8.0, near)
		play("click", 0.03)
		inside.echo.wave(beast.global_position, 0.25 + near * 0.6)
		_next_click = lerpf(1.8, 0.1, near)


func _add(id: String, length: float, volume: float, wave: Callable) -> void:
	_once[id] = _player(_shot(length, wave), volume)


func _player(stream: AudioStream, volume: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume
	player.max_polyphony = 3
	add_child(player)
	return player


func _loop(length: float, wave: Callable) -> AudioStreamWAV:
	var stream := _shot(length, wave)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = int(length * RATE)
	return stream


func _shot(length: float, wave: Callable) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	var count := int(length * RATE)
	bytes.resize(count * 2)
	for i in count:
		bytes.encode_s16(i * 2, int(clampf(wave.call(float(i) / RATE), -1.0, 1.0) * 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream


## Шум из суммы волн с целым числом колебаний на круг, поэтому он зацикливается без щелчка.
func _murmur(low: int, high: int, weight: float) -> Callable:
	var waves: Array[Vector2] = []
	for i in 24:
		waves.append(Vector2(randi_range(low, high) / 4 if low < 1000 else randi_range(low, high), randf() * TAU))
	return func(t: float) -> float:
		var sum := 0.0
		for w in waves:
			sum += sin(TAU * w.x * t + w.y) * weight / w.x
		return sum * 0.35
