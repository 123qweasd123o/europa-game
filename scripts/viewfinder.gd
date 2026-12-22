class_name Viewfinder
extends Control
## Надписи поверх картинки носовой камеры: курс, куда ведёт отметка, глубина, запись.

const PALE := Color(0.75, 0.88, 0.8, 0.75)
const MARK := Color(0.95, 0.42, 0.28, 0.9)

var target := Vector3.INF
var recording := 0.0 ## сколько ещё горит красная точка записи

var _boat: Boat


func attach(boat: Boat) -> void:
	_boat = boat


func _process(delta: float) -> void:
	recording = maxf(recording - delta, 0.0)
	queue_redraw()


func _draw() -> void:
	if not _boat:
		return
	var font := get_theme_default_font()
	var middle := size.x / 2.0
	var course := -rad_to_deg(_boat.rotation.y)
	for i in range(-9, 10): # лента курса: деление каждые пять градусов
		var degree := (roundi(course / 5.0) + i) * 5
		var x := middle + (degree - course) * 7.0
		var fade := 1.0 - absf(x - middle) / 260.0
		if fade <= 0.0:
			continue
		var long := posmod(degree, 15) == 0
		draw_line(Vector2(x, 14), Vector2(x, 22 if long else 18), Color(PALE, PALE.a * fade), 1.5)
		if posmod(degree, 30) == 0:
			draw_string(font, Vector2(x - 25, 38), "%03d" % posmod(degree, 360), HORIZONTAL_ALIGNMENT_CENTER, 50, 14, Color(PALE, PALE.a * fade))
	draw_colored_polygon([Vector2(middle, 12), Vector2(middle - 5, 4), Vector2(middle + 5, 4)], PALE)
	if target != Vector3.INF:
		var off := wrapf(_boat.course_to(target.x, target.z) - course, -180.0, 180.0)
		var x := middle + clampf(off * 7.0, -250.0, 250.0)
		draw_colored_polygon([Vector2(x, 24), Vector2(x - 6, 13), Vector2(x + 6, 13)], MARK)
	draw_string(font, Vector2(16, size.y - 16), tr("ui_v_depth") % _boat.depth(), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, PALE)
	if _boat.zoomed:
		draw_string(font, Vector2(size.x - 116, size.y - 16), "x2.5", HORIZONTAL_ALIGNMENT_RIGHT, 100, 16, PALE)
	if recording > 0.0 and fmod(recording, 0.8) > 0.3:
		draw_circle(Vector2(size.x - 24, 22), 6.0, Color(0.9, 0.15, 0.1))
