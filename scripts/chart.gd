class_name Chart
extends Control
## Карта на столе. Где что лежит, известно только примерно: такие места заштрихованы кругами,
## нужное сейчас красным. Игрок щёлкает по кругу, и карандаш обводит место, туда поведут приборы.
## Карту можно тащить мышью и приближать колесом.

signal picked(place: Vector2) ## игрок ткнул в карту, место в метрах мира

const STEP := 5.0 ## метров в одной точке рельефа
const RING := 18.0 ## метров между линиями высоты
const SQUARE := 200.0 ## сторона квадрата в метрах
const ROWS := ["ui_row_a", "ui_row_b", "ui_row_c", "ui_row_d", "ui_row_e", "ui_row_f"]
const INK := Color(0.12, 0.13, 0.12)
const PENCIL := Color(0.62, 0.1, 0.07)
const ABOUT := 85.0 ## радиус круга «где-то здесь», м
const MISS := 45.0 ## насколько середина круга может врать, м
const CLOSE := 4.0 ## самое сильное приближение
const DRAG := 6.0 ## сколько точек надо протащить, чтобы это был не щелчок
const HAND := preload("res://fonts/Caveat.ttf")

var boat: Boat
var pin := Vector2.INF ## отметка игрока
var pin_name := "" ## что там, если отметка попала в цель
var marks: Array = [] ## кресты погибших лодок, у которых уже были
var known: Array = [] ## тихие места, которые уже нашли
var guesses: Array[Dictionary] = [] ## где примерно искать остальное: id, имя, номер и середина круга
var wanted := "" ## что из этого нужно сейчас

var _relief: ImageTexture
var _smudge := GradientTexture2D.new() ## мягкое пятно карандаша
var _drawn := 1.0 ## сколько круга уже обвёл карандаш
var _zoom := 1.0
var _view := Vector2(0.5, 0.5) ## что в середине листа, в долях карты
var _fly := {} ## куда карта сама наезжает после открытия
var _grab := Vector2.INF ## где нажали мышь
var _dragging := false


## Квадрат карты, где лежит место: буква ряда и номер столбца.
static func square(place: Vector2) -> String:
	var row := clampi(int(place.y / SQUARE), 0, ROWS.size() - 1)
	return "%s-%d" % [TranslationServer.translate(ROWS[row]), int(place.x / SQUARE) + 1]


static func same_square(a: Vector2, b: Vector2) -> bool:
	return Vector2i(a / SQUARE) == Vector2i(b / SQUARE)


func _ready() -> void:
	clip_contents = true
	_smudge.fill = GradientTexture2D.FILL_RADIAL
	_smudge.fill_from = Vector2(0.5, 0.5)
	_smudge.fill_to = Vector2(1.0, 0.5)
	_smudge.gradient = Gradient.new()
	_smudge.gradient.set_color(0, Color(1, 1, 1, 0.75))
	_smudge.gradient.set_color(1, Color(1, 1, 1, 0.0))
	_smudge.gradient.add_point(0.75, Color(1, 1, 1, 0.45))


## target это id места, которое сейчас нужно, или пусто.
func open(at: Boat, wrecks: Array, quiet: Array, target := "") -> void:
	boat = at
	marks = wrecks
	known = quiet
	wanted = target
	if not _relief:
		_relief = _draw_relief()
	_guess()
	_zoom = 1.0
	_view = Vector2(0.5, 0.5)
	_fly = _frame()
	_grab = Vector2.INF
	queue_redraw()


## Круги для всего, где ещё не были. Середина сдвинута, но настоящее место всегда внутри круга.
func _guess() -> void:
	guesses.clear()
	var been := {}
	for wreck: Dictionary in marks:
		been[wreck.id] = true
	for pocket: Dictionary in known:
		been[pocket.id] = true
	for place: Dictionary in Map.data.wrecks + Map.data.pockets + [Map.data.probe]:
		if been.has(place.id) or place.get("hidden", false):
			continue
		var turn := float(hash(place.id) % 628) / 100.0
		guesses.append({ id = place.id, name = place.name, n = int(place.get("n", 0)),
			at = Vector2(place.x, place.z) + Vector2.from_angle(turn) * MISS * (0.4 + 0.6 * float(hash(place.name) % 100) / 100.0) })
	guesses.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return b.id == wanted and a.id != wanted) # нужное рисуем сверху


## Что нарисовано в этом месте карты. Если круги лежат друг на друге, нужный важнее.
func guess_at(place: Vector2) -> Dictionary:
	var best := {}
	for guess in guesses:
		if guess.at.distance_to(place) < ABOUT:
			if guess.id == wanted:
				return guess
			if best.is_empty() or guess.at.distance_to(place) < best.at.distance_to(place):
				best = guess
	return best


