class_name Interior
extends Node3D
## Лодка изнутри: кнопки и рычаги, экраны, окошки, лампы, пробоины, ящики в стойке.
## Что делает каждая кнопка, решает game.gd, здесь только её движение и обводка.

signal leaked
signal patched
signal struck ## удар выбил предохранитель

const FRONT := -2.2 ## ближе к носу от этой черты виден большой экран
const REACH := 1.9 ## как далеко игрок дотягивается рукой
const PATCH_TIME := 3.0 ## сколько держать пробоину
const LEAK_DAMAGE := 0.35 ## % корпуса в секунду от каждой
const STRIKE := 24.0 ## такой удар выбивает предохранитель
const LAMP := 0.0 ## потолочные лампы не горят: светят только экраны и реактор
const SCREENS := { screen = [0.5, 3.6], screen_echo = [0.25, 1.6], screen_gauge = [0.25, 1.6], screen_arm = [0.3, 1.6] } ## свет экранов: яркость и на сколько метров
const PUSH := 0.012 ## ход кнопки
const POWER_TURN: Array[float] = [0.7, 0.7, 0.0, -0.7] ## поворот рычага для ступеней 0..3
## Где может пробить корпус. Струя бьёт внутрь.
const HOLES: Array[Vector3] = [
	Vector3(-1.5, 1.05, -2.45), Vector3(1.5, 1.35, -2.6), Vector3(1.5, 0.6, 1.3),
	Vector3(-1.42, 0.5, 1.75), Vector3(1.42, 1.6, 2.75), Vector3(-1.42, 1.65, 2.8),
]

@export var boat: Boat
@export var player: Player

var hover := "" ## на что смотрит игрок
var lever := 0.0 ## рычаг глубины: 1 вверх, -1 вниз
var awake := false ## игра идёт, большой экран показывает море
var carrying := "" ## какой ящик в руках
var tray := "" ## какой ящик ждёт в шлюзе
var fused := true ## предохранитель цел

var _things := {} ## имя узла -> Thing
var _offer := Callable() ## спрашивает у игры, что сейчас можно нажать
var _down := {} ## какие кнопки утоплены
var _leaks := {} ## номер дыры -> струя
var _patching := 0.0
var _blackout := 0.0
var _lamps: Array[OmniLight3D] = []
var _screens := {} ## screen, screen_echo, screen_gauge, screen_arm -> материал
var _panes: Array[Node3D] = []
var _glass := ShaderMaterial.new()
var _shine := {} ## свет от каждого экрана
var _box: Node3D ## ящик, который носят в руках
var _box_home: Transform3D

@onready var gauge: Gauge = %Gauge
@onready var echo: Echo = %Echo
@onready var finder: Viewfinder = boat.get_node("%Finder")


func _ready() -> void:
	_rebuild_night_button()
	_lay_book()
	var names := "btn_fwd btn_back btn_left btn_right lever_depth btn_camera btn_lamp btn_night btn_shock btn_decoy \
btn_arm arm_left arm_right arm_up arm_down arm_out arm_in arm_grip lever_power fuse chart book seat tape_player tray_door pull_buoy".split(" ", false)
	for i in range(1, 9):
		names.append("note_%d" % i)
	for i in range(1, 20):
		names.append("slot_%d" % i)
	_things["arm_screen"] = Thing.new("arm_screen", part("screen_arm"))
	_things["arm_screen"].quiet = true
	for id in names:
		_things[id] = Thing.new(id, part(id))
		if id.begins_with("slot_"): # целимся в передний край полки, иначе верхние полки мешают нижним
			_things[id].box = AABB(Vector3(0.17, -0.175, -0.19), Vector3(0.034, 0.37, 0.38))
	_box = part("box_in_hand")
	_box_home = _box.transform
	_box.visible = false
	part("hatch").rotation.y = PI
	for i in range(1, 4):
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1, 0.72, 0.42)
		lamp.omni_range = 2.9
		lamp.omni_attenuation = 1.5
		lamp.position = part("light_%d" % i).position - Vector3.UP * 0.12
		add_child(lamp)
		_lamps.append(lamp)
	%ReactorLight.position = part("light_reactor").position
	_screen("screen", boat.picture("BowView"))
	_screen("screen_arm", boat.picture("ArmView"))
	_screen("screen_gauge", (%GaugeView as SubViewport).get_texture())
	_screen("screen_echo", (%EchoView as SubViewport).get_texture())
	finder.radar = (%EchoView as SubViewport).get_texture()
	finder.keep_colours(_screens.screen)
	_glass.shader = load("res://shaders/window.gdshader")
	_glass.set_shader_parameter("sea", boat.picture("WindowView"))
	_glass.set_shader_parameter("murk", load("res://textures/noise.tres"))
	for id: String in ["porthole_bow", "porthole_left", "porthole_right"]:
		var pane := part(id)
		pane.position += (Vector3(0, 1.4, -2) - pane.position).normalized() * 0.03 # стекло чуть внутрь, чтобы его не закрывал корпус
		_panes.append(pane)
		for mesh: MeshInstance3D in pane.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = _glass


