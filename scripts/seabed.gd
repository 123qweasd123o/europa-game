extends Node3D
## Строит дно океана по карте высот кусками по 120 метров, вместе со столкновениями.

const CHUNK := 120.0
const CELL := 3.0

@export var material: Material


func _ready() -> void:
	for cz in int(Map.data.depth / CHUNK):
		for cx in int(Map.data.width / CHUNK):
			_build(Vector3(cx * CHUNK, 0, cz * CHUNK))


func _build(origin: Vector3) -> void:
	var n := int(CHUNK / CELL)
	var points := PackedVector3Array()
	var order := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var x := i * CELL
			var z := j * CELL
			points.append(Vector3(x, Map.floor_at(origin.x + x, origin.z + z), z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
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
	add_child(chunk)
	chunk.create_trimesh_collision()
