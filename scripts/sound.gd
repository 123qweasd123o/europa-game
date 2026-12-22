class_name Sound
extends Node
## Все звуки игра собирает сама при запуске, звуковых файлов нет.
## Чтобы поставить свой звук, положи файл в проект и замени поток в _ready.

const RATE := 22050
const HEARING := 160.0 ## с какого расстояния слышны щелчки хищника

@export var boat: Boat

var _hum: AudioStreamPlayer
var _water: AudioStreamPlayer
var _click: AudioStreamPlayer
var _once := {}
var _next_click := 0.0


func _ready() -> void:
	_hum = _player(_loop(2.0, func(t: float) -> float:
		return 0.5 * sin(TAU * 41 * t) + 0.3 * sin(TAU * 62 * t) + 0.15 * sin(TAU * 123 * t)), -16.0)
	_water = _player(_loop(4.0, _murmur()), -14.0)
	_hum.play()
	_water.play()
	_click = _player(_shot(0.05, func(t: float) -> float:
		return sin(TAU * 1900 * t) * exp(-t * 110)), -12.0)
	_once = {
		bite = _player(_shot(1.3, func(t: float) -> float:
			return (randf_range(-0.5, 0.5) + sin(TAU * (90 - 45 * t) * t)) * exp(-t * 3.5)), -2.0),
		stone = _player(_shot(0.7, func(t: float) -> float:
			return (randf_range(-0.4, 0.4) + sin(TAU * 52 * t)) * exp(-t * 6)), -4.0),
		shock = _player(_shot(0.5, func(t: float) -> float:
			return randf_range(-1, 1) * signf(sin(TAU * 60 * t)) * exp(-t * 7)), -8.0),
		lever = _player(_shot(0.3, func(t: float) -> float:
			return (randf_range(-0.6, 0.6) + sin(TAU * 85 * t)) * exp(-t * 18)), -8.0),
	}
	boat.damaged.connect(func(_amount: float, kind: String) -> void: play(kind))
	boat.shocked.connect(play.bind("shock"))


func play(id: String) -> void:
	if _once.has(id):
		_once[id].pitch_scale = randf_range(0.9, 1.1)
		_once[id].play()


func _process(delta: float) -> void:
	_hum.pitch_scale = 0.8 + boat.heat * 0.2 + boat.velocity.length() * 0.02
	_hum.volume_db = -30.0 if boat.battery == 0.0 else -18.0 + boat.heat * 2.0
	_next_click -= delta
	if _next_click > 0.0:
		return
	# Хищники щёлкают: чем ближе, тем чаще и громче.
	var closest := HEARING
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.mode == "hunt":
			closest = minf(closest, beast.global_position.distance_to(boat.global_position))
	var near := 1.0 - closest / HEARING
	_next_click = 0.3
	if near > 0.0:
		_click.volume_db = lerpf(-34.0, -8.0, near)
		_click.play()
		_next_click = lerpf(1.8, 0.1, near)


func _player(stream: AudioStream, volume: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume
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


## Глухой шум воды: сумма медленных волн, которая без щелчка сходится за 4 секунды.
func _murmur() -> Callable:
	var waves: Array[Vector2] = []
	for i in 24:
		waves.append(Vector2(randi_range(90, 700) / 4.0, randf() * TAU))
	return func(t: float) -> float:
		var sum := 0.0
		for w in waves:
			sum += sin(TAU * w.x * t + w.y) * 14.0 / w.x
		return sum * 0.35