## Кнопка радара из модели стала кнопкой ночного зрения: другое имя и другой значок.
## Значки на всех кнопках чуть светятся, иначе в темноте их не найти.
func _rebuild_night_button() -> void:
	%Room.find_child("btn_ping", true, false).name = "btn_night"
	for mesh: MeshInstance3D in %Room.find_children("*_i_*", "MeshInstance3D", true, false):
		var sign_paint: StandardMaterial3D = mesh.mesh.surface_get_material(0).duplicate()
		if mesh.name.contains("i_ping"):
			sign_paint.albedo_texture = load("res://textures/i_night.png")
		sign_paint.emission_enabled = true
		sign_paint.emission_texture = sign_paint.albedo_texture
		sign_paint.emission_energy_multiplier = 0.22
		mesh.material_override = sign_paint
	for mesh: MeshInstance3D in %Room.find_children("*_lampW", "MeshInstance3D", true, false):
		var dead: StandardMaterial3D = mesh.mesh.surface_get_material(0).duplicate()
		dead.emission_enabled = false
		dead.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		dead.albedo_color = Color(0.25, 0.25, 0.22)
		mesh.material_override = dead


## Тетрадь 19-го экипажа лежит на столе поверх карты. Она была в ящике лодки 18, до него её нет.
func _lay_book() -> void:
	var book: Node3D = load("res://models/book.glb").instantiate()
	book.name = "book"
	%Room.add_child(book)
	book.position = Vector3(-0.99, 0.845, -2.88)
	book.rotation.y = 0.35
	book.visible = false


func give_book(yes: bool) -> void:
	part("book").visible = yes


func part(id: String) -> Node3D:
	return %Seat if id == "seat" else %Room.find_child(id, true, false)


## Глаза того, кто сидит в кресле: экран прямо перед лицом.
func helm_eye() -> Transform3D:
	return global_transform * Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(0, 1.32, -3.87))


## Глаза у пульта руки: экран крупно, кнопки внизу.
func arm_eye() -> Transform3D:
	var stand := part("eye_arm").position
	return global_transform * Transform3D(Basis(Vector3.UP, -PI / 2) * Basis(Vector3.RIGHT, -0.42), stand + Vector3(0.0, 0.03, 0.0))


func setup(offer: Callable) -> void:
	_offer = offer


func _screen(id: String, picture: Texture2D) -> void:
	var glass := ShaderMaterial.new()
	glass.shader = load("res://shaders/crt.gdshader")
	glass.set_shader_parameter("picture", picture)
	if id in ["screen_gauge", "screen_echo"]:
		glass.set_shader_parameter("grey", 0.0)
	for mesh: MeshInstance3D in part(id).find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = glass
	_screens[id] = glass
	glass.set_shader_parameter("night_eye", 1.0 if id in ["screen", "screen_arm"] else 0.0)
	var light := OmniLight3D.new()
	light.light_color = Color(0.5, 0.9, 0.95) if id == "screen" else Color(0.4, 0.95, 0.75)
	light.omni_range = SCREENS[id][1]
	light.omni_attenuation = 1.3
	add_child(light)
	var face := Map.bounds(part(id)).get_center()
	light.position = to_local(part(id).to_global(face)) # чуть перед стеклом, в сторону середины каюты
	light.position += (Vector3(0, light.position.y, light.position.z + 0.9) - light.position).limit_length(0.35)
	_shine[id] = light


func _process(delta: float) -> void:
	_point()
	_move_parts(delta)
	_look_out()
	_draw_screens()
	_draw_lamps(delta)
	boat.leaks = _leaks.size()
	boat.hurt(_leaks.size() * LEAK_DAMAGE * delta, "")


## Куда показывает игрок. Обводка только у того, что сейчас и правда можно нажать.
func _point() -> void:
	var best := ""
	if not player.frozen and _offer.is_valid():
		var from := player.eyes.global_position
		var way := player.pointing()
		var closest := REACH
		for id: String in _things:
			var gap: float = _things[id].hit(from, way)
			if gap < closest and _offer.call(id) != "":
				closest = gap
				best = id
	if best == hover:
		return
	if _things.has(hover):
		_things[hover].light(false)
	hover = best
	if hover:
		_things[hover].light(true)


