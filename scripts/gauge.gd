class_name Gauge
extends Control
## Экран приборов справа от пульта: глубина, расстояние до дна, курс, корпус, заряд, реактор.

const GREEN := Color(0.55, 0.95, 0.8)
const AMBER := Color(1.0, 0.72, 0.3)
const RED := Color(1.0, 0.3, 0.2)

var target := Vector3.INF ## куда плыть

var _boat: Boat


func attach(boat: Boat) -> void:
	_boat = boat


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if not _boat:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.012, 0.035, 0.035))
	var blink := fmod(Time.get_ticks_msec() * 0.001, 0.6) < 0.35
	var high := _boat.above > 0.0
	_text("ui_g_depth", 22, 18, GREEN * 0.75)
	_text("%d" % _boat.depth(), 60, 42, (RED if blink else AMBER) if high else GREEN)
	_text(tr("ui_g_rise") if high else tr("ui_g_floor") % maxi(0, roundi(_boat.position.y - Map.floor_at(_boat.position.x, _boat.position.z))), 86, 19,
		RED if high or _boat.walls[4] < 0.35 else GREEN * 0.75)
	draw_line(Vector2(16, 98), Vector2(304, 98), GREEN * 0.35, 2.0)
	_text(tr("ui_g_course") % _boat.course(), 132, 30, GREEN)
	if target != Vector3.INF:
		var far := Vector2(target.x - _boat.position.x, target.z - _boat.position.z).length()
		_text(tr("ui_g_target") % _boat.course_to(target.x, target.z), 168, 30, AMBER)
		_text(tr("ui_g_far") % roundi(far), 194, 19, AMBER * 0.85)
	draw_line(Vector2(16, 206), Vector2(304, 206), GREEN * 0.35, 2.0)
	_bar("ui_g_hull", 224, _boat.hull / 100.0, _boat.hull < 35.0)
	_bar("ui_g_battery", 248, _boat.battery / 100.0, _boat.battery < 20.0)
	_bar("ui_g_strain", 272, _boat.strain, _boat.strain > 0.6 and blink)
	_text(tr("ui_g_dead") if _boat.adrift else tr("ui_g_reactor") % _boat.reactor, 310, 19, RED if _boat.adrift else GREEN)
	_text(tr("ui_g_speed") % absf(_boat.velocity.dot(_boat.basis.z)), 310, 19, GREEN, 170)


func _text(words: String, y: float, big: int, colour: Color, x := 18.0) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), tr(words), HORIZONTAL_ALIGNMENT_LEFT, -1, big, Color(colour, 1.0))


func _bar(words: String, y: float, share: float, alarm: bool) -> void:
	_text(words, y + 12, 19, GREEN * 0.75)
	var cells := 14
	for i in cells:
		var colour := RED if alarm else GREEN
		draw_rect(Rect2(130 + i * 12.5, y - 2, 9, 16), colour if float(i) / cells < share else GREEN * 0.18)
