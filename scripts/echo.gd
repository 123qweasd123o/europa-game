class_name Echo
extends Control
## Радар слева от пульта. Под лучом карта глубин: видно, где пройти, а где дно выше лодки.
## Луч медленно крутится сам и рисует отдельные скалы, железо и всё живое.
## Щелчки хищников подсвечивают их и между проходами луча. По краю горят датчики близких стен.

signal touched(danger: bool) ## луч задел кого-то живого

const RANGE := 130.0
const RAYS := 90
const TURN := 8.0 ## секунд на один оборот луча
const FADE := 8.5 ## секунд гаснет точка

var goal := Vector3.INF ## отметка игрока с карты: метка у края экрана
var iron: Array = [] ## обломки: где лежат, x и z
var names := false ## гидрофон настроен: подписываем, кто щёлкает
var blind := false ## показываем слепые зоны хищников

var _boat: Boat
var _dots: Array[Dictionary] = []
var beam := 0.0 ## куда смотрит луч, от носа по часовой стрелке
var _ray := 0 ## сколько лучей уже выпущено
var _ground := ShaderMaterial.new() ## карта глубин под точками


func attach(boat: Boat) -> void:
	_boat = boat
	_ground.shader = load("res://shaders/depths.gdshader")
	_ground.set_shader_parameter("sea", Map.depths())
	_ground.set_shader_parameter("world", Vector2(Map.END, Map.data.depth))
	_ground.set_shader_parameter("reach", RANGE)
	var sheet := ColorRect.new()
	sheet.material = _ground
	sheet.show_behind_parent = true
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(sheet)


## Щелчок хищника: на экране вспыхивает он сам.
func flash(from: Vector3, power: float) -> void:
	var source := Vector2(from.x - _boat.position.x, from.z - _boat.position.z)
	_see_beasts(power, func(way: Vector2) -> bool: return way.distance_to(source) < 12.0)


func _see_beasts(power: float, inside: Callable) -> bool:
	var danger := false
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		var way := Vector2(beast.global_position.x - _boat.position.x, beast.global_position.z - _boat.position.z)
		if beast.mode == "school" or not inside.call(way):
			continue
		_dots.append({ at = beast.global_position, power = power, age = 0.0, kind = 2 if beast.dangerous() else 1, id = beast.id, back = beast.basis.z })
		danger = danger or beast.dangerous()
	return danger


## Один луч: находит отдельные скалы выше лодки, железо и животных на своём пути.
func _cast(turn: float) -> void:
	var here := _boat.global_position
	var way := Vector2.from_angle(turn - _boat.rotation.y - PI / 2)
	var half := PI / RAYS
	var on_ray := func(to: Vector2) -> bool: return to.length() < RANGE and absf(way.angle_to(to)) < half
	for rock: Node3D in get_tree().get_nodes_in_group("rocks"):
		var spot := rock.global_position
		if here.y < rock.get_meta("top") + 3.0 and on_ray.call(Vector2(spot.x - here.x, spot.z - here.z)):
			_dots.append({ at = spot, power = 0.9, age = 0.0, kind = 0, half = rock.get_meta("half"), turn = rock.rotation.y })
	for spot: Vector2 in iron:
		if on_ray.call(spot - Vector2(here.x, here.z)):
			_dots.append({ at = Vector3(spot.x, 0, spot.y), power = 1.0, age = 0.0, kind = 3 })
	var before := _dots.size()
	var danger := _see_beasts(0.9, on_ray)
	if _dots.size() > before:
		touched.emit(danger)


func _process(delta: float) -> void:
	for dot in _dots:
		dot.age += delta
	_dots = _dots.filter(func(dot: Dictionary) -> bool: return dot.age < FADE)
	if _boat and _boat.battery > 0.0:
		beam += TAU * delta / TURN
		while _ray < beam / TAU * RAYS:
			_ray += 1
			_cast(TAU * _ray / RAYS)
	if _boat:
		_ground.set_shader_parameter("boat", _boat.global_position)
		_ground.set_shader_parameter("turn", _boat.global_rotation.y)
		_ground.set_shader_parameter("beam", beam)
		_ground.set_shader_parameter("power", 1.0 if _boat.battery > 0.0 else 0.0)
	queue_redraw()


