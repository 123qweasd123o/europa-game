class_name Viewfinder
extends Control
## Надписи поверх картинки носовой камеры: курс, куда ведёт отметка, глубина, запись.
## Внизу слева эхолот: какое дно впереди. Справа маленький радар, чтобы не вертеть головой.
## Чёрный ящик рядом с лодкой взят в рамку.

const PALE := Color(0.75, 0.88, 0.8, 0.75)
const MARK := Color(0.95, 0.42, 0.28, 0.9)
const AHEAD := 150.0 ## сколько метров дна впереди показывает эхолот
const TALL := 45.0 ## сколько метров вверх и вниз помещается на нём
const SOUNDER := Vector2(196, 84)
const SMALL := 148.0 ## размер маленького радара
const BOX := Color(1.0, 0.62, 0.2, 0.95)
const BOX_SEEN := 110.0 ## с какого расстояния рамка находит чёрный ящик

var target := Vector3.INF
var radar: Texture2D ## картинка с большого радара
var recording := 0.0 ## сколько ещё горит красная точка записи

var _boat: Boat


func attach(boat: Boat) -> void:
	_boat = boat


## Где на картинке маленький радар и эхолот, в долях экрана: ночное зрение не должно их перекрашивать.
func keep_colours(glass: ShaderMaterial) -> void:
	var middle := size - Vector2(SMALL / 2.0 + 14, SMALL / 2.0 + 12)
	glass.set_shader_parameter("dial", Vector4(middle.x / size.x, middle.y / size.y, (SMALL / 2.0 + 3) / size.x, (SMALL / 2.0 + 3) / size.y))
	var top := size.y - 40 - SOUNDER.y
	glass.set_shader_parameter("plate", Vector4(16 / size.x, top / size.y, (16 + SOUNDER.x) / size.x, (top + SOUNDER.y) / size.y))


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
	_draw_boxes(font)
	_draw_sounder(font)
	if radar:
		draw_circle(size - Vector2(SMALL / 2.0 + 14, SMALL / 2.0 + 12), SMALL / 2.0 + 3, Color(0.0, 0.015, 0.018, 0.9))
		draw_texture_rect(radar, Rect2(size - Vector2(SMALL + 14, SMALL + 12), Vector2(SMALL, SMALL)), false, Color(1, 1, 1, 0.85))
	draw_string(font, Vector2(16, size.y - 16), tr("ui_v_depth") % _boat.depth(), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, PALE)
	if _boat.zoomed:
		draw_string(font, Vector2(size.x - 116, size.y - SMALL - 22), "x2.5", HORIZONTAL_ALIGNMENT_RIGHT, 100, 16, PALE)
	if _boat.night:
		draw_string(font, Vector2(16, 30), tr("ui_v_night"), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, PALE)
	if recording > 0.0 and fmod(recording, 0.8) > 0.3:
		draw_circle(Vector2(size.x - 24, 22), 6.0, Color(0.9, 0.15, 0.1))


## Рамка вокруг ближнего ящика и расстояние до него. Если он сбоку, стрелка у края показывает куда.
func _draw_boxes(font: Font) -> void:
	var eye := _boat.camera
	var best: BlackBox = null
	var gap := BOX_SEEN
	for box: BlackBox in get_tree().get_nodes_in_group("boxes"):
		var far := box.global_position.distance_to(_boat.global_position)
		if far < gap:
			gap = far
			best = box
	if not best:
		return
	var words := tr("ui_v_box") % [int(Map.place(best.id).n), roundi(gap)]
	var local := eye.global_transform.affine_inverse() * best.grip()
	var at := eye.unproject_position(best.grip()) if local.z < 0.0 else Vector2.INF
	if at == Vector2.INF or not Rect2(20, 50, size.x - 40, size.y - 90).has_point(at):
		var side := signf(local.x)
		var spot := Vector2(size.x / 2.0 + side * (size.x / 2.0 - 16.0), size.y * 0.42)
		draw_colored_polygon([spot, spot + Vector2(-side * 14, -10), spot + Vector2(-side * 14, 10)], BOX)
		draw_string(font, spot + Vector2(-20 - 140 if side > 0.0 else 20, 5), words, HORIZONTAL_ALIGNMENT_RIGHT if side > 0.0 else HORIZONTAL_ALIGNMENT_LEFT, 140, 15, BOX)
		return
	var half := clampf(900.0 / gap, 14.0, 70.0)
	var beat := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.005)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var tip := at + corner * half * beat
		draw_line(tip, tip - Vector2(corner.x * half * 0.45, 0), BOX, 2.0)
		draw_line(tip, tip - Vector2(0, corner.y * half * 0.45), BOX, 2.0)
	draw_string(font, at + Vector2(-90, half + 24), words, HORIZONTAL_ALIGNMENT_CENTER, 180, 15, BOX)


## Разрез дна прямо по курсу. Лодка слева на середине, красное дно выше неё. Пунктир: выше него скалы не прячут.
func _draw_sounder(font: Font) -> void:
	var frame := Rect2(Vector2(16, size.y - 40 - SOUNDER.y), SOUNDER)
	var here := _boat.global_position
	var nose := -_boat.global_basis.z
	var way := Vector2(nose.x, nose.z).normalized()
	draw_rect(frame, Color(0.0, 0.02, 0.025, 0.8))
	var columns := 49
	var wide := SOUNDER.x / columns
	for i in columns:
		var far := AHEAD * i / (columns - 1)
		var x := here.x + way.x * far
		var z := here.z + way.y * far
		var rock := Map.rock_at(x, z)
		var bottom := rock.x
		var tall := clampf((bottom - here.y + TALL) / TALL / 2.0, 0.02, 1.0) * SOUNDER.y
		var colour := Color(0.95, 0.3, 0.15, 0.85) if bottom > here.y - 3.0 else (Color(0.85, 0.65, 0.2, 0.7) if bottom > here.y - 9.0 else Color(0.25, 0.7, 0.6, 0.5))
		draw_rect(Rect2(frame.position.x + i * wide, frame.end.y - tall, wide - 1.0, tall), colour)
		var top := (minf(Map.limit_at(x, z), rock.y) - here.y + TALL) / TALL / 2.0
		if top < 1.0 and i % 2 == 0:
			draw_rect(Rect2(frame.position.x + i * wide, frame.end.y - maxf(top, 0.0) * SOUNDER.y, wide, 1.5), MARK)
	var level := frame.get_center().y
	draw_dashed_line(Vector2(frame.position.x + 12, level), Vector2(frame.end.x, level), Color(PALE, 0.5), 1.0, 5.0)
	draw_colored_polygon([Vector2(frame.position.x + 12, level), Vector2(frame.position.x + 1, level - 5), Vector2(frame.position.x + 1, level + 5)], PALE)
	draw_rect(frame, Color(PALE, 0.3), false, 1.0)
	draw_string(font, frame.position - Vector2(0, 6), tr("ui_v_ahead"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(PALE, 0.7))
