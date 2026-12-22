class_name Chart
extends Control
## Карта на столе. Координаты приходят из ящиков, а отметку игрок ставит сам: щёлкает
## в нужный квадрат. Попал, и карандаш обводит место. Промахнулся, останется просто точка.

signal picked(place: Vector2) ## игрок ткнул в карту, место в метрах мира

const STEP := 5.0 ## метров в одной точке рельефа
const RING := 18.0 ## метров между линиями высоты
const SQUARE := 200.0 ## сторона квадрата в метрах
const ROWS := ["ui_row_a", "ui_row_b", "ui_row_c", "ui_row_d", "ui_row_e", "ui_row_f"]
const INK := Color(0.12, 0.13, 0.12)
const PENCIL := Color(0.62, 0.1, 0.07)

var boat: Boat
var pin := Vector2.INF ## отметка игрока
var pin_name := "" ## что там, если отметка попала в цель
var marks: Array = [] ## кресты погибших лодок, у которых уже были
var known: Array = [] ## тихие места, которые уже нашли

var _relief: ImageTexture
var _drawn := 1.0 ## сколько круга уже обвёл карандаш


## Квадрат карты, где лежит место: буква ряда и номер столбца.
static func square(place: Vector2) -> String:
	var row := clampi(int(place.y / SQUARE), 0, ROWS.size() - 1)
	return "%s-%d" % [TranslationServer.translate(ROWS[row]), int(place.x / SQUARE) + 1]


static func same_square(a: Vector2, b: Vector2) -> bool:
	return Vector2i(a / SQUARE) == Vector2i(b / SQUARE)


func open(at: Boat, wrecks: Array, quiet: Array) -> void:
	boat = at
	marks = wrecks
	known = quiet
	if not _relief:
		_relief = _draw_relief()
	queue_redraw()


func set_pin(place: Vector2, title: String) -> void:
	pin = place
	pin_name = title
	_drawn = 0.0
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		picked.emit(event.position / size * Vector2(Map.data.width, Map.data.depth))
	elif event is InputEventMouseMotion:
		queue_redraw()


func _process(delta: float) -> void:
	if _drawn < 1.0:
		_drawn = minf(_drawn + delta * 2.2, 1.0)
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
			var paper := Color(0.66, 0.61, 0.48).lerp(Color(0.46, 0.45, 0.37), clampf(height / Map.HEIGHT, 0.0, 1.0))
			image.set_pixel(i, j, paper.darkened(0.16) if ring else paper)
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
	draw_texture_rect(_relief, Rect2(Vector2.ZERO, size), false)
	var font := get_theme_font("font", "Label")
	_draw_grid(font)
	for wreck: Dictionary in marks:
		var at := _spot(wreck.x, wreck.z)
		draw_line(at + Vector2(-6, -6), at + Vector2(6, 6), INK, 2.5)
		draw_line(at + Vector2(-6, 6), at + Vector2(6, -6), INK, 2.5)
		draw_string(font, at + Vector2(9, 6), str(int(wreck.n)), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, INK)
	for pocket: Dictionary in known:
		draw_arc(_spot(pocket.position.x, pocket.position.z), 8.0, 0, TAU, 20, Color(0.03, 0.3, 0.28), 3.0)
	var here := _spot(boat.position.x, boat.position.z)
	if pin != Vector2.INF:
		_draw_pin(font, here)
	var nose := Vector2(-boat.basis.z.x, -boat.basis.z.z).normalized()
	draw_colored_polygon([here + nose * 13.0, here + nose.rotated(2.4) * 9.0, here + nose.rotated(-2.4) * 9.0], Color(0.05, 0.05, 0.06))


## Сетка с буквами и цифрами. Квадрат под курсором чуть темнее.
func _draw_grid(font: Font) -> void:
	var mouse := get_local_mouse_position() / size * Vector2(Map.data.width, Map.data.depth)
	var cell := (mouse / SQUARE).floor() * SQUARE
	if Rect2(Vector2.ZERO, size).has_point(get_local_mouse_position()):
		var from := _spot(cell.x, cell.y)
		draw_rect(Rect2(from, _spot(cell.x + SQUARE, cell.y + SQUARE) - from), Color(INK, 0.1))
		draw_string(font, from + Vector2(6, 20), square(mouse), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(INK, 0.75))
	for i in int(Map.data.width / SQUARE):
		draw_line(_spot(i * SQUARE, 0), _spot(i * SQUARE, Map.data.depth), Color(INK, 0.25))
		draw_string(font, _spot((i + 0.5) * SQUARE, 0) + Vector2(-20, 16), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 40, 16, Color(INK, 0.7))
	for j in ROWS.size():
		draw_line(_spot(0, j * SQUARE), _spot(Map.data.width, j * SQUARE), Color(INK, 0.25))
		draw_string(font, _spot(0, (j + 0.5) * SQUARE) + Vector2(5, 6), tr(ROWS[j]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(INK, 0.7))


func _draw_pin(font: Font, here: Vector2) -> void:
	var at := _spot(pin.x, pin.y)
	draw_dashed_line(here, here.lerp(at, _drawn), Color(PENCIL, 0.6), 2.0, 9.0)
	if pin_name == "":
		draw_circle(at, 4.0, PENCIL)
		return
	for turn in 2: # карандашом обводят дважды и неровно
		draw_arc(at + Vector2(turn, -turn), 13.0 + turn * 2.5, 0.4 + turn, 0.4 + turn + TAU * _drawn, 24, PENCIL, 2.0)
	if _drawn >= 1.0:
		var left := at.x > size.x * 0.75
		draw_string(font, at + Vector2(-220 if left else 20, -10), tr(pin_name), HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT, 200, 18, PENCIL)


func _spot(x: float, z: float) -> Vector2:
	return Vector2(minf(x / Map.data.width, 0.995) * size.x, z / Map.data.depth * size.y)