func _draw() -> void:
	if not _boat:
		return
	var middle := size / 2.0
	var full := minf(middle.x, middle.y)
	if _boat.battery > 0.0:
		_draw_beam(middle, full)
	for ring: float in [0.33, 0.66, 1.0]:
		draw_arc(middle, full * ring, 0, TAU, 48, Color(0.3, 0.7, 0.65, 0.22), 1.0)
	draw_line(middle - Vector2(full, 0), middle + Vector2(full, 0), Color(0.3, 0.7, 0.65, 0.1), 1.0)
	draw_line(middle - Vector2(0, full), middle + Vector2(0, full), Color(0.3, 0.7, 0.65, 0.1), 1.0)
	for dot in _dots:
		var spot := _to_screen(dot.at, middle, full)
		if spot.distance_to(middle) > full:
			continue
		var glow: float = dot.power * pow(1.0 - dot.age / FADE, 1.6)
		match dot.kind:
			0: _draw_rock(dot, middle, full, glow)
			1: draw_circle(spot, 3.0, Color(0.9, 0.85, 0.5, glow * 0.7))
			2: _draw_hunter(dot, spot, middle, full, glow)
			3:
				draw_line(spot - Vector2(7, 0), spot + Vector2(7, 0), Color(0.9, 0.95, 0.9, glow), 3.0)
				draw_line(spot - Vector2(0, 7), spot + Vector2(0, 7), Color(0.9, 0.95, 0.9, glow), 3.0)
	_draw_heat(middle, full)
	for i in 4:
		var near: float = 1.0 - _boat.walls[i]
		if near > 0.0:
			var side: float = [-PI / 2, PI / 2, PI, 0.0][i]
			draw_arc(middle, full - 6.0, side - 0.5, side + 0.5, 16, Color(1.0, 0.75 - near * 0.6, 0.2, 0.3 + near * 0.7), 8.0)
	draw_colored_polygon([middle + Vector2(0, -8), middle + Vector2(5, 6), middle + Vector2(-5, 6)], Color(0.8, 0.95, 0.9))
	if goal != Vector3.INF: # куда ведёт отметка с карты
		var way := (_to_screen(goal, middle, full) - middle).normalized()
		var tip := middle + way * (full - 3.0)
		draw_colored_polygon([tip, tip - way.rotated(0.45) * 18.0, tip - way.rotated(-0.45) * 18.0], Color(0.85, 0.3, 0.2))


## Кольцо, внутри которого чуют наше тепло. Растёт и сжимается вместе с реактором.
func _draw_heat(middle: Vector2, full: float) -> void:
	if _boat.hidden:
		return
	var radius := _boat.heat_radius()
	var hot := clampf((radius - 40.0) / 100.0, 0.0, 1.0)
	var colour := Color(0.95, 0.75, 0.3).lerp(Color(1.0, 0.3, 0.15), hot)
	var on_glass := radius / RANGE * full
	if on_glass < full:
		draw_circle(middle, on_glass, Color(colour, 0.05 + 0.05 * hot))
		var dashes := 36
		for i in dashes:
			draw_arc(middle, on_glass, TAU * i / dashes, TAU * (i + 0.6) / dashes, 4, Color(colour, 0.85), 2.0)
	else: # кольцо больше экрана, показываем край
		draw_arc(middle, full - 1.5, 0, TAU, 64, Color(colour, 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.006)), 3.0)
	var at := middle + Vector2(0, minf(on_glass, full) - 14.0)
	draw_string(get_theme_default_font(), at + Vector2(-60, 0), tr("ui_e_heat") % roundi(radius), HORIZONTAL_ALIGNMENT_CENTER, 120, 15, Color(colour, 0.95))


## Отдельная скала: пятно её настоящего размера.
func _draw_rock(dot: Dictionary, middle: Vector2, full: float, glow: float) -> void:
	var half: Vector2 = dot.half.max(Vector2(3.0, 3.0))
	var shape := PackedVector2Array()
	for i in 8:
		var way := Vector2.from_angle(TAU * i / 8.0 + 0.3) * half
		shape.append(_to_screen(dot.at + Vector3(way.x, 0, way.y).rotated(Vector3.UP, dot.turn), middle, full))
	draw_colored_polygon(shape, Color(0.75, 0.27, 0.1, glow * 0.8))
	draw_polyline(shape + PackedVector2Array([shape[0]]), Color(1.0, 0.5, 0.25, glow), 1.5)


## Луч и его гаснущий след.
func _draw_beam(middle: Vector2, full: float) -> void:
	var tail := 14
	for i in tail:
		var from := beam - PI / 2 - i * 0.07
		var glow := 0.09 * (1.0 - float(i) / tail)
		draw_colored_polygon([middle, middle + Vector2.from_angle(from) * full, middle + Vector2.from_angle(from - 0.071) * full], Color(0.3, 0.9, 0.75, glow))
	draw_line(middle, middle + Vector2.from_angle(beam - PI / 2) * full, Color(0.5, 1.0, 0.85, 0.55), 2.0)


func _draw_hunter(dot: Dictionary, spot: Vector2, middle: Vector2, full: float, glow: float) -> void:
	if blind:
		var back := (_to_screen(dot.at + dot.back * 30.0, middle, full) - spot).normalized()
		draw_colored_polygon([spot, spot + back.rotated(-1.0) * 26.0, spot + back * 30.0, spot + back.rotated(1.0) * 26.0], Color(0.3, 0.9, 0.5, glow * 0.3))
	if names:
		draw_string(get_theme_default_font(), spot + Vector2(8, 4), tr(Map.data.beasts[dot.id].name), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.75, 0.5, glow))
	draw_circle(spot, 5.0, Color(1.0, 0.35, 0.15, glow))


func _to_screen(point: Vector3, middle: Vector2, full: float) -> Vector2:
	var local := _boat.to_local(Vector3(point.x, _boat.position.y, point.z))
	return middle + Vector2(local.x, local.z) / RANGE * full
