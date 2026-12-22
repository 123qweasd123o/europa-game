extends Node3D
## Заставка: лодка висит в чёрной воде, а вдали, за краем света, кто-то плавает.

const SPOT := Vector2(520, 540) ## где висит лодка

var _boat: Boat
var _sea: Environment
var _was := {} ## какой была вода до заставки
var _camera := Transform3D.IDENTITY
var _home := Transform3D.IDENTITY
var _swimmers: Array[Dictionary] = []
var _time := 0.0
var _glow: MeshInstance3D


func start(boat: Boat, water: WorldEnvironment) -> void:
	_boat = boat
	_home = boat.transform
	_sea = water.environment
	_was = { fog_density = _sea.fog_density, fog_light_color = _sea.fog_light_color, background_color = _sea.background_color, ambient_light_energy = _sea.ambient_light_energy }
	boat.set_physics_process(false)
	boat.position = Map.on_floor({ x = SPOT.x, z = SPOT.y }, 26.0)
	boat.rotation = Vector3.ZERO
	boat.lamp.visible = false
	boat.watch("BowView", true)
	# Дальняя вода чуть светлее, чтобы на ней читался тёмный силуэт.
	_sea.fog_light_color = Color(0.016, 0.062, 0.072)
	_sea.background_color = _sea.fog_light_color
	_sea.fog_density = 0.006
	_sea.ambient_light_energy = 0.02
	_glow = _halo()
	_add("kochegar", 0.62, 150.0, 0.05, 6.0, -0.25)
	_add("zev", 1.5, 58.0, -0.09, 0.0, 0.5)
	_add("kupol", 1.0, 34.0, 0.03, 5.0, -0.35)
	_add("kupol", 0.7, 48.0, 0.035, 9.0, 0.3)
	_add("petlya", 1.4, 30.0, -0.17, -3.0, 1.1)


func stop() -> void:
	if not _boat:
		return
	for swimmer in _swimmers:
		swimmer.body.queue_free()
	_swimmers.clear()
	_glow.queue_free()
	for id: String in _was:
		_sea.set(id, _was[id])
	_boat.watch("BowView", false)
	_boat.lamp.visible = true
	if _boat.position.distance_to(Map.on_floor({ x = SPOT.x, z = SPOT.y }, 26.0)) < 1.0:
		_boat.transform = _home # новая игра: лодка возвращается к началу пути
	_boat.set_physics_process(true)
	_boat = null


## Бледное пятно света далеко позади: только на нём и видно, какой он огромный.
func _halo() -> MeshInstance3D:
	var fade := GradientTexture2D.new()
	fade.fill = GradientTexture2D.FILL_RADIAL
	fade.fill_from = Vector2(0.5, 0.5)
	fade.fill_to = Vector2(1.0, 0.5)
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(0.045, 0.17, 0.185))
	fade.gradient.set_color(1, Color.BLACK)
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	light.disable_fog = true
	light.albedo_texture = fade
	var sheet := QuadMesh.new()
	sheet.size = Vector2(420, 260)
	sheet.material = light
	var halo := MeshInstance3D.new()
	halo.mesh = sheet
	halo.position = _boat.position + Vector3(30, 14, -245)
	add_child(halo)
	return halo


## Животное плавает по кругу: радиус, скорость по дуге, высота и откуда начинает.
func _add(id: String, size: float, far: float, speed: float, high: float, turn: float) -> void:
	var body := Beast.new()
	body.pose(id)
	body.scale = Vector3.ONE * size
	add_child(body)
	_swimmers.append({ body = body, far = far, speed = speed, high = high, turn = turn, size = size })


func _process(delta: float) -> void:
	if not _boat:
		return
	_time += delta
	for swimmer in _swimmers:
		swimmer.turn += swimmer.speed * delta
		var turn: float = sin(swimmer.turn * 1.3) * 1.05 # ходит туда и обратно перед камерой
		var body: Beast = swimmer.body
		var before := body.position
		body.position = _boat.position + Vector3(sin(turn), 0, -cos(turn)) * (swimmer.far + sin(_time * 0.11) * 8.0) + Vector3.UP * (swimmer.high + sin(_time * 0.23 + swimmer.far) * 3.0)
		var way := body.position - before
		if way.length() > 0.0001 and before != Vector3.ZERO:
			body.basis = body.basis.orthonormalized().slerp(Basis.looking_at(way.normalized()), minf(delta * 0.6, 1.0)).scaled(Vector3.ONE * swimmer.size)
		body.sway(delta)
