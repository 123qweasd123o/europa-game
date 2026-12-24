class_name ArmGlass
extends Control
## Разметка поверх картинки с руки: рамка вокруг ящика, метка клешни и сколько между ними.
## Ящик в хватке, всё становится зелёным: пора сжимать.

const PALE := Color(0.75, 0.88, 0.8, 0.85)
const READY := Color(0.4, 1.0, 0.55, 1.0)
const FAR := Color(0.95, 0.55, 0.28, 0.95)

var arm: Arm


func _process(_delta: float) -> void:
	if arm and arm.working:
		queue_redraw()


func _draw() -> void:
	if not arm or not arm.target or arm.step in ["", "home"]:
		return
	var camera := arm.boat.arm_camera
	var box := arm.target.grip()
	var claw := arm.tip()
	if camera.is_position_behind(box):
		return
	var at := camera.unproject_position(box)
	var ready := arm.step == "work" and arm.gap_to_box() < Arm.GRIP
	var colour := READY if ready else FAR
	var half := clampf(320.0 / box.distance_to(camera.global_position), 18.0, 90.0)
	_brackets(at, half, colour)
	if arm.step != "work":
		return
	var hand := camera.unproject_position(claw)
	if not ready:
		draw_dashed_line(hand, at, Color(colour, 0.5), 1.5, 7.0)
	draw_arc(hand, 13.0, 0, TAU, 24, READY if ready else PALE, 2.0)
	for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(hand + way * 13.0, hand + way * 21.0, READY if ready else PALE, 2.0)
	# Ящик дальше клешни или ближе: столбик справа, метка на середине значит достаём.
	var depth := camera.global_position.distance_to(box) - camera.global_position.distance_to(claw)
	var rail := Rect2(size.x - 34, size.y * 0.25, 10, size.y * 0.5)
	draw_rect(rail, Color(PALE, 0.35), false, 1.5)
	var y := rail.get_center().y - clampf(depth / 6.0, -1.0, 1.0) * rail.size.y * 0.5
	draw_line(Vector2(rail.position.x - 6, rail.get_center().y), Vector2(rail.end.x + 6, rail.get_center().y), PALE, 2.0)
	draw_rect(Rect2(rail.position.x - 3, y - 4, rail.size.x + 6, 8), READY if absf(depth) < Arm.GRIP * 0.7 else FAR)


func _brackets(at: Vector2, half: float, colour: Color) -> void:
	var arm_long := half * 0.45
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var tip := at + corner * half
		draw_line(tip, tip - Vector2(corner.x * arm_long, 0), colour, 2.5)
		draw_line(tip, tip - Vector2(0, corner.y * arm_long), colour, 2.5)
