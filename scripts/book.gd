class_name Book
extends Control
## Тетрадь о животных, её оставил 19-й экипаж. Слева кадр, который снял сам игрок, и как зверь находит лодку,
## справа заметки доктора Вэнс и приписки Коула и Брукса. Что на страницах, лежит в data/book.json.

signal flipped ## перевернули страницу

const HAND := preload("res://fonts/Caveat.ttf")
const PRINT := preload("res://fonts/OldStandardTT.ttf")
const PAPER := Color(0.66, 0.61, 0.47)
const INK := Color(0.12, 0.13, 0.17)
const INKS := { vance = Color(0.16, 0.13, 0.3), cole = Color(0.13, 0.12, 0.11), brooks = Color(0.42, 0.12, 0.07) } ## у каждого своя ручка
const TURN := 0.32 ## секунд листается страница

var shots := {} ## животное -> файл с кадром
var known := {} ## чьи ящики уже подняты: от них зависит, какие страницы есть

var _pages: Array = []
var _at := 0
var _turning := 0.0 ## 1 страница только что перевёрнута, 0 лежит
var _way := 1.0

var _picture := TextureRect.new()
var _empty := Label.new()
var _signs := Label.new()
var _title := Label.new()
var _notes := VBoxContainer.new()
var _number := Label.new()
var _sheet := Control.new() ## лист в воздухе, поверх всего


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	_place(_picture, Rect2(70, 80, 400, 225))
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_write(_empty, Rect2(70, 80, 400, 225), HAND, 30, Color(INK, 0.55))
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.text = "ui_book_empty"
	_write(_signs, Rect2(70, 340, 400, 200), HAND, 30, INKS.vance)
	_write(_title, Rect2(575, 50, 410, 60), PRINT, 40, INK)
	_place(_notes, Rect2(575, 122, 410, 450))
	_notes.add_theme_constant_override("separation", 12)
	_write(_number, Rect2(880, 603, 90, 30), PRINT, 20, Color(INK, 0.6))
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_sheet, Rect2(Vector2.ZERO, size))
	_sheet.draw.connect(_draw_sheet)


func _place(part: Control, where: Rect2) -> void:
	add_child(part)
	part.mouse_filter = MOUSE_FILTER_IGNORE
	part.position = where.position
	part.size = where.size


