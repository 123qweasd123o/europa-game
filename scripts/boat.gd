class_name Boat
extends CharacterBody3D
## Лодка снаружи: ход, корпус, батарея, реактор и тепло.

signal noticed(beast: String) ## животное почуяло лодку
signal grabbed(beast: String) ## животное вцепилось
signal damaged(amount: float, kind: String)
signal shocked
signal sunk

const SPEED: Array[float] = [5.2, 6.6, 8.1, 9.5] ## м/с для ступеней реактора 0..3
const HEAT: Array[float] = [6.0, 62.0, 105.0, 175.0] ## на сколько метров чувствуют тепло
const CHARGE: Array[float] = [-0.3, 0.15, 0.55, 1.1] ## заряд батареи, % в секунду
const SHOCK_COST := 18.0
## Куда смотрит каждая из трёх камер: место на корпусе, поворот и наклон в градусах.
const EYES: Array[Dictionary] = [
	{ name = "Нос", at = Vector3(0, 1.2, -9), turn = 0.0, tilt = -6.0 },
	{ name = "Брюхо", at = Vector3(0, -2.8, -1), turn = 0.0, tilt = -26.0 },
	{ name = "Корма", at = Vector3(0, 1.6, 9), turn = 180.0, tilt = -6.0 },
]

var reactor := 1
var heat := 1.0 ## 0..3, догоняет ступень реактора не сразу
var hull := 100.0
var battery := 80.0
var hidden := false ## лодка в тихом кармане
var netted := false
var piloted := false ## игрок сидит в камере и держит управление

@onready var lamp: SpotLight3D = %Lamp


func _ready() -> void:
	# Свою лодку наружная камера не видит: корпус лежит на втором слое.
	for mesh: MeshInstance3D in $Lodka.find_children("*", "MeshInstance3D"):
		mesh.layers = 2


func _physics_process(delta: float) -> void:
	heat = move_toward(heat, reactor, delta * 0.25)
	battery = clampf(battery + (CHARGE[reactor] - (0.1 if lamp.visible else 0.0)) * delta, 0.0, 100.0)
	if hull > 0.0:
		hull = minf(hull + 0.1 * delta, 100.0) # механик понемногу латает
	if battery == 0.0:
		lamp.visible = false
	var push := Vector3.ZERO
	var turn := 0.0
	if piloted:
		push = basis * Vector3(0, 0, Input.get_axis("forward", "back"))
		push.y += Input.get_axis("down", "up") * 0.6
		turn = Input.get_axis("right", "left")
		if Input.is_action_just_pressed("lamp") and battery > 0.0:
			lamp.visible = not lamp.visible
		if Input.is_action_just_pressed("shock"):
			shock()
	var top := SPEED[reactor] * (0.35 if battery == 0.0 else 1.0) * (0.12 if netted else 1.0)
	velocity = velocity.lerp(push * top, minf(delta * 0.6, 1.0))
	rotate_y(turn * 0.45 * delta)
	var before := velocity
	move_and_slide()
	if get_slide_collision_count() > 0:
		var blow := -before.dot(get_slide_collision(0).get_normal())
		if blow > 2.5:
			hurt(blow * 1.5, "stone")
	position.x = clampf(position.x, 10.0, Map.data.width - 10.0)
	position.z = clampf(position.z, 10.0, Map.data.depth - 10.0)
	position.y = clampf(position.y, Map.floor_at(position.x, position.z) + 1.0, 190.0)


## Переключает наружную камеру вместе с фарой: 0 нос, 1 брюхо, 2 корма.
func look_from(index: int) -> void:
	var eye := EYES[index]
	for node: Node3D in [$CameraMount, lamp]:
		node.position = eye.at + (Vector3.UP if node == lamp else Vector3.ZERO)
		node.rotation_degrees = Vector3(eye.tilt, eye.turn, 0)


func heat_radius() -> float:
	var step := mini(int(heat), 2)
	return lerpf(HEAT[step], HEAT[step + 1], heat - step)


## Картинка с наружной камеры, её показывают экраны внутри лодки.
func picture() -> Texture2D:
	return (%View as SubViewport).get_texture()


func shock() -> void:
	if battery < SHOCK_COST:
		return
	battery -= SHOCK_COST
	shocked.emit()
	netted = false
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.stuck or beast.global_position.distance_to(global_position) < 30.0:
			beast.zap()


func hurt(amount: float, kind: String) -> void:
	if hull <= 0.0:
		return
	hull = maxf(hull - amount, 0.0)
	damaged.emit(amount, kind)
	if hull == 0.0:
		sunk.emit()
