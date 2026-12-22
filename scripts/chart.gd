class_name Chart
extends Control
## Карта на столе: рельеф дна, где мы, куда плыть и что уже найдено.

const STEP := 5.0 ## метров в одной точке рельефа
const RING := 18.0 ## метров между линиями высоты

var boat: Boat
var goal := {} ## место текущего задания
var marks: Array = [] ## кресты погибших лодок
var seen := {} ## где уже были
var known: Array = [] ## карманы, которые видно на карте

var _relief: ImageTexture


func open(at: Boat, target: Dictionary, wrecks: Array, pockets: Array, places: Dictionary) -> void:
	boat = at
	goal = target
	marks = wrecks
	seen = places
	known = pockets
	if not _relief:
		_relief = _draw_relief()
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
			var paper := Color(0.72, 0.67, 0.53).lerp(Color(0.52, 0.51, 0.42), clampf(height / Map.HEIGHT, 0.0, 1.0))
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
	var ink := Color(0.12, 0.13, 0.12)
	for x in range(0, 2401, 400):
		draw_line(_spot(x, 0), _spot(x, Map.data.depth), Color(ink, 0.18))
	for z in range(0, 1201, 400):
		draw_line(_spot(0, z), _spot(Map.data.width, z), Color(ink, 0.18))
	var font := get_theme_default_font()
	for wreck: Dictionary in marks:
		var at := _spot(wreck.x, wreck.z)
		var line := Color(0.35, 0.08, 0.05) if seen.has(wreck.id) else ink
		draw_line(at + Vector2(-6, -6), at + Vector2(6, 6), line, 3.0)
		draw_line(at + Vector2(-6, 6), at + Vector2(6, -6), line, 3.0)
		draw_string(font, at + Vector2(9, 6), str(int(wreck.n)), HORIZONTAL_ALIGNMENT_LEFT, -1, 19, line)
	for pocket: Dictionary in known:
		var at := _spot(pocket.position.x, pocket.position.z)
		draw_arc(at, 8.0, 0, TAU, 20, Color(0.03, 0.36, 0.33), 4.0)
	if goal:
		var at := _spot(goal.x, goal.z)
		draw_arc(at, 13.0, 0, TAU, 24, Color(0.75, 0.12, 0.08), 3.0)
		draw_dashed_line(_spot(boat.position.x, boat.position.z), at, Color(0.75, 0.12, 0.08, 0.7), 2.0, 9.0)
	var here := _spot(boat.position.x, boat.position.z)
	var nose := Vector2(-boat.basis.z.x, -boat.basis.z.z).normalized()
	draw_colored_polygon([here + nose * 13.0, here + nose.rotated(2.4) * 9.0, here + nose.rotated(-2.4) * 9.0], Color(0.05, 0.05, 0.06))


func _spot(x: float, z: float) -> Vector2:
	return Vector2(minf(x / Map.data.width, 0.995) * size.x, z / Map.data.depth * size.y)
