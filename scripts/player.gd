class_name Player
extends Node3D
## Игрок ходит внутри лодки. Столкновений с вещами нет: ходить можно только внутри
## прямоугольников пола из data/boat.json, поэтому застрять негде.

signal stepped

const WALK := 1.9
const FOV := 75.0
const PAN := Vector2(0.34, 0.32) ## насколько голова поворачивается за курсором, пока сидим, рад

var frozen := false ## меню, лист в руках или финал
var seated := false ## сидим у экрана, мышь свободна
var steady := false ## взгляд держит рычаг, мышь двигает его, а не голову
var trauma := 0.0

var _floor: Array[Rect2] = []
var _velocity := Vector2.ZERO
var _stride := 0.0
var _home := Transform3D.IDENTITY ## где были глаза до того, как мы сели
var _from := Transform3D.IDENTITY ## откуда глаза едут к новому месту
var _seat := Transform3D.IDENTITY ## где глаза, пока сидим
var _seat_fov := FOV
var _settle := 0.0 ## 0 ещё стоим, 1 уже сели
var _pan := Vector2.ZERO ## куда повёрнута голова сидя, -1..1

@onready var eyes: Camera3D = $Eyes


func _ready() -> void:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/boat.json"))
	for r: Array in plan.walk:
		_floor.append(Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1]))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and _free():
		_look_by(Settings.aim(event.relative))


func _process(delta: float) -> void:
	trauma = maxf(trauma - delta * 0.7, 0.0)
	if seated:
		_sit_still(delta)
		return
	eyes.fov = move_toward(eyes.fov, FOV, delta * 40.0)
	var way := Vector2.ZERO
	if _free():
		way = Input.get_vector("left", "right", "forward", "back")
		_look_by(Settings.stick_look(delta))
	var turned := basis * Vector3(way.x, 0, way.y)
	_velocity = _velocity.lerp(Vector2(turned.x, turned.z) * WALK, minf(delta * 9.0, 1.0))
	walk(_velocity * delta)
	_sway(delta)


func _free() -> bool:
	return not frozen and not seated and not steady


## Шаг. Если точка вышла за пол, берём ближайшую на полу: вдоль стен игрок скользит,
## а у проёма его само подводит к середине.
func walk(step: Vector2) -> void:
	var here := Vector2(position.x, position.z)
	var there := _on_floor(here + step)
	if step.length() > 0.0001 and there.distance_to(here) < step.length() * 0.5:
		var way := step.normalized()
		for room in _floor:
			var door := _nearest(room, here)
			var gap := here.distance_to(door)
			if gap < 0.7 and (_nearest(room, door + way * 0.4) - door).dot(way) > 0.2:
				there = _on_floor(here + (door - here).limit_length(step.length()) + way * 0.001)
				break
	position.x = there.x
	position.z = there.y


func _on_floor(point: Vector2) -> Vector2:
	var best := point
	var closest := INF
	for room in _floor:
		var inside := _nearest(room, point)
		if inside.distance_to(point) < closest:
			closest = inside.distance_to(point)
			best = inside
	return best


func _nearest(room: Rect2, point: Vector2) -> Vector2:
	return point.clamp(room.position, room.end)


## Садится перед экраном. Мышь становится свободной, голова поворачивается за ней.
func sit(at: Transform3D, fov := FOV, at_once := false) -> void:
	if not seated:
		_home = eyes.transform
	seated = true
	_from = eyes.transform
	_seat = global_transform.affine_inverse() * at
	_seat_fov = fov
	_settle = 1.0 if at_once else 0.0
	_pan = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func stand() -> void:
	if not seated:
		return
	seated = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	eyes.transform = _home


func _sit_still(delta: float) -> void:
	_settle = move_toward(_settle, 1.0, delta * 1.3)
	var screen := eyes.get_viewport().get_visible_rect().size
	var stick := Settings.stick_look(delta)
	if stick != Vector2.ZERO:
		eyes.get_viewport().warp_mouse(eyes.get_viewport().get_mouse_position() + stick * screen.y * 0.35)
	if not steady and not frozen:
		var spot := (eyes.get_viewport().get_mouse_position() / screen * 2.0 - Vector2.ONE).clampf(-1.0, 1.0)
		_pan = _pan.lerp(spot * _settle, 1.0 - exp(-delta * 3.5))
	var t := Time.get_ticks_msec() * 0.001
	var shake: float = trauma * trauma * Settings.shake
	var turn := Basis.from_euler(Vector3(-_pan.y * PAN.y + sin(t * 27.0) * 0.03 * shake, -_pan.x * PAN.x, sin(t * 0.5) * 0.008 + sin(t * 23.0) * 0.05 * shake))
	eyes.transform = _from.interpolate_with(_seat, smoothstep(0.0, 1.0, _settle)) * Transform3D(turn, Vector3.ZERO)
	eyes.fov = lerpf(eyes.fov, _seat_fov, minf(delta * 3.0, 1.0))


## Куда игрок показывает: середина взгляда или курсор мыши, если она свободна.
func pointing() -> Vector3:
	if seated:
		return eyes.project_ray_normal(eyes.get_viewport().get_mouse_position())
	return -eyes.global_basis.z


## Шаг, качка лодки и тряска от ударов.
func _sway(delta: float) -> void:
	var speed := _velocity.length()
	var before := _stride
	_stride += speed * delta * 1.5
	if int(before) != int(_stride):
		stepped.emit()
	var t := Time.get_ticks_msec() * 0.001
	var shake: float = trauma * trauma * Settings.shake
	eyes.position.y = 1.56 + absf(sin(_stride * PI)) * 0.03 * minf(speed, 1.0)
	eyes.position.x = sin(t * 29.0) * 0.05 * shake
	eyes.rotation.z = sin(t * 0.5) * 0.012 + sin(t * 23.0) * 0.07 * shake


func _look_by(angle: Vector2) -> void:
	rotate_y(-angle.x)
	eyes.rotation.x = clampf(eyes.rotation.x - angle.y, -1.3, 1.3)
