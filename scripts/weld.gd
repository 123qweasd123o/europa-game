class_name Weld
extends RefCounted
## Сваривает модель из многих кусочков в одну сетку: по одной поверхности на материал.
## Растений и обломков в кадре сотни, и видеокарте намного легче рисовать их целиком.

static var _done := {} ## путь к модели -> готовая сетка


## Модель из файла одной сеткой. skip: кусочки с таким концом имени не нужны.
static func file(path: String, skip := "") -> ArrayMesh:
	if not _done.has(path):
		var model: Node3D = load(path).instantiate()
		_done[path] = whole(model, skip)
		model.free()
	return _done[path]


static func whole(model: Node3D, skip := "") -> ArrayMesh:
	var tools := {} # материал -> SurfaceTool
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh or not part.visible or (skip and part.name.ends_with(skip)):
			continue
		var place := Transform3D.IDENTITY
		var node: Node3D = part
		while node != model:
			place = node.transform * place
			node = node.get_parent()
		for i in part.mesh.get_surface_count():
			var paint := part.get_active_material(i)
			if not tools.has(paint):
				tools[paint] = SurfaceTool.new()
			(tools[paint] as SurfaceTool).append_from(part.mesh, i, place)
	var mesh := ArrayMesh.new()
	for paint: Material in tools:
		(tools[paint] as SurfaceTool).commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, paint)
	return mesh