## Куда на экране руки показывает мышь, в долях экрана. Мимо экрана: INF.
func arm_cursor() -> Vector2:
	var glass := part("screen_arm")
	var back := glass.global_transform.affine_inverse()
	var from := back * player.eyes.global_position
	var way := back.basis * player.pointing()
	var box: AABB = _things.arm_screen.box
	var spot := from - way * from.z / way.z
	var share := Vector2((spot.x - box.position.x) / box.size.x, 1.0 - (spot.y - box.position.y) / box.size.y)
	return share if Rect2(0, 0, 1, 1).has_point(share) else Vector2.INF


func press(id: String, down: bool) -> void:
	_down[id] = down


func _move_parts(delta: float) -> void:
	for id: String in _things:
		if (id.begins_with("btn_") or id.begins_with("arm_")) and id != "arm_screen":
			var node: Node3D = _things[id].node
			if not node.has_meta("rest"):
				node.set_meta("rest", node.position)
			var rest: Vector3 = node.get_meta("rest")
			var to := rest - node.basis.z.normalized() * (PUSH if _down.get(id, false) else 0.0)
			node.position = node.position.lerp(to, minf(delta * 22.0, 1.0))
	var depth := part("lever_depth")
	depth.rotation.x = lerpf(depth.rotation.x, 0.12 - lever * (0.62 if lever > 0.0 else 0.48), minf(delta * 14.0, 1.0))
	var power := part("lever_power")
	power.rotation.z = lerpf(power.rotation.z, POWER_TURN[boat.reactor], minf(delta * 7.0, 1.0))


## Окошки рисуют море, только когда игрок может их видеть.
func _look_out() -> void:
	var seen := false
	for pane in _panes:
		var gap := pane.global_position.distance_to(player.eyes.global_position)
		seen = seen or (gap < 5.0 and player.eyes.is_position_in_frustum(pane.global_position))
	boat.watch("WindowView", seen)
	if seen:
		var eye := global_transform.affine_inverse() * player.eyes.global_transform
		eye.origin.y -= 1.05 # пол лодки ниже оси корпуса
		boat.window.global_transform = boat.global_transform * eye
		boat.window.fov = player.eyes.fov
		var full := get_viewport().get_visible_rect().size
		var small := Vector2i(roundi(270.0 * full.x / full.y), 270)
		if boat.picture("WindowView").get_size() != Vector2(small):
			(boat.get_node("%WindowView") as SubViewport).size = small


func _draw_screens() -> void:
	var live := 1.0 if powered() else 0.0
	for id: String in _screens:
		var glass: ShaderMaterial = _screens[id]
		glass.set_shader_parameter("power", live if id != "screen_arm" or %Reach.visible else live * 0.12)
		glass.set_shader_parameter("hit", boat.trauma * boat.trauma)
		glass.set_shader_parameter("gain", Settings.bright)
	finder.visible = awake
	if awake:
		boat.watch("BowView", powered() and player.eyes.global_position.z < FRONT)
	_glass.set_shader_parameter("gain", Settings.bright)
	for id: String in _shine:
		var light: OmniLight3D = _shine[id]
		var on: bool = powered() and (id != "screen_arm" or %Reach.visible or player.global_position.z > FRONT)
		light.light_energy = lerpf(light.light_energy, SCREENS[id][0] * (1.0 - 0.7 * float(_blackout > 0.0) * randf()) * (1.0 + sin(Time.get_ticks_msec() * 0.013) * 0.03) if on else 0.0, 0.3)
	_shine.screen.light_color = Color(0.42, 0.62, 0.5) if boat.night else Color(0.5, 0.9, 0.95)


