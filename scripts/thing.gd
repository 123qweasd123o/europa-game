class_name Thing
extends RefCounted
## Одна вещь в лодке, которую можно нажать мышкой: кнопка, рычаг, лист, гнездо.
## Знает, попал ли в неё взгляд, и умеет светиться белой обводкой.

const OUTLINE := preload("res://shaders/outline.gdshader")

var id: String
var node: Node3D
var box: AABB ## габариты в координатах самой вещи
var quiet := false ## не обводить, хоть и можно нажать

var _meshes: Array[MeshInstance3D] = []
var _plain: Array[Material] = [] ## обычные материалы
var _marked: Array[Material] = [] ## те же, но с меткой для обводки
var _rings: Array[ShaderMaterial] = []
var _lit := false


func _init(name: String, source: Node3D) -> void:
	id = name
	node = source
	box = Map.bounds(source)
	for mesh: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		add(mesh)


func add(mesh: MeshInstance3D) -> void:
	var plain: Material = mesh.get_active_material(0)
	_meshes.append(mesh)
	_plain.append(plain)
	var marked := plain.duplicate() as BaseMaterial3D
	if marked: # пишем в трафарет, чтобы обводка легла только снаружи
		marked.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
		marked.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
		marked.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
		marked.stencil_reference = 1
	_marked.append(marked if marked else plain)
	var ring := ShaderMaterial.new()
	ring.shader = OUTLINE
	ring.render_priority = 10
	ring.set_shader_parameter("middle", mesh.get_aabb().get_center())
	ring.set_shader_parameter("half_size", mesh.get_aabb().size / 2.0)
	_rings.append(ring)


## Расстояние по лучу взгляда или INF, если мимо. Мелкие кнопки ловим с запасом.
func hit(from: Vector3, way: Vector3) -> float:
	if not node.is_visible_in_tree():
		return INF
	var back := node.global_transform.affine_inverse()
	var point: Variant = box.grow(0.012).intersects_ray(back * from, back.basis * way)
	return INF if point == null else (node.global_transform * (point as Vector3)).distance_to(from)


func light(on: bool) -> void:
	if on == _lit or quiet:
		return
	_lit = on
	for i in _meshes.size():
		if is_instance_valid(_meshes[i]):
			_meshes[i].set_surface_override_material(0, _marked[i] if on else _plain[i])
			_meshes[i].material_overlay = _rings[i] if on else null
