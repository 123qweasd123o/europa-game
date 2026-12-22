class_name Dread
extends Node3D
## Звуки темноты вокруг лодки: пузыри, капли, стоны корпуса, стуки снаружи, далёкие голоса.
## У каждого звука своё место, поэтому слышно, с какой стороны стучат. Здесь же музыка.
## Страшное звучит редко и никогда подряд, иначе к нему привыкаешь. Пока играет музыка биома, его нет совсем.

## Звук: громкость, самая короткая и самая длинная пауза в секундах, откуда он идёт.
const NOISES := {
	bubbles = [-9.0, 18.0, 50.0, "hull"],
	drip = [-17.0, 20.0, 60.0, "cabin"],
	groan = [-3.0, 70.0, 170.0, "hull"],
	moan = [-5.0, 160.0, 380.0, "far"],
	knock = [-6.0, 200.0, 460.0, "hull"],
	scrape = [-9.0, 420.0, 900.0, "along"],
	breath = [-12.0, 700.0, 1400.0, "behind"],
}
const FILES := { bubbles = 4, drip = 3, groan = 3, moan = 3, knock = 4, scrape = 0, breath = 0 }
const SAFE := ["bubbles", "drip"] ## что слышно в тихих местах
const PAUSE := [45.0, 90.0] ## столько секунд тишины после каждого страшного звука
const MUSIC := -21.0 ## тихий гул темноты и тихих мест
const BIOME := -11.0 ## музыка биома
const AGAIN := [260.0, 430.0] ## через сколько секунд она вернётся, если остаться в биоме
const SETTLE := 4.0 ## сколько секунд надо пробыть в новом биоме, чтобы она началась
const SILENT := -60.0
const REACTOR := Vector3(0, 0.9, 3.1)

@export var boat: Boat
@export var inside: Interior
@export var player: Player

var busy := Callable() ## идёт ли сейчас запись, чтобы её не перебивать

var _voices := {}
var _next := {}
var _answer := 0.0 ## через сколько секунд стук повторится с другого борта
var _dark: AudioStreamPlayer
var _quiet: AudioStreamPlayer
var _biome := AudioStreamPlayer.new()
var _song := "" ## чья музыка сейчас
var _coming := "" ## куда вплыли
var _here := 0.0 ## сколько секунд уже там
var _next_song := 0.0
var _hush := 20.0 ## сколько секунд ещё нельзя пугать
var _geiger := AudioStreamPlayer3D.new()


func _ready() -> void:
	for id: String in NOISES:
		var files := [id] if FILES[id] == 0 else range(1, FILES[id] + 1).map(func(n: int) -> String: return "%s_%d" % [id, n])
		_voices[id] = _voice(Sound.pick(files), NOISES[id][0])
		_next[id] = NOISES[id][1] * randf_range(0.6, 1.6)
	_geiger = _voice(load("res://sounds/geiger.ogg"), -22.0)
	_geiger.position = REACTOR
	_geiger.max_polyphony = 6
	_dark = _music("dark")
	_quiet = _music("quiet")
	_biome.volume_db = SILENT
	add_child(_biome)


func _voice(stream: AudioStream, volume: float) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.stream = stream
	voice.volume_db = volume
	voice.unit_size = 5.0
	voice.max_db = 3.0
	voice.panning_strength = 1.6
	voice.attenuation_filter_cutoff_hz = 20500.0
	add_child(voice)
	return voice


func _music(id: String) -> AudioStreamPlayer:
	var stream: AudioStreamOggVorbis = load("res://sounds/%s.ogg" % id)
	stream.loop = true
	var music := AudioStreamPlayer.new()
	music.stream = stream
	music.volume_db = SILENT
	add_child(music)
	music.play()
	return music


