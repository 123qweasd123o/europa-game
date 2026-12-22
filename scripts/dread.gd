class_name Dread
extends Node3D
## Звуки темноты вокруг лодки: пузыри, капли, стоны корпуса, стуки снаружи, далёкие голоса.
## У каждого звука своё место, поэтому слышно, с какой стороны стучат. Здесь же тихая музыка.

## Звук: громкость, самая короткая и самая длинная пауза в секундах, откуда он идёт.
const NOISES := {
	bubbles = [-7.0, 7.0, 22.0, "hull"],
	drip = [-16.0, 9.0, 34.0, "cabin"],
	groan = [-3.0, 20.0, 55.0, "hull"],
	moan = [-5.0, 45.0, 120.0, "far"],
	knock = [-6.0, 55.0, 140.0, "hull"],
	scrape = [-9.0, 130.0, 280.0, "along"],
	breath = [-12.0, 220.0, 460.0, "behind"],
}
const FILES := { bubbles = 4, drip = 3, groan = 3, moan = 3, knock = 4, scrape = 0, breath = 0 }
const SAFE := ["bubbles", "drip"] ## что слышно в тихих местах
const MUSIC := -19.0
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
	_dark.volume_db = move_toward(_dark.volume_db, SILENT if calm else MUSIC, delta * 9.0)
	_quiet.volume_db = move_toward(_quiet.volume_db, MUSIC if calm else SILENT, delta * 9.0)
	if not inside.awake:
		return
	_tick(delta)
	var hurry := 1.0 if boat.lamp.visible or boat.night else 1.6 # без света страшнее
	for id: String in NOISES:
		_next[id] -= delta * hurry
		if _next[id] > 0.0:
			continue
		if (calm and not id in SAFE) or (id != "bubbles" and id != "drip" and busy.call()):
			_next[id] = randf_range(3.0, 8.0)
			continue
		_next[id] = randf_range(NOISES[id][1], NOISES[id][2])
		_sound(id)
	if _answer > 0.0:
		_answer -= delta
		if _answer <= 0.0:
			_voices.knock.position.x *= -1.0
			_voices.knock.play()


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
