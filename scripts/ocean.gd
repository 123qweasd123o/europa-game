extends Node3D
## Расставляет всё, что есть в океане: обломки, карманы, кладку, животных.
## Кораллы и скалы появляются вокруг лодки и убираются, когда она уходит.

const CHUNK := 60.0
const SIGHT := 170.0

@export var boat: Boat

var pockets: Array[Dictionary] = []
var _growth := {} # клетка карты -> узел с кораллами
var _sizes := {} # модель -> габариты


func _ready() -> void:
	for wreck: Dictionary in Map.data.wrecks:
		_place_wreck(wreck)
	_place_wreck(Map.data.probe)
	for pocket: Dictionary in Map.data.pockets:
		var cave := _model("karman")
		cave.position = Map.on_floor(pocket, 12.0)
		add_child(cave)
		pockets.append({ id = pocket.id, name = pocket.name, position = cave.position })
	var nest := _model("kladka")
	nest.position = Map.on_floor(Map.data.nest, 3.0)
	add_child(nest)
	var vent := _model("kuril")
	vent.scale = Vector3.ONE * 3.0
	vent.position = Map.on_floor(Map.data.vent, 4.0)
	add_child(vent)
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


func pocket_at(point: Vector3) -> Dictionary:
	for pocket in pockets:
		if pocket.position.distance_to(point) < 32.0:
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
	if id == "skala" or id == "kuril":
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var pillar := CylinderShape3D.new()
		pillar.height = box.size.y * size
		pillar.radius = box.size.x * size * 0.3
		shape.shape = pillar
		body.position = point + Vector3.UP * pillar.height * 0.4
		body.add_child(shape)
		patch.add_child(body)


## Не сажаем кораллы внутрь обломков, карманов и кладки.
func _taken(x: float, z: float) -> bool:
	var here := Vector2(x, z)
	for wreck: Dictionary in Map.data.wrecks:
		if here.distance_to(Vector2(wreck.x, wreck.z)) < wreck.length * 0.6:
			return true
	for pocket in pockets:
		if here.distance_to(Vector2(pocket.position.x, pocket.position.z)) < 34.0:
			return true
	return here.distance_to(Vector2(Map.data.nest.x, Map.data.nest.z)) < 30.0


func _place_wreck(wreck: Dictionary) -> void:
	var model := _model(wreck.model)
	var beam := model.find_child("lodka_beam")
	if beam:
		beam.free() # у мёртвой лодки фары не горят
	var box := Map.bounds(model)
	var size: float = wreck.length / box.size.x
	model.scale = Vector3.ONE * size
	model.rotation = Vector3(0.06, hash(wreck.name) % 628 / 100.0, 0.1)
	model.position = Map.on_floor(wreck, -(box.position.y + box.size.y * 0.12) * size)
	add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		if mesh.name.contains("hull") or mesh.name.contains("rust"):
			mesh.create_trimesh_collision()


func _model(id: String) -> Node3D:
	return load("res://models/%s.glb" % id).instantiate()
