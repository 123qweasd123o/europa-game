class_name Player
extends CharacterBody3D
## Игрок ходит внутри лодки. Лицо, пол и голос не показываем: герой молчит.

signal stepped

const WALK := 2.6
const RUN := 4.0

var frozen := false ## сидит в камере или смотрит финал

var trauma := 0.0
var _stride := 0.0
var _floor := 0.0

@onready var eyes: Camera3D = $Eyes


func _ready() -> void:
	_floor = position.y


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not frozen:
		_look_by(Settings.aim(event.relative))


func _physics_process(delta: float) -> void:
	var way := Vector2.ZERO
	if not frozen:
		way = Input.get_vector("left", "right", "forward", "back")
		_look_by(Settings.stick_look(delta))
	var pace := RUN if Input.is_action_pressed("boost") else WALK
	var walk := basis * Vector3(way.x, 0, way.y) * pace
	# Пол ровный, поэтому тяжести нет, а тело для столкновений начинается с высоты 0.6 м:
	# так игрок сам перешагивает пороги люков.
	velocity = velocity.lerp(walk, minf(delta * 12.0, 1.0))
	move_and_slide()
	position.y = _floor
	_sway(delta)


## Поворачивается к собеседнику. Взгляд чуть ниже лица, чтобы его не закрывало окно разговора.
func face(person: Node3D) -> void:
	var way := person.global_position - global_position
	var turn := rotation.y + angle_difference(rotation.y, atan2(-way.x, -way.z))
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "rotation:y", turn, 0.5)
	tween.tween_property(eyes, "rotation:x", -0.28, 0.5)


## Шаг, качка лодки и тряска от ударов.
func _sway(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	var before := _stride
	_stride += speed * delta * 1.6
	if int(before) != int(_stride):
		stepped.emit()
	var t := Time.get_ticks_msec() * 0.001
	var shake: float = trauma * trauma * Settings.shake
	trauma = maxf(trauma - delta * 0.7, 0.0)
	eyes.position.y = 1.62 + absf(sin(_stride * PI)) * 0.035 * minf(speed, 1.0)
	eyes.position.x = sin(t * 29.0) * 0.05 * shake
	eyes.rotation.z = sin(t * 0.5) * 0.012 + sin(t * 23.0) * 0.07 * shake


func _look_by(angle: Vector2) -> void:
	rotate_y(-angle.x)
	eyes.rotation.x = clampf(eyes.rotation.x - angle.y, -1.3, 1.3)
