class_name Player
extends CharacterBody3D
## Игрок ходит внутри лодки. Лицо, пол и голос не показываем: герой молчит.

const WALK := 2.2

var frozen := false ## сидит в камере или смотрит финал

var _floor := 0.0

@onready var eyes: Camera3D = $Eyes


func _ready() -> void:
	_floor = position.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not frozen:
		rotate_y(-event.relative.x * 0.0025)
		eyes.rotation.x = clampf(eyes.rotation.x - event.relative.y * 0.0025, -1.3, 1.3)
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(delta: float) -> void:
	var way := Vector2.ZERO
	if not frozen:
		way = Input.get_vector("left", "right", "forward", "back")
	var walk := basis * Vector3(way.x, 0, way.y) * WALK
	# Пол ровный, поэтому тяжести нет, а тело для столкновений начинается с высоты 0.6 м:
	# так игрок сам перешагивает пороги люков.
	velocity = velocity.lerp(walk, minf(delta * 12.0, 1.0))
	move_and_slide()
	position.y = _floor
