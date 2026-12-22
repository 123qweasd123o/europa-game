extends Node3D
## Расставляет всё, что есть в океане: обломки, карманы, кладку, животных.
## Кораллы и скалы появляются вокруг лодки и убираются, когда она уходит.

const CHUNK := 60.0
const SIGHT := 170.0
const CAVE := 2.0 ## во сколько раз пещера просторнее модели
const QUIET := 46.0 ## радиус тихого места

@export var boat: Boat
@export var smoke: Material
@export var water: Material ## гладь озера в Кармане

var pockets: Array[Dictionary] = []
var wrecks := {} ## id обломка -> модель
var _growth := {} # клетка карты -> узел с кораллами
var _sizes := {} # модель -> габариты


func _ready() -> void:
	for wreck: Dictionary in Map.data.wrecks:
		_place_wreck(wreck)
		if wreck.has("box"):
			var box := BlackBox.new()
			box.setup(wreck)
			box.add_to_group("boxes")
			add_child(box)
	_place_wreck(Map.data.probe)
	for pocket: Dictionary in Map.data.pockets:
		var cave := _open_cave(pocket)
		pockets.append({ id = pocket.id, name = pocket.name, position = cave.position, hidden = pocket.get("hidden", false) })
	var nest := _model("kladka")
	nest.position = Map.on_floor(Map.data.nest, 3.0)
	add_child(nest)
	var vent := _model("kuril")
	vent.scale = Vector3.ONE * 3.0
	vent.position = Map.on_floor(Map.data.vent, 4.0)
	add_child(vent)
	_smoke(self, vent.position + Vector3.UP * 30.0, 60.0)
	_dress_lake()
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	for group: Dictionary in Map.data.life:
		for i in int(group.count):
			var beast := Beast.new()
			beast.setup(group.id, Map.data.beasts[group.id], group, boat, rng)
			add_child(beast)


func _process(_delta: float) -> void:
	var here := Vector2i(floori(boat.position.x / CHUNK), floori(boat.position.z / CHUNK))
	var reach := ceili(SIGHT / CHUNK)
	for cell: Vector2i in _growth.keys():
		if absi(cell.x - here.x) > reach + 1 or absi(cell.y - here.y) > reach + 1:
			_growth[cell].queue_free()
			_growth.erase(cell)
	for ring in reach + 1:
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				var cell := here + Vector2i(x, y)
				if not _growth.has(cell):
					_grow(cell)
					return # по одной клетке за кадр, чтобы игра не дёргалась


## Тихое место: просторная пещера, сквозь которую можно проплыть. Старый отсек стоит у стены,
## середина свободна, вход смотрит туда, откуда приплывает игрок.
func _open_cave(pocket: Dictionary) -> Node3D:
	var cave := _model("karman")
	cave.scale = Vector3.ONE * CAVE
	cave.position = Map.on_floor(pocket, 19.0)
	var from := _place_before(pocket.id)
	cave.rotation.y = atan2(from.x - pocket.x, from.z - pocket.z)
	for mesh: MeshInstance3D in cave.find_children("*", "MeshInstance3D", true, false):
		if not mesh.name.contains("strata"):
			mesh.position.x += 15.0
	add_child(cave)
	for mesh: MeshInstance3D in cave.find_children("*", "MeshInstance3D", true, false):
		if mesh.name.contains("strata") or mesh.name.contains("karman_hull"):
			mesh.create_trimesh_collision()
	_glow(cave, Vector3(4.0, 2.0, 0.0), Color(1.0, 0.72, 0.4), 4.0, 46.0) # чтобы пещеру было видно издалека
	return cave


## Место предыдущего задания: оттуда игрок и приплывёт.
func _place_before(id: String) -> Dictionary:
	var before: Dictionary = Map.data.wrecks[0]
	for task: Dictionary in Map.data.goals:
		if task.get("target") == id:
			return before
		if task.get("target") and Map.place(task.target):
			before = Map.place(task.target)
	return before


func pocket_at(point: Vector3) -> Dictionary:
	for pocket in pockets:
		if pocket.position.distance_to(point) < QUIET:
			return pocket
	return {}