## Приближение, при котором видно и лодку, и нужное место.
func _frame() -> Dictionary:
	var whole := Vector2(Map.data.width, Map.data.depth)
	var box := Rect2(Vector2(minf(boat.position.x, whole.x), boat.position.z), Vector2.ZERO)
	for guess in guesses:
		if guess.id == wanted:
			box = box.expand(guess.at)
	box = box.grow(190.0)
	return { view = box.get_center() / whole, zoom = clampf(minf(whole.x / box.size.x, whole.y / box.size.y), 1.0, 3.0) }


func set_pin(place: Vector2, title: String) -> void:
	pin = place
	pin_name = title
	_drawn = 0.0
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		accept_event()
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_closer(1.25, event.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				_closer(0.8, event.position)
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_grab = event.position
					_dragging = false
				else:
					if _grab != Vector2.INF and not _dragging:
						picked.emit(place_under(event.position))
					_grab = Vector2.INF
	elif event is InputEventMouseMotion and _grab != Vector2.INF:
		_dragging = _dragging or event.position.distance_to(_grab) > DRAG
		if _dragging:
			_fly = {}
			_view -= event.relative / size / _zoom
			_keep_inside()


## Приближает так, чтобы место под курсором осталось под курсором.
func _closer(times: float, cursor: Vector2) -> void:
	_fly = {}
	var under := place_under(cursor)
	_zoom = clampf(_zoom * times, 1.0, CLOSE)
	_view += (place_to_share(under) - place_to_share(place_under(cursor)))
	_keep_inside()


func _keep_inside() -> void:
	var half := Vector2(0.5, 0.5) / _zoom
	_view = _view.clamp(half, Vector2.ONE - half)


func place_to_share(place: Vector2) -> Vector2:
	return place / Vector2(Map.data.width, Map.data.depth)


## Место в метрах мира под точкой листа.
func place_under(point: Vector2) -> Vector2:
	return ((point / size - Vector2(0.5, 0.5)) / _zoom + _view) * Vector2(Map.data.width, Map.data.depth)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_drawn = minf(_drawn + delta * 2.2, 1.0)
	if _fly:
		_zoom = lerpf(_zoom, _fly.zoom, 1.0 - exp(-delta * 3.5))
		_view = _view.lerp(_fly.view, 1.0 - exp(-delta * 4.5))
		_keep_inside()
	queue_redraw()


func _draw_relief() -> ImageTexture:
	var wide := int(Map.data.width / STEP)
	var deep := int(Map.data.depth / STEP)
	var image := Image.create(wide, deep, false, Image.FORMAT_RGB8)
	for j in deep:
		for i in wide:
			var height := _level(i, j)
			var step := int(height / RING)
			var ring := step != int(_level(i + 1, j) / RING) or step != int(_level(i, j + 1) / RING)
			var paper := Color(0.5, 0.48, 0.38).lerp(Color(0.71, 0.66, 0.52), clampf(height / Map.HEIGHT, 0.0, 1.0))
			image.set_pixel(i, j, paper.darkened(0.1) if ring else paper)
	return ImageTexture.create_from_image(image)


## Сглаженная высота, чтобы линии рельефа не превращались в кашу.
func _level(i: int, j: int) -> float:
	var sum := 0.0
	for way: Vector2 in [Vector2.ZERO, Vector2(28, 0), Vector2(-28, 0), Vector2(0, 28), Vector2(0, -28)]:
		sum += Map.floor_at(i * STEP + way.x, j * STEP + way.y)
	return sum / 5.0


func _draw() -> void:
	if not boat:
		return
	draw_texture_rect(_relief, Rect2(_spot(0, 0), size * _zoom), false)
	var font := get_theme_font("font", "Label")
	_draw_grid(font)
	var under := {}
	if Rect2(Vector2.ZERO, size).has_point(get_local_mouse_position()):
		under = guess_at(place_under(get_local_mouse_position()))
	for guess in guesses:
		_draw_guess(guess, guess.id == under.get("id"))
	for wreck: Dictionary in marks:
		var at := _spot(wreck.x, wreck.z)
		draw_line(at + Vector2(-6, -6), at + Vector2(6, 6), INK, 2.5)
		draw_line(at + Vector2(-6, 6), at + Vector2(6, -6), INK, 2.5)
		draw_string(HAND, at + Vector2(10, 7), tr(wreck.name) if _zoom > 1.6 or not wreck.has("n") else str(int(wreck.n)), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)
	for pocket: Dictionary in known:
		var at := _spot(pocket.position.x, pocket.position.z)
		draw_arc(at, 8.0, 0, TAU, 20, Color(0.03, 0.3, 0.28), 3.0)
		if _zoom > 1.6:
			draw_string(HAND, at + Vector2(13, 7), tr(pocket.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.03, 0.3, 0.28))
	var here := _spot(minf(boat.position.x, Map.data.width * 0.995), boat.position.z)
	if pin != Vector2.INF:
		_draw_pin(here)
	var nose := Vector2(-boat.basis.z.x, -boat.basis.z.z).normalized()
	draw_colored_polygon([here + nose * 16.0, here + nose.rotated(2.4) * 11.0, here + nose.rotated(-2.4) * 11.0], Color(0.05, 0.05, 0.06))
	draw_string(HAND, here + Vector2(-60, 32), tr("ui_map_here"), HORIZONTAL_ALIGNMENT_CENTER, 120, 24, Color(0.05, 0.05, 0.06))
	if under:
		_draw_label(under)


## Круг «где-то здесь»: пятно карандаша и неровный край.
func _draw_guess(guess: Dictionary, hot: bool) -> void:
	var now: bool = guess.id == wanted
	if now and pin_name == guess.name:
		return # уже обведено
	var at := _spot(guess.at.x, guess.at.y)
	var wide: float = ABOUT / Map.data.width * size.x * _zoom
	var colour := PENCIL if now else INK
	var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	var power := (0.5 + 0.3 * beat if now else 0.16) + (0.2 if hot else 0.0)
	draw_texture_rect(_smudge, Rect2(at - Vector2.ONE * wide, Vector2.ONE * wide * 2.0), false, Color(colour, power))
	var rim := PackedVector2Array()
	for i in 33:
		var turn := TAU * i / 32.0
		rim.append(at + Vector2.from_angle(turn) * wide * (0.95 + 0.035 * sin(turn * 3.0 + guess.n) + 0.02 * sin(turn * 7.0)))
	draw_polyline(rim, Color(colour, minf(power + 0.25, 1.0)), 2.5 if now or hot else 1.5)
	if now or _zoom > 1.6:
		draw_string(HAND, at + Vector2(-110, 8), tr(guess.name) + "?", HORIZONTAL_ALIGNMENT_CENTER, 220, 30 if now else 22, Color(colour, 1.0 if now else 0.7))
	elif guess.n > 0:
		draw_string(HAND, at + Vector2(-30, 7), str(guess.n), HORIZONTAL_ALIGNMENT_CENTER, 60, 21, Color(colour, 0.65))


## Подпись у курсора: что здесь и сколько до него плыть.
func _draw_label(guess: Dictionary) -> void:
	var far: float = guess.at.distance_to(Vector2(boat.position.x, boat.position.z))
	var words := "%s, %s" % [tr(guess.name), tr("ui_map_far") % int(snappedf(far, 50.0))]
	var font := get_theme_font("font", "Label")
	var wide := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 18.0
	var at := (get_local_mouse_position() + Vector2(18, -34)).clamp(Vector2.ZERO, size - Vector2(wide, 28))
	draw_rect(Rect2(at, Vector2(wide, 28)), Color(0.09, 0.09, 0.08, 0.92))
	draw_string(font, at + Vector2(9, 20), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.85, 0.82, 0.7))


