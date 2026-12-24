class_name BlackBox
extends Node3D
## Чёрный ящик на вехе у обломка. Лампу на мачте и столб света над ней видно издалека,
## вблизи веха негромко звенит. На ящике номер лодки, клешня берёт его за ручку сверху.

const RING := 90.0 ## с какого расстояния слышно веху
const LAMP := Color(1.0, 0.5, 0.12)
const HANDLE := 0.7 ## ручка ящика над его серединой

static var _column: Mesh ## столб света, один на все ящики

var id: String ## id обломка

var _box: Node3D ## сам ящик, его берёт клешня
var _home: Transform3D
var _light := OmniLight3D.new()
var _halo: Node3D
var _beam := MeshInstance3D.new()


func setup(place: Dictionary) -> void:
	id = place.id
	position = Map.on_floor(place.box)
	var from := Map.route[maxi(Map.nearest_step(Vector2(position.x, position.z)) - 4, 0)]
	rotation.y = atan2(from.x - position.x, from.y - position.z) # ящиком к маршруту, чтобы его было видно издалека
	var stand: Node3D = load("res://models/veha.glb").instantiate()
	add_child(stand)
	_box = stand.find_child("box")
	_home = _box.transform
	for plate: Node3D in _box.find_children("num_*", "", true, false):
		plate.visible = plate.name == "num_%d" % int(place.n)
	var top: float = stand.find_child("lamp").position.y + 0.3
	_light.light_color = LAMP
	_light.omni_range = 26.0
	_light.position.y = top
	add_child(_light)
	_halo = Glow.halos(PackedVector3Array([Vector3.UP * top]), PackedColorArray([Color(LAMP, 1.0)]), PackedFloat32Array([5.0]))
	add_child(_halo)
	if not _column:
		_column = _make_column()
	_beam.mesh = _column
	_beam.position.y = top + 13.0
	_beam.extra_cull_margin = 8.0
	add_child(_beam)


static func _make_column() -> Mesh:
	var sheet := QuadMesh.new()
	sheet.size = Vector2(2.4, 26.0)
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/column.gdshader")
	paint.set_shader_parameter("colour", LAMP)
	sheet.material = paint
	return sheet


func _process(_delta: float) -> void:
	var beat := fmod(Time.get_ticks_msec() * 0.001, 2.0) # вспышка раз в две секунды, между ними ровный свет
	var flare := maxf(1.0 - beat * 2.2, 0.0)
	_light.light_energy = 5.0 + 22.0 * flare
	_halo.scale = Vector3.ONE * (0.8 + flare * 0.7)


## За что берёт клешня.
func grip() -> Vector3:
	return _box.global_position + Vector3.UP * HANDLE


## Клешня сняла ящик, веха остаётся тёмной.
func lift() -> void:
	remove_from_group("boxes")
	set_process(false)
	_light.visible = false
	_halo.visible = false
	_beam.visible = false


func hang(claw: Vector3) -> void:
	_box.global_position = claw - Vector3.UP * HANDLE


## Ящик на борту: у обломка стоит пустая тёмная веха.
func empty() -> void:
	lift()
	_box.queue_free()


## Ящик не донесли: он снова на вехе.
func put_back() -> void:
	_box.transform = _home
	add_to_group("boxes")
	set_process(true)
	for part: Node3D in [_light, _halo, _beam]:
		part.visible = true