func _grow(cell: Vector2i) -> void:
	var patch := Node3D.new()
	_growth[cell] = patch
	add_child(patch)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell)
	for attempt in 7:
		var x := (cell.x + rng.randf()) * CHUNK
		var z := (cell.y + rng.randf()) * CHUNK
		var roll := rng.randf()
		var turn := rng.randf() * TAU
		var grow := rng.randf_range(0.7, 1.3)
		if x < 0 or z < 0 or x > Map.data.width or z > Map.data.depth or _taken(x, z):
			continue
		for plant: Dictionary in Map.zone_at(x).growth:
			roll -= plant.chance
			if roll < 0:
				_plant(patch, plant.model, Vector3(x, Map.floor_at(x, z), z), turn, grow)
				break


## Столб чёрного дыма над курильщиком.
func _smoke(parent: Node3D, point: Vector3, height: float) -> void:
	var sheet := QuadMesh.new()
	sheet.size = Vector2(height * 0.35, height)
	sheet.subdivide_depth = 12
	sheet.subdivide_width = 2
	for turn in 2:
		var plume := MeshInstance3D.new()
		plume.mesh = sheet
		plume.material_override = smoke
		plume.position = point + Vector3.UP * height * 0.48
		plume.rotation.y = turn * PI / 2
		plume.visibility_range_end = 200.0
		parent.add_child(plume)