func _process(delta: float) -> void:
	var calm := boat.hidden or boat.surfaced()
	var singing := _biome.playing and _biome.volume_db > -30.0
	_dark.volume_db = move_toward(_dark.volume_db, SILENT if calm or singing else MUSIC, delta * 9.0)
	_quiet.volume_db = move_toward(_quiet.volume_db, MUSIC if calm and not singing else SILENT, delta * 9.0)
	if not inside.awake:
		return
	_tick(delta)
	_sing(delta)
	_hush = maxf(_hush - delta, 25.0 if singing else 0.0)
	var hurry := 1.0 if boat.lamp.visible or boat.night else 1.6 # без света страшнее
	for id: String in NOISES:
		_next[id] -= delta * hurry
		if _next[id] > 0.0:
			continue
		if not id in SAFE and (calm or _hush > 0.0 or busy.call()):
			_next[id] = randf_range(6.0, 25.0)
			continue
		if not id in SAFE:
			_hush = randf_range(PAUSE[0], PAUSE[1])
		_next[id] = randf_range(NOISES[id][1], NOISES[id][2])
		_sound(id)
	if _answer > 0.0:
		_answer -= delta
		if _answer <= 0.0:
			_voices.knock.position.x *= -1.0
			_voices.knock.play()


## Вплыли в новый биом: один раз звучит его музыка, потом надолго тишина. Погоня её обрывает.
func _sing(delta: float) -> void:
	var id: String = Map.zone_at(boat.position.x).music
	if boat.surfaced():
		id = "m_lake"
	if id != _coming:
		_coming = id
		_here = 0.0
	_here += delta
	_next_song -= delta
	var chased := get_tree().get_nodes_in_group("beasts").any(func(beast: Beast) -> bool: return beast.hunting() or beast.stuck)
	if chased:
		_next_song = maxf(_next_song, 60.0)
	var leaving := chased or (_song != _coming and _here > SETTLE)
	_biome.volume_db = move_toward(_biome.volume_db, SILENT if leaving else BIOME, delta * (16.0 if leaving else 5.0))
	if _biome.playing and _biome.volume_db > SILENT:
		return
	_biome.stop()
	if chased or busy.call() or _here < SETTLE or (_song == _coming and _next_song > 0.0):
		return
	_song = _coming
	_next_song = randf_range(AGAIN[0], AGAIN[1])
	_biome.stream = load("res://sounds/%s.ogg" % _song)
	_biome.volume_db = -26.0
	_biome.play()


func _sound(id: String) -> void:
	var voice: AudioStreamPlayer3D = _voices[id]
	var side := -1.0 if randf() < 0.5 else 1.0
	match NOISES[id][3]:
		"hull": voice.position = Vector3(side * 1.9, randf_range(0.4, 2.2), randf_range(-4.5, 4.5))
		"cabin": voice.position = Vector3(side * 1.1, 0.2, randf_range(-3.0, 3.0))
		"far": voice.position = Vector3(side * 4.0, randf_range(-1.0, 3.0), randf_range(-4.0, 4.0))
		"behind": voice.position = to_local(player.eyes.global_position + player.eyes.global_basis.z * 0.9)
		"along":
			voice.position = Vector3(side * 1.8, 1.5, -5.0)
			create_tween().tween_property(voice, "position:z", 5.0, 5.0)
	voice.play()
	if id == "knock":
		player.trauma = maxf(player.trauma, 0.18)
		inside.flicker(0.25)
		if randf() < 0.4:
			_answer = randf_range(4.0, 6.5)
	elif id == "scrape":
		inside.flicker(0.6)


## Дозиметр у реактора: чем ближе и чем горячее, тем чаще трещит.
func _tick(delta: float) -> void:
	if boat.adrift:
		return
	var gap := (global_transform * REACTOR).distance_to(player.eyes.global_position)
	var near := clampf(1.0 - (gap - 0.8) / 3.6, 0.0, 1.0)
	if randf() < delta * near * near * (3.0 + boat.heat * 7.0):
		_geiger.pitch_scale = randf_range(0.9, 1.1)
		_geiger.play()
