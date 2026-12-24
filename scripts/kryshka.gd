class_name Kryshka
extends Node3D
## Та, что живёт над скалами. Пока лодка плывёт между ними, её не видно. Поднимешься выше, самописец
## предупредит, потом наверху пройдёт огромная тень, а если не уйти вниз, она разворачивается и глотает лодку.
## Всё движение лежит в клипе hunt модели: её начало координат это лодка, нос смотрит в -Z.

signal warned(step: int) ## 1 нас видно, 2 она рядом
signal began ## она уже рядом, сейчас всё случится
signal turned ## она поворачивает к нам
signal closing ## пасть вот-вот закроется
signal swallowed ## пасть закрылась

const MODEL := "res://models/kryshka.glb"
const NOTICE := [26.0, 11.0] ## секунд до нападения: чуть выше скал и намного выше
const FORGET := 9.0 ## секунд внизу, чтобы она потеряла интерес
const SHADOW := 0.45 ## на этой доле терпения проходит тень
## Секунды клипа hunt: разворачивается к нам, начинает закрывать пасть (звук jaws бьёт через 1,3 с), пасть закрыта.
const TURN := 5.2
const CLOSE := 9.9
const SHUT := 11.5

var seen := 0.0 ## насколько нас заметили, 0..1
var hunting := false

var _boat: Boat
var _scene: PackedScene
var _said := 0
var _shadow: Node3D ## проходит вдали
var _beast: Node3D ## нападает
var _step := 0 ## что из нападения уже случилось: 1 повернула, 2 закрывает пасть, 3 всё
var _glow := OmniLight3D.new()


func setup(boat: Boat) -> void:
	_boat = boat
	_scene = load(MODEL)
	_glow.light_color = Color(0.55, 0.9, 0.8)
	_glow.omni_range = 60.0
	_glow.light_energy = 0.0
	add_child(_glow)


## Пока лодка на виду, терпение кончается. watching это можно ли вообще нападать сейчас.
func watch(delta: float, watching: bool) -> void:
	if hunting:
		return
	if watching and _boat.above > 0.0:
		seen += delta / lerpf(NOTICE[0], NOTICE[1], clampf(_boat.above / 30.0, 0.0, 1.0))
		if _said < 1:
			_said = 1
			warned.emit(1)
		if _said < 2 and seen > SHADOW:
			_said = 2
			_pass_by()
			warned.emit(2)
		if seen >= 1.0:
			_attack()
	else:
		seen = maxf(seen - delta / FORGET, 0.0)
		if seen == 0.0:
			_said = 0


## Тень проплывает далеко впереди и выше, видно только её огни.
func _pass_by() -> void:
	_shadow = _scene.instantiate()
	add_child(_shadow)
	var nose := Vector3(-_boat.global_basis.z.x, 0, -_boat.global_basis.z.z).normalized()
	var side := nose.cross(Vector3.UP)
	var from := _boat.global_position + nose * 120.0 - side * 130.0 + Vector3.UP * 26.0
	_shadow.look_at_from_position(from, from + side)
	_play(_shadow, "drift", true)
	var way := create_tween()
	way.tween_property(_shadow, "global_position", from + side * 260.0, 26.0)
	way.tween_callback(_drop_shadow)


func _drop_shadow() -> void:
	if is_instance_valid(_shadow):
		_shadow.queue_free()
	_shadow = null


func _attack() -> void:
	hunting = true
	_step = 0
	_drop_shadow()
	_beast = _scene.instantiate()
	add_child(_beast)
	_beast.global_transform = Transform3D(Basis(Vector3.UP, _boat.rotation.y), _boat.camera.global_position)
	_play(_beast, "hunt", false)
	_glow.global_position = _beast.to_global(Vector3(0, 10, -26))
	began.emit()


func _process(delta: float) -> void:
	if not hunting or not _beast:
		return
	var player := _player(_beast)
	var now := player.current_animation_position if player.is_playing() else SHUT
	_glow.light_energy = lerpf(3.0, 16.0, now / SHUT)
	if now > TURN and _step < 1:
		_step = 1
		turned.emit()
	if now > CLOSE and _step < 2:
		_step = 2
		closing.emit()
	if now >= SHUT and _step < 3: # модель остаётся вокруг лодки: на экране нутро пасти
		_step = 3
		_glow.light_energy = 0.0
		swallowed.emit()


## Всё сначала: после гибели или загрузки.
func forget() -> void:
	seen = 0.0
	_said = 0
	hunting = false
	_glow.light_energy = 0.0
	_drop_shadow()
	if _beast:
		_beast.queue_free()
		_beast = null


func _player(model: Node3D) -> AnimationPlayer:
	return model.find_children("*", "AnimationPlayer", true, false)[0]


func _play(model: Node3D, clip: String, round: bool) -> void:
	var player := _player(model)
	var film := player.get_animation(clip)
	film.loop_mode = Animation.LOOP_LINEAR if round else Animation.LOOP_NONE
	player.play(clip)