func _glow(parent: Node3D, at: Vector3, colour: Color, energy: float, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = colour
	light.light_energy = energy
	light.omni_range = reach
	light.position = at
	parent.add_child(light)
	return light


## Рубикон и Карман: гладь озера, тёплый источник, живность на берегу и метангидрат на дне.
func _dress_lake() -> void:
	var middle := Vector3(Map.LAKE.x, Map.SURFACE, Map.LAKE.y)
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(190, 190)
	sheet.subdivide_width = 60
	sheet.subdivide_depth = 60
	var top := MeshInstance3D.new()
	top.mesh = sheet
	top.material_override = water
	top.position = middle
	add_child(top)
	_glow(self, middle + Vector3(30, 16, -14), Color(1.0, 0.72, 0.42), 45.0, 130.0)
	_glow(self, middle + Vector3(40, 6, 16), Color(1.0, 0.55, 0.3), 12.0, 45.0)
	_glow(self, middle + Vector3(-6, -14, 0), Color(0.15, 0.9, 0.8), 14.0, 60.0) # вода светится изнутри
	_glow(self, middle + Vector3(10, 34, 30), Color(0.45, 0.85, 1.0), 12.0, 100.0)
	_stand("rubicon_gate", Map.on_floor({ x = Map.GATE.x, z = Map.GATE.y }))
	for i in 9:
		var x := Map.GATE.x + 30.0 + i * 28.0
		var rib := _stand("rubicon_rib", Map.on_floor({ x = x, z = Map.lane(x) }), 1.1)
		rib.rotation.y = -atan2(Map.lane(x + 4.0) - Map.lane(x - 4.0), 8.0)
		var side := 11.0 if i % 2 else -11.0
		_stand("rubicon_eggs", Map.on_floor({ x = x + 14.0, z = Map.lane(x + 14.0) + side }), 0.9)
	_stand("lake_shore", middle + Vector3(34, 0, 0))
	_stand("lake_spring", middle + Vector3(46, 3.0, -30), 1.4)
	for i in 5:
		var angle := 1.0 + i * 1.1
		_stand("lake_hydrate", Map.on_floor({ x = middle.x - 10.0 + cos(angle) * 30.0, z = middle.z + sin(angle) * 34.0 }, 1.0), 1.6)
	for i in 9:
		var spot := Vector2.from_angle(i * 2.4) * (12.0 + i * 5.5)
		var roof := Map.roof_at(middle.x + spot.x, middle.z + spot.y)
		_stand("lake_ice", Vector3(middle.x + spot.x, roof - 1.0, middle.z + spot.y), 1.4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20
	for i in 46: # берег зарос тем, что у нас только в глубине
		var spot := Vector2(rng.randf_range(34, 74), rng.randf_range(-62, 62))
		if spot.length() < 78.0:
			_plant(self, ["veer", "blyudce", "puzyrnik", "bambuk", "trubochnik", "pero"].pick_random(),
				Map.on_floor({ x = middle.x + spot.x, z = middle.z + spot.y }), rng.randf() * TAU, rng.randf_range(0.6, 1.2))
	for i in 26: # светлячки в проходе, чтобы было видно, куда ползти
		var x := Map.GATE.x + 14.0 + i * 11.0
		var side := 9.0 if i % 2 else -9.0
		_plant(self, "organ" if i % 3 else "zvonar", Map.on_floor({ x = x, z = Map.lane(x) + side }), rng.randf() * TAU, 0.8)
		if i % 3 == 0:
			_glow(self, Map.on_floor({ x = x, z = Map.lane(x) + side }, 2.5), Color(0.2, 0.9, 0.8), 1.6, 15.0)


func _stand(id: String, at: Vector3, size := 1.0) -> Node3D:
	var model := _model(id)
	model.position = at
	model.scale = Vector3.ONE * size
	add_child(model)
	return model


func _plant(patch: Node3D, id: String, point: Vector3, turn: float, grow: float) -> void:
	var path: String = id if ResourceLoader.exists("res://models/%s.glb" % id) else "k_" + id
	var model := _model(path)
	if not _sizes.has(path):
		_sizes[path] = Map.bounds(model)
	var box: AABB = _sizes[path]
	var size: float = Map.data.sizes[id] * grow / box.size.y
	model.scale = Vector3.ONE * size
	model.rotation.y = turn
	model.position = point - Vector3.UP * (box.position.y + box.size.y * 0.06) * size
	patch.add_child(model)
	if id == "kuril":
		_smoke(patch, point + Vector3.UP * box.size.y * size * 0.85, 26.0)
		var heat := OmniLight3D.new()
		heat.light_color = Color(1.0, 0.4, 0.12)
		heat.light_energy = 4.0
		heat.omni_range = 18.0
		heat.position = point + Vector3.UP * box.size.y * size
		patch.add_child(heat)
	if id == "skala" or id == "kuril":
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var pillar := CylinderShape3D.new()
		pillar.height = box.size.y * size
		pillar.radius = box.size.x * size * 0.3
		shape.shape = pillar
		body.position = point + Vector3.UP * pillar.height * 0.4
		body.add_child(shape)
		body.add_to_group("rocks") # радар рисует их квадратиками
		body.set_meta("top", point.y + pillar.height * 0.9)
		patch.add_child(body)


## Не сажаем кораллы внутрь обломков, карманов и кладки.
func _taken(x: float, z: float) -> bool:
	var here := Vector2(x, z)
	for wreck: Dictionary in Map.data.wrecks:
		if here.distance_to(Vector2(wreck.x, wreck.z)) < wreck.length * 0.6:
			return true
	for pocket in pockets:
		if here.distance_to(Vector2(pocket.position.x, pocket.position.z)) < QUIET + 6.0:
			return true
	if x > Map.GATE.x - 80.0 and absf(z - Map.GATE.y) < 45.0:
		return true # вход в Рубикон
	return here.distance_to(Vector2(Map.data.nest.x, Map.data.nest.z)) < 30.0


func _place_wreck(wreck: Dictionary) -> void:
	var model := _model(wreck.model)
	var beam := model.find_child("lodka_beam")
	if beam:
		beam.free() # у мёртвой лодки фары не горят
	var box := Map.bounds(model)
	var size: float = wreck.length / box.size.x
	model.scale = Vector3.ONE * size
	model.rotation = Vector3(0.06, wreck.get("turn", 0.0), 0.1)
	model.position = Map.on_floor(wreck, -(box.position.y + box.size.y * 0.12) * size)
	if wreck.model.begins_with("wreck_"): # погибшие лодки уже в метрах, центр на оси корпуса
		model.scale = Vector3.ONE
		model.position = Map.on_floor(wreck, 2.6)
	add_child(model)
	wrecks[wreck.id] = model
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		if mesh.name.contains("hull") or mesh.name.contains("rust"):
			mesh.create_trimesh_collision()


## Чёрный ящик уже на борту: убираем его из моря.
func take_box(id: String) -> void:
	for box: BlackBox in get_tree().get_nodes_in_group("boxes"):
		if box.id == id:
			box.queue_free()


func _model(id: String) -> Node3D:
	return load("res://models/%s.glb" % id).instantiate()
