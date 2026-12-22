class_name Echo
extends Control
## Эхо-экран слева от пульта. Картинку рисуют щелчки хищников или импульс игрока:
## чем ближе щёлкают, тем ярче видно. По краю горят датчики близких стен.

const RANGE := 130.0
const RAYS := 72
const FADE := 5.0 ## секунд гаснет точка
const SPEED := 75.0 ## м/с, с этой скоростью бежит волна

var goal := Vector3.INF ## куда показывает стрелка у края
var names := false ## гидрофон настроен: подписываем, кто щёлкает
var blind := false ## показываем слепые зоны хищников

var _boat: Boat
var _dots: Array[Dictionary] = []
var _origin := Vector3.ZERO
var _radius := 0.0
var _power := 0.0


func attach(boat: Boat) -> void:
	_boat = boat
	boat.pulsed.connect(func() -> void: wave(boat.global_position, 1.0))


## Волна от точки: проходит по дну и скалам и ставит точки на экран.
func wave(from: Vector3, power: float) -> void:
	if _power > power and _radius < 60.0:
		return
	_origin = from
	_radius = 0.0
	_power = power
	var here := _boat.global_position
	for i in RAYS:
		var way := Vector2.from_angle(TAU * i / RAYS)
		for step in range(1, 27):
			var far := step * 5.0
			var x := here.x + way.x * far
			var z := here.z + way.y * far
			if here.y < Map.floor_at(x, z) + 2.5 or here.y > Map.roof_at(x, z) - 2.5:
				_dots.append({ at = Vector3(x, 0, z), power = power, age = -far / SPEED, kind = 0 })
				break
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		var gap := beast.global_position.distance_to(here)
		if gap < RANGE and beast.mode != "school":
			_dots.append({ at = beast.global_position, power = power, age = -gap / SPEED, kind = 2 if beast.dangerous() else 1, id = beast.id, back = beast.basis.z })


func _process(delta: float) -> void:
	_radius += SPEED * delta
	_power = maxf(_power - delta * 0.35, 0.0)
	RenderingServer.global_shader_parameter_set("ping", Vector4(_origin.x, _origin.y, _origin.z, _radius))
	RenderingServer.global_shader_parameter_set("ping_power", _power)
	for dot in _dots:
		dot.age += delta
	_dots = _dots.filter(func(dot: Dictionary) -> bool: return dot.age < FADE)
	queue_redraw()


func _draw() -> void:
	if not _boat:
		return
	var middle := size / 2.0
	var full := minf(middle.x, middle.y)
	draw_circle(middle, full, Color(0.01, 0.03, 0.035))
	for ring in [0.33, 0.66, 1.0]:
		draw_arc(middle, full * ring, 0, TAU, 48, Color(0.3, 0.7, 0.65, 0.25), 1.0)
	for dot in _dots:
		if dot.age < 0.0:
			continue
		var spot := _to_screen(dot.at, middle, full)
		if spot.distance_to(middle) > full:
			continue
		var glow: float = dot.power * (1.0 - dot.age / FADE)
		if dot.kind == 0:
			draw_rect(Rect2(spot - Vector2(2, 2), Vector2(4, 4)), Color(0.45, 0.95, 0.88, glow))
		else:
			if dot.kind == 2 and blind:
				var back := (_to_screen(dot.at + dot.back * 30.0, middle, full) - spot).normalized()
				draw_colored_polygon([spot, spot + back.rotated(-1.0) * 26.0, spot + back * 30.0, spot + back.rotated(1.0) * 26.0], Color(0.3, 0.9, 0.5, glow * 0.3))
			if dot.kind == 2 and names:
				draw_string(get_theme_default_font(), spot + Vector2(8, 4), tr(Map.data.beasts[dot.id].name), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.75, 0.5, glow))
			draw_circle(spot, 5.0 if dot.kind == 2 else 3.0, Color(1.0, 0.35, 0.15, glow) if dot.kind == 2 else Color(0.9, 0.85, 0.5, glow * 0.7))
	for i in 4:
		var near: float = 1.0 - _boat.walls[i]
		if near > 0.0:
			var side: float = [-PI / 2, PI / 2, PI, 0.0][i]
			draw_arc(middle, full - 6.0, side - 0.5, side + 0.5, 16, Color(1.0, 0.75 - near * 0.6, 0.2, 0.3 + near * 0.7), 8.0)
	draw_colored_polygon([middle + Vector2(0, -8), middle + Vector2(5, 6), middle + Vector2(-5, 6)], Color(0.8, 0.95, 0.9))
	if goal != Vector3.INF:
		var way := (_to_screen(goal, middle, full) - middle).limit_length(full - 7.0)
		draw_circle(middle + way, 5.0, Color(0.95, 0.75, 0.3))
		draw_arc(middle + way, 8.0, 0, TAU, 16, Color(0.95, 0.75, 0.3, 0.6), 1.0)


func _to_screen(point: Vector3, middle: Vector2, full: float) -> Vector2:
	var local := _boat.to_local(Vector3(point.x, _boat.position.y, point.z))
	return middle + Vector2(local.x, local.z) / RANGE * full