func _write(label: Label, where: Rect2, font: Font, big: int, ink: Color) -> void:
	_place(label, where)
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", big)
	label.add_theme_color_override("font_color", ink)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	label.add_theme_constant_override("shadow_outline_size", 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Открывает там же, где закрыли.
func open() -> void:
	var all: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/book.json")).pages
	_pages = all.filter(func(page: Dictionary) -> bool: return known.has(page.opens) and _written(page))
	if known.has("boat19"): # вырванный лист нашёлся
		_pages = _pages.filter(func(page: Dictionary) -> bool: return page.id != "torn")
	_at = clampi(_at, 0, _pages.size() - 1)
	_turning = 0.0
	_show()


## Есть ли что показать: заметка о звере из world.json или хотя бы одна готовая строка.
func _written(page: Dictionary) -> bool:
	return (page.beast and Map.data.beasts.has(page.beast)) or page.lines.any(func(line: Dictionary) -> bool: return tr(line.text) != line.text)


func _show() -> void:
	var page: Dictionary = _pages[_at]
	var beast: Dictionary = Map.data.beasts.get(page.beast, {}) if page.beast else {}
	_title.text = page.title
	var filmed: bool = page.beast and shots.has(page.beast)
	_picture.texture = null
	if filmed:
		var image := Image.load_from_file(shots[page.beast])
		if image:
			_picture.texture = ImageTexture.create_from_image(image)
	_empty.visible = page.beast and not _picture.texture
	_signs.text = _habits(beast)
	for old in _notes.get_children():
		_notes.remove_child(old)
		old.queue_free()
	var said := false
	for line: Dictionary in page.lines:
		if tr(line.text) != line.text: # текста ещё нет, строку пропускаем
			_line(line.text, line.who)
			said = true
	if not said and beast:
		_line(beast.note, "vance")
		if beast.has("tip"):
			_line(beast.tip, "cole")
	_number.text = "%d / %d" % [_at + 1, _pages.size()]
	queue_redraw()


func _line(text: String, who: String) -> void:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 410
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", HAND)
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_constant_override("line_spacing", -4)
	label.add_theme_constant_override("shadow_outline_size", 0)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	label.add_theme_color_override("font_color", INKS.get(who, INK))
	_notes.add_child(label)


## Коротко: на что зверь идёт и опасен ли он. Берётся из world.json, поэтому не врёт.
func _habits(beast: Dictionary) -> String:
	if beast.is_empty():
		return ""
	var signs := PackedStringArray()
	match beast.mode:
		"hunt":
			signs.append(tr("ui_book_heat"))
			if beast.get("light", false):
				signs.append(tr("ui_book_light"))
		"ambush": signs.append(tr("ui_book_ambush"))
		"net": signs.append(tr("ui_book_net"))
		"walk" when beast.has("dmg"): signs.append(tr("ui_book_walk"))
		_: signs.append(tr("ui_book_calm"))
	if beast.has("reach") and beast.mode != "hunt" and beast.has("dmg"):
		signs.append(tr("ui_book_reach") % (ceili((beast.reach + 6.0) / 5.0) * 5))
	return "\n".join(signs)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			flip(1 if event.position.x > size.x / 2.0 else -1)
		elif event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
			accept_event()
			flip(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)


func flip(way: int) -> void:
	var next := clampi(_at + way, 0, _pages.size() - 1)
	if next == _at or _turning > 0.4:
		return
	_at = next
	_way = way
	_turning = 1.0
	_show()
	flipped.emit()


func _process(delta: float) -> void:
	if _turning > 0.0:
		_turning = maxf(_turning - delta / TURN, 0.0)
		_sheet.queue_redraw()


func _draw() -> void:
	var half := size.x / 2.0
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.13, 0.08, 0.05))
	for side in 2: # страницы, тень у корешка и строчки
		var sheet := Rect2(14 + side * (half - 12), 12, half - 16, size.y - 24)
		draw_rect(Rect2(sheet.position + Vector2(3, 4), sheet.size), PAPER.darkened(0.35))
		draw_rect(sheet, PAPER)
		for i in 7:
			var x := sheet.end.x - i * 7 if side == 0 else sheet.position.x + i * 7
			draw_line(Vector2(x, sheet.position.y), Vector2(x, sheet.end.y), Color(0.1, 0.07, 0.03, 0.13 - i * 0.018), 7.0)
		for i in 15:
			var y := 118.0 + i * 33.0
			draw_line(Vector2(sheet.position.x + 40, y), Vector2(sheet.end.x - 34, y), Color(INK, 0.07), 1.0)
	if _picture.texture:
		draw_rect(Rect2(58, 68, 424, 249), Color(0.83, 0.8, 0.7))
	elif _empty.visible:
		draw_rect(Rect2(70, 80, 400, 225), Color(INK, 0.35), false, 1.5)
	if _at > 0:
		draw_colored_polygon([Vector2(30, 618), Vector2(48, 608), Vector2(48, 628)], Color(INK, 0.6))
	if _at < _pages.size() - 1:
		draw_colored_polygon([Vector2(size.x - 30, 618), Vector2(size.x - 48, 608), Vector2(size.x - 48, 628)], Color(INK, 0.6))


## Лист, который сейчас перелетает с одной стороны на другую.
func _draw_sheet() -> void:
	if _turning <= 0.0:
		return
	var half := size.x / 2.0
	var edge := half - cos(_turning * PI) * _way * (half - 16)
	var lift := sin(_turning * PI) * 26.0
	_sheet.draw_colored_polygon([Vector2(half, 12), Vector2(edge, 12 - lift), Vector2(edge, size.y - 12 - lift), Vector2(half, size.y - 12)], PAPER.darkened(0.12 + 0.2 * sin(_turning * PI)))