## Сетка с буквами и цифрами по краям листа и названия краёв моря.
func _draw_grid(font: Font) -> void:
	for i in int(Map.data.width / SQUARE):
		var x := _spot(i * SQUARE, 0).x
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(INK, 0.2))
		draw_string(font, Vector2(_spot((i + 0.5) * SQUARE, 0).x - 20, 16), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 40, 16, Color(INK, 0.7))
	for j in ROWS.size():
		var y := _spot(0, j * SQUARE).y
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(INK, 0.2))
		draw_string(font, Vector2(5, _spot(0, (j + 0.5) * SQUARE).y + 6), tr(ROWS[j]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(INK, 0.7))
	var from := 0.0
	for zone: Dictionary in Map.data.zones:
		var to := minf(zone.to, Map.data.width)
		if to <= from:
			break
		var left := _spot(from, 0).x
		var wide := _spot(to, 0).x - left
		draw_string(HAND, Vector2(left, size.y - 12), tr(zone.name), HORIZONTAL_ALIGNMENT_CENTER, wide, 26, Color(INK, 0.5))
		if from > 0.0:
			draw_dashed_line(Vector2(left, 0), Vector2(left, size.y), Color(INK, 0.35), 1.5, 10.0)
		from = to


func _draw_pin(here: Vector2) -> void:
	var at := _spot(pin.x, pin.y)
	draw_dashed_line(here, here.lerp(at, _drawn), Color(PENCIL, 0.6), 2.0, 9.0)
	if pin_name == "":
		draw_circle(at, 5.0, PENCIL)
		return
	for turn in 2: # карандашом обводят дважды и неровно
		draw_arc(at + Vector2(turn, -turn), 13.0 + turn * 2.5, 0.4 + turn, 0.4 + turn + TAU * _drawn, 24, PENCIL, 2.0)
	if _drawn >= 1.0:
		var left := at.x > size.x * 0.75
		draw_string(HAND, at + Vector2(-240 if left else 20, -8), tr(pin_name), HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT, 220, 28, PENCIL)


## Точка листа, где нарисовано место мира.
func _spot(x: float, z: float) -> Vector2:
	return ((Vector2(x / Map.data.width, z / Map.data.depth) - _view) * _zoom + Vector2(0.5, 0.5)) * size
