extends Node3D
## Расставляет всё, что есть в океане: обломки, горы с пещерами, кладку, животных.
## Скалы, камни и светящиеся растения появляются вокруг лодки и убираются, когда она уходит.
## Камни и горы лепит tools/make_land.py, здесь они только случайно раскладываются по дну.

const CHUNK := 60.0
const SIGHT := 170.0
const QUIET := 46.0 ## радиус тихого места
const PLANT_SEEN := 115.0 ## дальше от растения остаётся один ореол
const VIOLET := Color(0.8, 0.4, 1.0)
const BLUE := Color(0.3, 0.75, 1.0)
const GREEN := Color(0.35, 1.0, 0.6)
const AMBER := Color(1.0, 0.62, 0.28)
## Каким светом горит растение. Остальные не светятся.
const SHINE := {
	veer = VIOLET, puzyrnik = VIOLET, shtopor = BLUE, bambuk = BLUE, blyudce = BLUE, palcy = BLUE, organ = GREEN, pero = GREEN,
	pautinnik = GREEN, trubochnik = GREEN, korzina = AMBER, muholovka = AMBER, zvonar = AMBER, rzhavec = AMBER, mozgovik = AMBER,
}
const SIZES: Array[float] = [0.8, 1.0, 1.3] ## во сколько раз скала больше своей модели
const CLEAR := 13.0 ## столько метров вокруг маршрута свободны от больших скал
const BIG := ["spire", "stack", "arch", "cliff"] ## в эти можно врезаться, и они есть на радаре

@export var boat: Boat
@export var smoke: Material
@export var stone: Material ## тот же материал, что у дна
@export var water: Material ## гладь озера в Кармане

var pockets: Array[Dictionary] = []
var wrecks := {} ## id обломка -> модель
var glow := Glow.new()
var luck := 0 ## расклад скал и растений: в каждой новой игре свой, хранится в сохранении
var _growth := {} # клетка карты -> узел с растениями и камнями
var _rocks := {} # имя скалы -> Mesh
var _shapes := {} # имя скалы и размер -> форма для столкновений
var _caves := {} # имя горы -> Mesh


func _ready() -> void:
	glow.boat = boat
	add_child(glow)
	_rocks = _meshes("rocks")
	_caves = _meshes("caves")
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
	_dress_start()
	_dress_lake()
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	for group: Dictionary in Map.data.life:
		for i in int(group.count):
			var beast := Beast.new()
			beast.setup(group.id, Map.data.beasts[group.id], group, boat, rng)
			add_child(beast)
			beast.shine(glow)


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


func _meshes(file: String) -> Dictionary:
	var found := {}
	var scene: Node = load("res://models/%s.glb" % file).instantiate()
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		found[String(part.name)] = part.mesh
	scene.free()
	return found


## Тихое место: гора, сквозь которую идёт пещера. Старый отсек стоит у стены,
## середина свободна, вход смотрит туда, откуда приплывает игрок.
func _open_cave(pocket: Dictionary) -> Node3D:
	var cave := Node3D.new()
	cave.position = Map.on_floor(pocket, 19.0)
	var from := _place_before(pocket.id)
	cave.rotation.y = atan2(from.x - pocket.x, from.z - pocket.z)
	add_child(cave)
	var hill := MeshInstance3D.new()
	hill.mesh = _caves["cave_" + pocket.id]
	hill.material_override = stone
	hill.visibility_range_end = 240.0
	cave.add_child(hill)
	hill.create_trimesh_collision()
	var rooms := _model("karman")
	rooms.scale = Vector3.ONE * 2.0
	rooms.position.x = 27.0
	rooms.find_child("karman_strata").free() # стены теперь у горы свои
	cave.add_child(rooms)
	for mesh: MeshInstance3D in rooms.find_children("*", "MeshInstance3D", true, false):
		if mesh.name.contains("karman_hull"):
			mesh.create_trimesh_collision()
	_glow(cave, Vector3(4.0, 2.0, 0.0), Color(1.0, 0.72, 0.4), 4.0, 46.0) # чтобы пещеру было видно издалека
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pocket.id)
	for side: float in [1.0, -1.0]: # светящиеся кусты по краям обоих входов
		for i in 4:
			var spot := cave.transform * Vector3((14.0 + rng.randf() * 7.0) * (1.0 if i % 2 else -1.0), 0, side * rng.randf_range(44.0, 76.0))
			_plant(self, ["organ", "blyudce", "korzina", "veer"][i], Map.on_floor({ x = spot.x, z = spot.z }), rng.randf() * TAU, rng.randf_range(0.8, 1.2), i < 2)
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


