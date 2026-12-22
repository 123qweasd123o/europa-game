extends Node3D
## Строит по карте дно или лёд кусками по 120 метров, вместе со столкновениями.

const CHUNK := 120.0

@export var material: Material
@export var ceiling := false ## лёд вместо дна
@export var cell := 3.0


func _ready() -> void:
	for cz in int(Map.data.depth / CHUNK):
		for cx in int(Map.END / CHUNK):
			if cx * CHUNK >= Map.data.width and absf((cz + 0.5) * CHUNK - Map.GATE.y) > CHUNK * 1.5:
				continue # восточнее карты есть только Рубикон и озеро
			_build(Vector3(cx * CHUNK, 0, cz * CHUNK))


func _build(origin: Vector3) -> void:
	var n := int(CHUNK / cell)
	var points := PackedVector3Array()
	var order := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var x := i * cell
			var z := j * cell
			var at := Vector2(origin.x + x, origin.z + z)
			points.append(Vector3(x, Map.ice_at(at.x, at.y) if ceiling else Map.floor_at(at.x, at.y), z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			if ceiling:
				order.append_array([a, a + n + 1, a + 1, a + 1, a + n + 1, a + n + 2])
			else:
				order.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var chunk := MeshInstance3D.new()
	chunk.mesh = mesh
	chunk.material_override = material
	chunk.position = origin
	chunk.visibility_range_end = 260.0
	add_child(chunk)
	chunk.create_trimesh_collision()