func _draw_lamps(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	%ReactorLight.light_energy = 0.0 if boat.adrift else 0.8 + boat.heat * 0.5 + sin(t * 4.0) * 0.08 + sin(t * 11.0) * 0.04
	%ReactorFront.light_energy = %ReactorLight.light_energy * 0.45
	_blackout = maxf(_blackout - delta, 0.0)
	for lamp in _lamps:
		var light := LAMP if boat.battery > 15.0 else LAMP * 0.5
		if not powered():
			light = 0.02
		elif boat.adrift:
			light = LAMP * 0.35
		if _blackout > 0.0:
			light *= randf_range(0.0, 0.8)
		lamp.light_energy = lerpf(lamp.light_energy, light + sin(t * 1.3 + lamp.position.z) * 0.03, minf(delta * 20.0, 1.0))
	var danger := boat.hull < 30.0 or not _leaks.is_empty() or boat.above > 0.0
	%Alarm.light_energy = (0.5 + 0.5 * sin(t * 3.0)) * 0.9 if danger else 0.0


func powered() -> bool:
	return fused and boat.battery > 0.0


## Лампы моргают.
func flicker(seconds: float) -> void:
	_blackout = maxf(_blackout, seconds)


func blow_fuse() -> void:
	fused = false
	%Sparks.restart()


## Удар: гаснет свет, трясёт, сильный может пробить корпус или выбить предохранитель.
func jolt(amount: float, kind: String) -> void:
	_blackout = 0.3 + amount * 0.04
	player.trauma = minf(player.trauma + 0.3 + amount * 0.02, 1.0)
	%Sparks.restart()
	if amount >= STRIKE and fused:
		struck.emit()
	elif kind == "bite" and amount >= 8.0 and randf() < 0.6:
		open_leak()


# --- пробоины ---

func open_leak() -> void:
	var free := range(HOLES.size()).filter(func(i: int) -> bool: return not _leaks.has(i))
	if free.is_empty() or _leaks.size() >= 3:
		return
	var i: int = free.pick_random()
	var jet: Node3D = %Leak.duplicate()
	add_child(jet)
	jet.position = HOLES[i]
	jet.rotation.y = PI / 2 if HOLES[i].x > 0.0 else -PI / 2
	jet.visible = true
	jet.emitting = true
	_leaks[i] = jet
	_things["leak_%d" % i] = Thing.new("leak_%d" % i, jet)
	leaked.emit()


func leaking() -> int:
	return _leaks.size()


func seal(i: int) -> void:
	if hover == "leak_%d" % i:
		hover = ""
	_things.erase("leak_%d" % i)
	_leaks[i].queue_free()
	_leaks.erase(i)


func seal_all() -> void:
	for i: int in _leaks.keys():
		seal(i)


## Держим кнопку мыши на пробоине. Возвращает долю готовности.
func patch(delta: float, holding: bool) -> float:
	if not holding or not hover.begins_with("leak_"):
		_patching = 0.0
		return 0.0
	_patching += delta
	if _patching >= PATCH_TIME:
		seal(int(hover.trim_prefix("leak_")))
		_patching = 0.0
		patched.emit()
	return _patching / PATCH_TIME


# --- чёрные ящики ---

## Манипулятор уложил ящик в шлюз.
func fill_tray(id: String) -> void:
	tray = id
	_box.transform = _box_home
	_box.visible = true


## Открываем шлюз и берём ящик в руки.
func take_box() -> void:
	carrying = tray
	tray = ""
	var door := part("tray_door")
	var swing := create_tween()
	swing.tween_property(door, "rotation:y", 2.3, 0.7).set_trans(Tween.TRANS_QUAD)
	swing.tween_callback(func() -> void:
		_box.reparent(player.eyes, true)
		var lift := create_tween()
		lift.tween_property(_box, "transform", Transform3D(Basis(Vector3.UP, 0.15), Vector3(0.0, -0.36, -0.55)), 0.5).set_trans(Tween.TRANS_SINE))
	swing.tween_interval(1.2)
	swing.tween_property(door, "rotation:y", 0.0, 0.8).set_trans(Tween.TRANS_QUAD)


## Ставим ящик из рук в его гнездо.
func store_box(n: int) -> void:
	carrying = ""
	fill_slot(n)
	var copy: Node3D = part("slot_%d" % n).get_node("box")
	var to := copy.transform
	copy.global_transform = _box.global_transform
	create_tween().tween_property(copy, "transform", to, 0.6).set_trans(Tween.TRANS_SINE)
	_box.reparent(%Room, false)
	_box.transform = _box_home
	_box.visible = false


func fill_slot(n: int) -> void:
	var slot := part("slot_%d" % n)
	if slot.has_node("box"):
		return
	var copy := _box.duplicate() as Node3D
	copy.name = "box"
	copy.visible = true
	slot.add_child(copy)
	copy.transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, -0.025, 0))


## После загрузки или гибели: в руках и в шлюзе пусто, если ящик не донесли, он снова в шлюзе.
func reset_box(waiting: String) -> void:
	if _box.get_parent() != %Room:
		_box.reparent(%Room, false)
	_box.transform = _box_home
	_box.visible = waiting != ""
	carrying = ""
	tray = waiting


func pull_buoy() -> void:
	var handle := part("pull_buoy")
	create_tween().tween_property(handle, "position", handle.position + handle.basis.z.normalized() * 0.06, 0.4)


func show_reach(text: String) -> void:
	%Reach.visible = text != ""
	%Reach.text = text