## Раскладывает скалы и растения заново.
func shuffle(number: int) -> void:
	if number == luck:
		return
	luck = number
	for cell: Vector2i in _growth:
		_growth[cell].queue_free()
	_growth.clear()


## Одна клетка дна: случайная, но до конца игры одинаковая для этого места.
func _grow(cell: Vector2i) -> void:
	var patch := Node3D.new()
	_growth[cell] = patch
	add_child(patch)
	var corner := Vector2(cell) * CHUNK
	if corner.x < -1.0 or corner.y < -1.0 or corner.x >= Map.data.width or corner.y >= Map.data.depth:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([cell, luck])
	var spot := func() -> Vector2: return corner + Vector2(rng.randf(), rng.randf()) * CHUNK
	var zone := Map.zone_at(corner.x + CHUNK / 2.0)
	for kind: String in zone.get("cliffs", {}):
		if rng.randf() < zone.cliffs[kind]:
			_raise(patch, kind, spot.call(), rng)
	for i in rng.randi_range(2, 5):
		var at: Vector2 = spot.call()
		if not _taken(at.x, at.y) and _slope(at) < 0.7: # на крутом склоне из-под валуна торчал бы тёмный край
			_lay(patch, "boulder_%d" % rng.randi_range(1, 3), at, rng, rng.randf_range(0.5, 1.2))
	_scatter(patch, corner, rng)
	var shine: Array = [PackedVector3Array(), PackedColorArray(), PackedFloat32Array()]
	for group in rng.randi_range(int(zone.thickets[0]), int(zone.thickets[1])): # заросли: рядом светло, между ними черно
		var middle: Vector2 = spot.call()
		for i in rng.randi_range(2, 5):
			var at := middle + Vector2.from_angle(rng.randf() * TAU) * (sqrt(rng.randf()) * 8.0 if i else 0.0)
			var id := _pick(zone.growth, rng)
			if id and not _taken(at.x, at.y):
				_plant(patch, id, Map.on_floor({ x = at.x, z = at.y }), rng.randf() * TAU, rng.randf_range(0.7, 1.3), i < 2, shine)
	if not shine[0].is_empty():
		patch.add_child(Glow.halos(shine[0], shine[1], shine[2]))


func _pick(growth: Array, rng: RandomNumberGenerator) -> String:
	var sum := 0.0
	for plant: Dictionary in growth:
		sum += plant.chance
	var roll := rng.randf() * sum
	for plant: Dictionary in growth:
		roll -= plant.chance
		if roll < 0.0:
			return plant.model
	return ""


## Большая скала. Ставится по самой низкой точке под собой, поэтому ни один край не висит.
func _raise(patch: Node3D, kind: String, at: Vector2, rng: RandomNumberGenerator) -> void:
	var names: Array = _rocks.keys().filter(func(id: String) -> bool: return id.begins_with(kind))
	var id: String = names[rng.randi() % names.size()]
	var size := SIZES[rng.randi() % SIZES.size()]
	var box: AABB = (_rocks[id] as Mesh).get_aabb()
	var half := Vector2(box.size.x, box.size.z) * size / 2.0
	if _taken(at.x, at.y, maxf(half.x, half.y) + 6.0):
		return
	var rock := _lay(patch, id, at, rng, size)
	var key := "%s %s" % [id, size]
	if not _shapes.has(key):
		var faces := (_rocks[id] as Mesh).get_faces()
		for i in faces.size():
			faces[i] *= size
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		_shapes[key] = shape
	var body := StaticBody3D.new()
	body.transform = rock.transform.orthonormalized()
	var part := CollisionShape3D.new()
	part.shape = _shapes[key]
	body.add_child(part)
	body.add_to_group("rocks") # радар рисует их отдельно от дна
	body.set_meta("top", rock.position.y + box.end.y * size)
	body.set_meta("half", half * 0.8)
	patch.add_child(body)


