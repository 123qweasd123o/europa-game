extends Node3D
## Строит по карте дно или каменный свод Рубикона кусками по 60 метров, вместе со столкновениями.

const CHUNK := 60.0 ## мельче не надо, крупнее нельзя: на один кусок попадает не больше 16 огней

@export var material: Material
@export var ceiling := false ## свод вместо дна
@export var cell := 3.0


func _ready() -> void:
	for cz in int(Map.data.depth / CHUNK):
		for cx in int(Map.END / CHUNK):
			if cx * CHUNK >= Map.data.width and absf((cz + 0.5) * CHUNK - Map.GATE.y) > 180.0:
				continue # восточнее карты есть только Рубикон и озеро
			if ceiling and (cx + 1) * CHUNK < Map.GATE.x:
				continue # над открытой водой свода нет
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
			points.append(Vector3(x, Map.roof_at(at.x, at.y) if ceiling else Map.floor_at(at.x, at.y), z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			if points[a].y > Map.NO_ROOF * 0.5 or points[a + n + 1].y > Map.NO_ROOF * 0.5:
				continue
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
	chunk.visibility_range_end = 190.0
	add_child(chunk)
	chunk.create_trimesh_collision()
