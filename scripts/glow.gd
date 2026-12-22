class_name Glow
extends Node3D
## Свет живого. Светящихся растений и рыб сотни, настоящих ламп на всех не хватит,
## поэтому лампы переезжают к тем, кто сейчас ближе к лодке. Остальных видно по мягкому ореолу.

const LAMPS := 16
const REACH := 95.0 ## дальше свет всё равно тонет в воде
const CHECK := 0.3 ## раз во сколько секунд решаем, кому светить
const FADE := 1.6 ## как быстро лампа разгорается и гаснет, долей в секунду

var boat: Boat

var _spots: Array[Dictionary] = [] ## owner чей свет, at сдвиг от него, colour, power, reach, lamp номер лампы или -1
var _lamps: Array[OmniLight3D] = []
var _taken: Array = [] ## чей свет сейчас показывает каждая лампа
var _share: Array[float] = [] ## насколько она разгорелась
var _next := 0.0

static var _sheet: QuadMesh


func _ready() -> void:
	for i in LAMPS:
		var lamp := OmniLight3D.new()
		lamp.omni_attenuation = 1.1
		lamp.visible = false
		add_child(lamp)
		_lamps.append(lamp)
		_taken.append({})
		_share.append(0.0)


## Просит светить: owner это растение, рыба или целая клетка дна, at место внутри него.
func add(owner_node: Node3D, at: Vector3, colour: Color, power: float, reach: float) -> void:
	_spots.append({ owner = owner_node, at = at, colour = colour, power = power, reach = reach })


func _process(delta: float) -> void:
	_next -= delta
	if _next < 0.0:
		_next = CHECK
		_choose()
	for i in LAMPS:
		var spot: Dictionary = _taken[i]
		var alive: bool = not spot.is_empty() and is_instance_valid(spot.owner)
		_share[i] = move_toward(_share[i], 1.0 if alive and spot.on else 0.0, delta * FADE)
		var lamp := _lamps[i]
		lamp.visible = _share[i] > 0.0 and alive
		if not lamp.visible:
			_taken[i] = {}
			_share[i] = 0.0
			continue
		lamp.global_position = spot.owner.global_transform * spot.at
		var lit: float = spot.owner.get("lit") if spot.owner is Beast else 1.0
		lamp.light_energy = spot.power * _share[i] * lit * (0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.0009 + i * 1.7))


## Ближе всех к лодке, а то, что впереди, важнее того, что сзади.
func _choose() -> void:
	_spots = _spots.filter(func(spot: Dictionary) -> bool: return is_instance_valid(spot.owner))
	var here := boat.global_position
	var nose := -boat.global_basis.z
	var near: Array[Dictionary] = []
	for spot in _spots:
		spot.on = false
		var way: Vector3 = spot.owner.global_transform * spot.at - here
		var far := way.length()
		if far > REACH or not spot.owner.visible:
			continue
		spot.far = far * (1.0 if way.dot(nose) > 0.0 else 1.8) - spot.reach * 1.5 # большой свет важнее мелкого
		near.append(spot)
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.far < b.far)
	near = near.slice(0, LAMPS)
	for spot in near:
		spot.on = true
	for spot in near:
		if _taken.any(func(other: Dictionary) -> bool: return is_same(other, spot)):
			continue
		var free := _taken.find_custom(func(other: Dictionary) -> bool: return other.is_empty())
		if free < 0:
			return # все ещё догорают, займём лампу в следующий раз
		_taken[free] = spot
		_share[free] = 0.0
		_lamps[free].light_color = spot.colour
		_lamps[free].omni_range = spot.reach


## Ореолы одной картинкой: points это места, colours цвет и сила, sizes ширина в метрах.
static func halos(points: PackedVector3Array, colours: PackedColorArray, sizes: PackedFloat32Array) -> MultiMeshInstance3D:
	if not _sheet:
		_sheet = QuadMesh.new()
		var paint := ShaderMaterial.new()
		paint.shader = load("res://shaders/halo.gdshader")
		_sheet.material = paint
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = _sheet
	many.instance_count = points.size()
	for i in points.size():
		many.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * sizes[i]), points[i]))
		many.set_instance_color(i, colours[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 12.0
	return node