## Кладёт камень на дно и чуть вдавливает в него.
func _lay(patch: Node3D, id: String, at: Vector2, rng: RandomNumberGenerator, size: float) -> MeshInstance3D:
	var rock := MeshInstance3D.new()
	rock.mesh = _rocks[id]
	rock.material_override = stone
	rock.visibility_range_end = 185.0
	rock.basis = Basis.from_euler(Vector3(rng.randfn() * 0.06, rng.randf() * TAU, rng.randfn() * 0.06)).scaled(Vector3.ONE * size)
	var box: AABB = rock.mesh.get_aabb()
	var low := Map.floor_at(at.x, at.y)
	for i in 4:
		var foot := rock.basis * Vector3(box.size.x * (0.35 if i % 2 else -0.35), 0, box.size.z * (0.35 if i < 2 else -0.35))
		low = minf(low, Map.floor_at(at.x + foot.x, at.y + foot.z))
	rock.position = Vector3(at.x, low - box.size.y * size * 0.03, at.y)
	patch.add_child(rock)
	return rock


## Мелкие камни одной картинкой на каждый вид.
func _scatter(patch: Node3D, corner: Vector2, rng: RandomNumberGenerator) -> void:
	for kind in range(1, 4):
		var places: Array[Transform3D] = []
		for i in rng.randi_range(8, 18):
			var at := corner + Vector2(rng.randf(), rng.randf()) * CHUNK
			if _in_hill(at.x, at.y):
				continue
			var size := rng.randf_range(0.35, 1.7) * rng.randf_range(0.6, 1.2)
			var tilt := Basis.from_euler(Vector3(rng.randfn() * 0.3, rng.randf() * TAU, rng.randfn() * 0.3)).scaled(Vector3(1, rng.randf_range(0.5, 1.1), 1) * size)
			places.append(Transform3D(tilt, Map.on_floor({ x = at.x, z = at.y }, -0.15 * size)))
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = _rocks["stone_%d" % kind]
		many.instance_count = places.size()
		for i in places.size():
			many.set_instance_transform(i, places[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		node.material_override = stone
		node.visibility_range_end = 120.0
		patch.add_child(node)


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


## Первое, что видно из кресла: скалы и огни впереди. Они стоят на месте в любой игре.
func _dress_start() -> void:
	var start := Vector2(Map.data.width * 0.045, Map.data.depth * 0.48)
	var first := Map.place(Map.data.goals[0].target)
	var ahead := (Vector2(first.x, first.z) - start).normalized().rotated(-0.35) # туда смотрит нос, как в game._place_start
	var side := ahead.orthogonal() * -1.0 # вправо
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for rock: Array in [["spire", 46.0, 20.0], ["cliff", 60.0, -30.0], ["stack", 44.0, -21.0], ["arch", 72.0, 6.0], ["spire", 78.0, 40.0]]:
		_raise(self, rock[0], start + ahead * rock[1] + side * rock[2], rng)
	for bush: Array in [["organ", 30.0, -11.0], ["pero", 34.0, -14.0], ["korzina", 33.0, 12.0], ["blyudce", 38.0, 15.0], ["korzina", 47.0, -3.0], ["organ", 62.0, -14.0], ["pero", 66.0, 14.0]]:
		var at: Vector2 = start + ahead * bush[1] + side * bush[2]
		_plant(self, bush[0], Map.on_floor({ x = at.x, z = at.y }), rng.randf() * TAU, rng.randf_range(0.9, 1.3), true)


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
				Map.on_floor({ x = middle.x + spot.x, z = middle.z + spot.y }), rng.randf() * TAU, rng.randf_range(0.6, 1.2), i % 4 == 0)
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


## Сажает растение. lamp: ему положена настоящая лампа. shine: куда записать его ореол.
func _plant(patch: Node3D, id: String, point: Vector3, turn: float, grow: float, lamp := false, shine: Array = []) -> void:
	var path := "res://models/%s.glb" % id
	if not ResourceLoader.exists(path):
		path = "res://models/k_%s.glb" % id
	var model := MeshInstance3D.new()
	model.mesh = Weld.file(path, "" if id == "kuril" else "moss") # moss это ровная подставка, на неровном дне она торчала
	model.visibility_range_end = PLANT_SEEN
	var box := model.mesh.get_aabb()
	var size: float = Map.data.sizes[id] * grow / box.size.y
	model.scale = Vector3.ONE * size
	model.rotation.y = turn
	model.position = point - Vector3.UP * (box.position.y + box.size.y * 0.06) * size
	patch.add_child(model)
	var tall := box.size.y * size
	if SHINE.has(id):
		var colour: Color = SHINE[id]
		if lamp:
			glow.add(model, Vector3(0, box.end.y + 0.8, 0), colour, 70.0 + tall * 7.0, 15.0 + tall * 2.0)
		if not shine.is_empty():
			shine[0].append(point + Vector3.UP * tall * 0.6)
			shine[1].append(Color(colour, 0.9))
			shine[2].append(2.5 + tall * 0.8)
	if id == "kuril":
		_smoke(patch, point + Vector3.UP * tall * 0.85, 26.0)
		var heat := OmniLight3D.new()
		heat.light_color = Color(1.0, 0.4, 0.12)
		heat.light_energy = 4.0
		heat.omni_range = 18.0
		heat.position = point + Vector3.UP * tall
		patch.add_child(heat)
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var pillar := CylinderShape3D.new()
		pillar.height = tall
		pillar.radius = box.size.x * size * 0.3
		shape.shape = pillar
		body.position = point + Vector3.UP * pillar.height * 0.4
		body.add_child(shape)
		body.add_to_group("rocks")
		body.set_meta("top", point.y + pillar.height * 0.9)
		body.set_meta("half", Vector2.ONE * pillar.radius)
		patch.add_child(body)


## Насколько крут склон: метров вверх на метр в сторону.
func _slope(at: Vector2) -> float:
	return Vector2(Map.floor_at(at.x + 3.0, at.y) - Map.floor_at(at.x - 3.0, at.y), Map.floor_at(at.x, at.y + 3.0) - Map.floor_at(at.x, at.y - 3.0)).length() / 6.0


## Место внутри горы с пещерой.
func _in_hill(x: float, z: float) -> bool:
	var rock := Map.rock_at(x, z)
	return rock.x > Map.floor_at(x, z) + 0.6 or rock.y < 1000.0


## Не ставим ничего внутрь обломков, пещер и кладки. room: сколько места надо вокруг.
func _taken(x: float, z: float, room := 0.0) -> bool:
	var here := Vector2(x, z)
	for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
		if here.distance_to(Vector2(wreck.x, wreck.z)) < wreck.length * 0.6 + room * 1.3:
			return true
	for pocket in pockets:
		var gap := here.distance_to(Vector2(pocket.position.x, pocket.position.z))
		if gap < QUIET + 6.0 or (room > 0.0 and gap < 95.0 + room):
			return true
	if _in_hill(x, z):
		return true
	if room > 0.0 and here.distance_to(Map.route[Map.nearest_step(here)]) < CLEAR + room:
		return true # здесь пролегает маршрут, и на нём стоят ящики
	for box: BlackBox in get_tree().get_nodes_in_group("boxes"):
		if here.distance_to(Vector2(box.position.x, box.position.z)) < 6.0 + room * 1.3:
			return true
	if room > 0.0 and here.distance_to(Vector2(Map.data.width * 0.045, Map.data.depth * 0.48)) < 26.0 + room:
		return true # здесь начинается игра
	if x > Map.GATE.x - 80.0 - room and absf(z - Map.GATE.y) < 45.0 + room:
		return true # вход в Рубикон
	return here.distance_to(Vector2(Map.data.nest.x, Map.data.nest.z)) < 30.0 + room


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
	var whole := MeshInstance3D.new()
	whole.mesh = Weld.whole(model)
	whole.visibility_range_end = 250.0
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		mesh.mesh = null # картинка теперь общая, здесь остались только столкновения
	model.add_child(whole)


## Чёрный ящик уже на борту: веха стоит пустой.
func take_box(id: String) -> void:
	for box: BlackBox in get_tree().get_nodes_in_group("boxes"):
		if box.id == id:
			box.empty()


func _model(id: String) -> Node3D:
	return load("res://models/%s.glb" % id).instantiate()
