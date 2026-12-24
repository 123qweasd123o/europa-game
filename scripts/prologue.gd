extends Node3D
## Заставка новой игры: Солнце, дорога к Европе, капсула падает в расщелину, прожигает лёд,
## уходит вниз, в темноту, и раскрывается там, где движется что-то огромное. Всё строится здесь из простых форм и убирается после показа.
## Щелчок мыши пропускает.

signal done

## Кадры по порядку: сколько длится, какой звук и в какую секунду какая строка появляется.
const SHOTS := [
	{ id = "sun", long = 14.0, sound = "sun", lines = [[0.8, "pro_1"], [6.6, "pro_2"]] },
	{ id = "space", long = 20.5, sound = "", lines = [[0.8, "pro_3"], [7.2, "pro_4"], [14.6, "pro_5"]] },
	{ id = "fall", long = 9.5, sound = "fall", lines = [[0.6, "pro_6"]] },
	{ id = "melt", long = 12.0, sound = "melt", lines = [[0.8, "pro_7"]] },
	{ id = "water", long = 11.5, sound = "plunge", lines = [[3.5, "pro_8"]] },
	{ id = "deep", long = 19.0, sound = "", lines = [[2.0, "pro_9"], [11.5, "pro_10"]] },
]
const TYPE_SPEED := 27.0 ## букв в секунду
const FADE := 0.9
const HIT := 5.0 ## на какой секунде капсула врезается в лёд
const NOISE := preload("res://textures/noise.tres")
const NOSE := -11.5 ## где у капсулы раскалённый нос

var _hud: Hud
var _sound: Sound
var _shot := -1
var _time := 0.0
var _set: Node3D ## всё, что построено для этого кадра
var _things := {} ## вещи кадра по именам
var _eye: Camera3D
var _world := Environment.new()
var _shake := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_process(false)
	set_process_unhandled_input(false)


func start(hud: Hud, sound: Sound) -> void:
	_hud = hud
	_sound = sound
	_world.background_mode = Environment.BG_COLOR
	_world.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_world.glow_enabled = true
	_world.glow_intensity = 0.7
	_eye = Camera3D.new()
	_eye.environment = _world
	_eye.far = 1800.0
	_eye.near = 0.2
	add_child(_eye)
	_eye.make_current()
	set_process(true)
	set_process_unhandled_input(true)
	_next()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("press") or event.is_action_pressed("use") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		finish()


func finish() -> void:
	set_process(false)
	set_process_unhandled_input(false)
	for shot: Dictionary in SHOTS:
		if shot.sound:
			_sound.stop(shot.sound)
	_sound.stop("moan")
	if _set:
		_set.queue_free()
	_eye.current = false
	_eye.queue_free()
	_hud.hide_story()
	done.emit()


func _next() -> void:
	_shot += 1
	if _shot >= SHOTS.size():
		finish()
		return
	if _set:
		_set.free()
	_set = Node3D.new()
	add_child(_set)
	_things.clear()
	_time = 0.0
	_shake = 0.0
	_world.background_color = Color.BLACK
	_world.fog_enabled = false
	_world.ambient_light_color = Color(0.5, 0.6, 0.7)
	_world.ambient_light_energy = 0.1
	_eye.fov = 60.0
	call("_build_" + SHOTS[_shot].id)
	if SHOTS[_shot].sound:
		_sound.play(SHOTS[_shot].sound, 0.0)


func _process(delta: float) -> void:
	_time += delta
	var shot: Dictionary = SHOTS[_shot]
	if _time >= shot.long:
		_next()
		return
	call("_play_" + shot.id, delta)
	_shake = maxf(_shake - delta * 0.6, 0.0)
	var t := Time.get_ticks_msec() * 0.001
	_eye.h_offset = sin(t * 37.0) * _shake * 0.5
	_eye.v_offset = sin(t * 43.0) * _shake * 0.5
	var words := ""
	var share := 0.0
	for line: Array in shot.lines:
		if _time >= line[0]:
			words = tr(line[1])
			share = (_time - line[0]) * TYPE_SPEED / words.length()
	var black := maxf(1.0 - _time / FADE, 1.0 - (shot.long - _time) / FADE)
	var count := tr("ui_ice") % (30.0 * (1.0 - _time / shot.long)) if shot.id == "melt" else ""
	_hud.show_story(clampf(black, 0.0, 1.0), words, minf(share, 1.0), count)


# --- Солнце ---

func _build_sun() -> void:
	_stars(420)
	var sun := _planet(0, 300.0, Vector3(-190, -60, -640))
	_things.sun = sun.material_override
	_things.halo = _halo(Vector3(-190, -60, -700), 1500.0, Color(1.0, 0.36, 0.08))
	var earth := _ball(9.0, Vector3(150, 40, -330), _paint(Color(0.012, 0.012, 0.014)))
	_things.earth = earth
	_eye.position = Vector3.ZERO


func _play_sun(_delta: float) -> void:
	var rage := smoothstep(6.0, 9.5, _time) * (0.75 + 0.25 * sin(_time * 5.0))
	_things.sun.set_shader_parameter("fury", rage)
	_things.halo.scale = Vector3.ONE * (1.0 + rage * 0.55 + sin(_time * 0.9) * 0.03)
	_things.earth.position.x = 150.0 - _time * 13.0
	_world.glow_intensity = 0.7 + rage * 0.9
	_shake = rage * 0.25
	_eye.rotation = Vector3(0.0, 0.16 - _time * 0.012, 0.0)


# --- дорога к Европе ---

func _build_space() -> void:
	_world.glow_intensity = 0.5
	_stars(520)
	_things.jupiter = _planet(1, 300.0, Vector3(230, 70, -760))
	_things.europa = _planet(2, 74.0, Vector3(-62, -26, -250))
	var light := DirectionalLight3D.new()
	light.light_energy = 1.5
	light.light_color = Color(1.0, 0.86, 0.7)
	light.rotation = Vector3(-0.35, -1.2, 0)
	_set.add_child(light)
	_things.capsule = _capsule()
	_things.capsule.scale = Vector3.ONE * 0.5


func _play_space(delta: float) -> void:
	_things.jupiter.rotation.y += delta * 0.01
	_things.europa.rotation.y += delta * 0.012
	var along := _time / 20.5
	var capsule: Node3D = _things.capsule
	capsule.position = Vector3(26, 9, -24).lerp(Vector3(-46, -18, -205), pow(along, 1.3))
	var way := (Vector3(-62, -26, -250) - capsule.position).normalized()
	capsule.basis = (Basis(Quaternion(Vector3.DOWN, way)) * Basis(Vector3.UP, _time * 0.25)).scaled(Vector3.ONE * 0.5)
	_eye.rotation = Vector3(-0.02, lerpf(-0.22, 0.13, smoothstep(0.0, 1.0, along)), 0.0)


# --- падение в расщелину ---

func _build_fall() -> void:
	_stars(420)
	_planet(1, 330.0, Vector3(330, 170, -900))
	var light := DirectionalLight3D.new()
	light.light_energy = 0.75
	light.light_color = Color(0.85, 0.9, 1.0)
	light.rotation = Vector3(-0.42, 0.9, 0)
	_set.add_child(light)
	_world.ambient_light_energy = 0.12
	var ice := _ice()
	ice.set_shader_parameter("tint", Color(0.95, 0.88, 0.82))
	_things.ice = ice
	_things.ground = _plain(ice)
	_things.capsule = _capsule()
	_things.fire = _sparks(260, Color(1.0, 0.5, 0.16), 1.3, 9.0)
	_things.snow = _sparks(420, Color(0.75, 0.82, 0.88), 3.6, 34.0, true)
	_things.snow.position = Vector3(_rift(0.0), 0, 0)
	_things.glare = _lamp(Color(1.0, 0.5, 0.2), 0.0, 170.0)
	_eye.position = Vector3(46, 15, 74)


func _play_fall(delta: float) -> void:
	var hole := Vector3(_rift(0.0), -34.0, 0.0)
	var capsule: Node3D = _things.capsule
	var share := clampf(_time / HIT, 0.0, 1.0)
	var from := Vector3(-150, 330, -210)
	capsule.position = from.lerp(hole, share * share * 0.55 + share * 0.45)
	var way := (hole - from).normalized()
	capsule.basis = Basis(Quaternion(Vector3.DOWN, way)) * Basis(Vector3.UP, _time * 0.6)
	_things.fire.position = capsule.position - way * 4.0
	_things.fire.emitting = _time < HIT
	_things.glare.position = capsule.position - way * 8.0
	_things.glare.light_energy = 14.0 * share if _time < HIT else maxf(60.0 - (_time - HIT) * 30.0, 9.0 + sin(_time * 9.0))
	if _time >= HIT and _time - delta < HIT:
		_things.snow.restart()
		_shake = 1.0
		_hud.flash(Color(1.0, 0.8, 0.6), 0.7)
	if _time >= HIT:
		_things.glare.position = hole + Vector3.UP * 14.0
		_things.ice.set_shader_parameter("hot", _things.glare.global_position - Vector3.UP * 8.0)
		_things.ice.set_shader_parameter("heat", 1.6)
		_things.ice.set_shader_parameter("reach", 26.0)
	var look := capsule.position.lerp(hole + Vector3.UP * 26.0, smoothstep(0.35, 1.0, share))
	var aim := Basis.looking_at(look - _eye.position)
	_eye.basis = aim if _time < 0.1 else _eye.basis.orthonormalized().slerp(aim, minf(delta * 3.0, 1.0))


# --- сквозь лёд ---

func _build_melt() -> void:
	var ice := _ice()
	ice.set_shader_parameter("tint", Color(0.42, 0.58, 0.68))
	_things.ice = ice
	var shaft := CylinderMesh.new()
	shaft.top_radius = 21.0
	shaft.bottom_radius = 13.0
	shaft.height = 150.0
	shaft.radial_segments = 11
	shaft.rings = 26
	shaft.flip_faces = true
	var walls := _mesh(shaft, ice, Vector3(0, 44, 0))
	walls.name = "walls"
	_things.capsule = _capsule()
	_things.capsule.position = Vector3(0, 0, 0)
	_things.nose = _lamp(Color(1.0, 0.42, 0.12), 16.0, 46.0)
	var fill := _lamp(Color(0.5, 0.75, 0.9), 7.0, 60.0)
	fill.position = Vector3(9, 24, 12)
	_things.nose.position = Vector3(0, NOSE - 2.0, 0)
	_things.steam = _sparks(260, Color(0.62, 0.42, 0.3), 3.0, 13.0, true, 0.16)
	_things.steam.position = Vector3(0, NOSE, 0)
	_things.steam.emitting = true
	_things.steam.one_shot = false
	_world.ambient_light_energy = 0.07
	_eye.fov = 66.0


func _play_melt(delta: float) -> void:
	var ice: ShaderMaterial = _things.ice
	ice.set_shader_parameter("slide", _time * 7.0 + _time * _time * 0.9)
	ice.set_shader_parameter("hot", global_position + Vector3(0, NOSE - 3.0, 0))
	ice.set_shader_parameter("heat", 1.5 + sin(_time * 7.0) * 0.15)
	_things.nose.light_energy = 15.0 + sin(_time * 11.0) * 2.0 + sin(_time * 5.3) * 2.0
	_things.capsule.rotation = Vector3(sin(_time * 1.7) * 0.02, _time * 0.12, cos(_time * 1.3) * 0.02)
	_shake = maxf(_shake, 0.12)
	if _rng.randf() < delta * 0.8:
		_shake = 0.45
	var turn := 0.6 + _time * 0.07
	_eye.position = Vector3(sin(turn) * 14.5, 0.0 - _time * 0.5, cos(turn) * 14.5)
	_eye.look_at(global_position + Vector3(0, NOSE + 3.5, 0))


# --- из-подо льда вниз ---

func _build_water() -> void:
	_world.fog_enabled = true
	_world.fog_density = 0.0068
	_world.ambient_light_color = Color(0.3, 0.6, 0.65)
	var ice := _ice()
	ice.set_shader_parameter("tint", Color(0.3, 0.46, 0.5))
	ice.set_shader_parameter("hot", global_position + Vector3(0, 42, 0))
	ice.set_shader_parameter("reach", 20.0)
	_things.ice = ice
	_things.roof = _plain(ice, true)
	_things.roof.position.y = 46.0
	_things.capsule = _capsule()
	_things.air = _sparks(500, Color(0.3, 0.55, 0.56), 5.0, 10.0, true, 0.26)
	_things.air.position.y = 40.0
	_things.trail = _sparks(160, Color(0.22, 0.42, 0.44), 4.0, 5.0, false, 0.2)
	_things.glare = _lamp(Color(1.0, 0.45, 0.15), 0.0, 70.0)
	_things.fill = _lamp(Color(0.45, 0.8, 0.8), 6.0, 90.0)


## Капсула вываливается из-подо льда и тонет, взгляд уходит за ней вниз, пока вокруг не станет черно.
func _play_water(delta: float) -> void:
	var dark := smoothstep(3.0, 10.0, _time)
	var sea := Color(0.045, 0.15, 0.165).lerp(Color(0.002, 0.007, 0.009), dark)
	_world.background_color = sea
	_world.fog_light_color = sea
	_world.fog_density = lerpf(0.0068, 0.019, dark)
	_world.ambient_light_energy = lerpf(0.55, 0.04, dark)
	var capsule: Node3D = _things.capsule
	capsule.position = Vector3(0, 48.0 - 30.0 * (1.0 - exp(-maxf(_time - 0.2, 0.0) * 1.1)) - maxf(_time - 1.0, 0.0) * 9.0, 0)
	capsule.rotation.y = _time * 0.1
	_things.trail.position = capsule.position + Vector3.UP * 11.0
	_things.glare.position = capsule.position + Vector3.UP * NOSE
	_things.glare.light_energy = 20.0 * exp(-_time * 0.3)
	_things.fill.position = capsule.position + Vector3(20, 18, 24)
	_things.fill.light_energy = 6.0 * (1.0 - dark)
	_things.ice.set_shader_parameter("heat", 2.2 * exp(-_time * 0.35))
	if _time - delta <= 0.0:
		_things.air.restart()
		_shake = 0.9
	_eye.position = Vector3(24, 6, 36).lerp(Vector3(9, -2, 13), smoothstep(1.5, 9.0, _time))
	var aim := Basis.looking_at(capsule.position - _eye.position, Vector3.UP if _time < 9.0 else Vector3(-0.3, 1, -0.4))
	_eye.basis = aim if _time < 0.1 else _eye.basis.orthonormalized().slerp(aim, minf(delta * 2.2, 1.0))


# --- в темноте ---

func _build_deep() -> void:
	_world.background_color = Color(0.002, 0.007, 0.009)
	_world.fog_enabled = true
	_world.fog_light_color = Color(0.002, 0.007, 0.009)
	_world.fog_density = 0.0085
	_world.ambient_light_color = Color(0.3, 0.6, 0.65)
	_world.ambient_light_energy = 0.05
	_things.capsule = _capsule()
	_things.lamp = _lamp(Color(0.8, 0.95, 0.85), 0.0, 95.0)
	_things.beam = _halo(Vector3.ZERO, 26.0, Color(0.55, 0.75, 0.65))
	(_things.beam.material_override as StandardMaterial3D).billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_things.fill = _lamp(Color(0.35, 0.65, 0.65), 2.2, 60.0)
	_things.fill.position = Vector3(20, 26, 26)
	_things.air = _sparks(90, Color(0.12, 0.24, 0.25), 6.0, 3.0, false, 0.18)
	# Тот, кто здесь живёт. Сначала в темноте тлеют только жабры.
	var shadow := Beast.new()
	shadow.pose("kochegar")
	shadow.scale = Vector3.ONE * 2.1
	_set.add_child(shadow)
	_things.shadow = shadow
	_eye.position = Vector3(25, 2, 40)


func _play_deep(delta: float) -> void:
	var capsule: Node3D = _things.capsule
	capsule.position = Vector3(0, 21.0 - 17.0 * smoothstep(-2.0, 9.0, _time) - _time * 0.35, 0)
	# Створки расходятся, из них выходит лодка и ложится на киль.
	var open := smoothstep(2.5, 8.0, _time)
	for i in 8:
		var leaf: Node3D = capsule.get_node("leaf_%d" % i)
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0)
		leaf.position = way * (3.5 + open * 17.0) + Vector3.DOWN * open * open * 30.0
		leaf.rotation = Vector3(open * (0.8 + i * 0.13), TAU * i / 8.0, open * 0.4 * (i % 3 - 1))
	capsule.get_node("cone").position.y = NOSE - open * open * 80.0
	capsule.get_node("lid").position.y = 10.5 + open * 14.0
	(capsule.get_node("lid") as Node3D).rotation.z = open * 1.4
	var level := smoothstep(4.5, 9.0, _time)
	var boat: Node3D = capsule.get_node("boat")
	boat.rotation.x = lerpf(-PI / 2, 0.0, level)
	boat.position = Vector3(0, 0, -level * level * 8.0 - maxf(_time - 9.0, 0.0) * 1.2)
	_things.air.position = capsule.position + Vector3.UP * 8.0
	# Фара загорается, выхватывает бок зверя, моргает и гаснет.
	var on := _time > 9.6 and _time < 16.4 and not (_time < 10.4 and fmod(_time, 0.31) < 0.09) and not (_time > 15.4 and fmod(_time, 0.23) < 0.12)
	_things.lamp.light_energy = 34.0 if on else 0.0
	_things.lamp.global_position = boat.to_global(Vector3(0, 0.5, -17.0))
	_things.beam.visible = on
	_things.beam.global_position = boat.to_global(Vector3(0, 0.0, -12.0))
	var shadow: Beast = _things.shadow
	shadow.position = Vector3(-215.0 + _time * 14.0, -22.0 + sin(_time * 0.4) * 4.0, -96.0 + _time * 1.2)
	shadow.rotation.y = -PI / 2
	shadow.sway(delta)
	if _time > 3.0 and _time - delta <= 3.0:
		_sound.play("moan", 0.0)
	if _time > 12.0 and _time - delta <= 12.0:
		_sound.play("creak", 0.0)
		_shake = 0.5
	var aim := Basis.looking_at(capsule.position.lerp(Vector3(-4, -6, -40), smoothstep(8.0, 14.0, _time) * 0.5) - _eye.position)
	_eye.basis = aim if _time < 0.1 else _eye.basis.orthonormalized().slerp(aim, minf(delta * 1.6, 1.0))


# --- из чего всё сделано ---

func _mesh(mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	_set.add_child(node)
	return node


func _ball(radius: float, at: Vector3, material: Material) -> MeshInstance3D:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 48
	ball.rings = 24
	return _mesh(ball, material, at)


func _planet(kind: int, radius: float, at: Vector3) -> MeshInstance3D:
	var skin := ShaderMaterial.new()
	skin.shader = load("res://shaders/planet.gdshader")
	skin.set_shader_parameter("kind", kind)
	skin.set_shader_parameter("cloud", NOISE)
	return _ball(radius, at, skin)


func _paint(colour: Color, glow := 0.0) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = colour
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if glow > 0.0:
		paint.emission_enabled = true
		paint.emission = colour
		paint.emission_energy_multiplier = glow
	return paint


func _skin(texture: String, size := 0.35, colour := Color.WHITE) -> StandardMaterial3D:
	var skin := StandardMaterial3D.new()
	skin.albedo_texture = load("res://textures/%s.png" % texture)
	skin.albedo_color = colour
	skin.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	skin.uv1_triplanar = true
	skin.uv1_scale = Vector3.ONE * size
	skin.roughness = 0.9
	return skin


func _ice() -> ShaderMaterial:
	var ice := ShaderMaterial.new()
	ice.shader = load("res://shaders/ice.gdshader")
	ice.set_shader_parameter("ice", load("res://textures/ice.png"))
	ice.set_shader_parameter("cracks", NOISE)
	return ice


func _lamp(colour: Color, energy: float, reach: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.light_color = colour
	lamp.light_energy = energy
	lamp.omni_range = reach
	_set.add_child(lamp)
	return lamp


func _stars(count: int) -> void:
	_rng.seed = 5
	var dot := QuadMesh.new()
	var white := _paint(Color.WHITE)
	white.vertex_color_use_as_albedo = true
	white.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	white.billboard_keep_scale = true
	dot.material = white
	var sky := MultiMesh.new()
	sky.transform_format = MultiMesh.TRANSFORM_3D
	sky.use_colors = true
	sky.mesh = dot
	sky.instance_count = count
	for i in count:
		var way := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var size := _rng.randf_range(1.6, 3.4)
		sky.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * size), way * 1500.0))
		sky.set_instance_color(i, Color.from_hsv(_rng.randf_range(0.05, 0.62), 0.2, _rng.randf_range(0.15, 0.8)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = sky
	_set.add_child(node)


## Сияние вокруг Солнца.
func _halo(at: Vector3, size: float, colour: Color) -> MeshInstance3D:
	var fade := GradientTexture2D.new()
	fade.fill = GradientTexture2D.FILL_RADIAL
	fade.fill_from = Vector2(0.5, 0.5)
	fade.fill_to = Vector2(1.0, 0.5)
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, colour)
	fade.gradient.set_color(1, Color.BLACK)
	fade.gradient.add_point(0.42, colour * 0.6)
	var light := _paint(Color.WHITE)
	light.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	light.albedo_texture = fade
	light.disable_fog = true
	var sheet := QuadMesh.new()
	sheet.size = Vector2.ONE * size
	return _mesh(sheet, light, at)


## Частицы: огонь за капсулой, снег от удара, пар, пузыри.
func _sparks(count: int, colour: Color, life: float, speed: float, burst := false, size := 0.42) -> GPUParticles3D:
	var rule := ParticleProcessMaterial.new()
	rule.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	rule.emission_sphere_radius = 3.4
	rule.direction = Vector3.UP
	rule.spread = 38.0 if burst else 24.0
	rule.initial_velocity_min = speed * 0.25
	rule.initial_velocity_max = speed
	rule.gravity = Vector3(0, -1.3, 0) if burst else Vector3.ZERO
	rule.damping_min = speed * 0.1
	rule.damping_max = speed * 0.3
	rule.scale_min = 0.4
	rule.scale_max = 1.7
	var flake := QuadMesh.new()
	flake.size = Vector2.ONE * size
	var paint := _paint(colour)
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.billboard_keep_scale = true
	flake.material = paint
	var cloud := GPUParticles3D.new()
	cloud.amount = count
	cloud.lifetime = life
	cloud.process_material = rule
	cloud.draw_pass_1 = flake
	cloud.visibility_aabb = AABB(Vector3.ONE * -120.0, Vector3.ONE * 240.0)
	cloud.one_shot = burst
	cloud.explosiveness = 0.85 if burst else 0.0
	cloud.emitting = not burst
	_set.add_child(cloud)
	return cloud


## Капсула носом вниз: лодка внутри, вокруг восемь створок, снизу раскалённый нос.
func _capsule() -> Node3D:
	var capsule := Node3D.new()
	_set.add_child(capsule)
	var boat := Node3D.new()
	boat.name = "boat"
	boat.rotation.x = -PI / 2
	capsule.add_child(boat)
	for i in range(1, 4):
		var part: Node3D = load("res://models/module_%d.glb" % i).instantiate()
		part.rotation.y = -PI / 2
		boat.add_child(part)
	for i in 8:
		var plate := BoxMesh.new()
		plate.size = Vector3(2.75, 21.0, 0.28)
		var leaf := MeshInstance3D.new()
		leaf.name = "leaf_%d" % i
		leaf.mesh = plate
		leaf.material_override = _skin("hull" if i % 2 else "metal", 0.3, Color(0.75, 0.75, 0.72))
		leaf.position = Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0) * 3.5
		leaf.rotation.y = TAU * i / 8.0
		capsule.add_child(leaf)
		var stripe := MeshInstance3D.new()
		var band := BoxMesh.new()
		band.size = Vector3(2.85, 0.9, 0.36)
		stripe.mesh = band
		stripe.material_override = _skin("hazard", 0.5) if i % 2 else _skin("rust", 0.5)
		stripe.position.y = 7.0
		leaf.add_child(stripe)
	var cone := MeshInstance3D.new()
	cone.name = "cone"
	var nose := CylinderMesh.new()
	nose.top_radius = 3.7
	nose.bottom_radius = 0.9
	nose.height = 3.6
	nose.radial_segments = 8
	cone.mesh = nose
	cone.position.y = NOSE
	var hot := _skin("ember", 0.4)
	hot.emission_enabled = true
	hot.emission_texture = load("res://textures/ember.png")
	hot.emission_energy_multiplier = 2.4
	cone.material_override = hot
	capsule.add_child(cone)
	var lid := MeshInstance3D.new()
	lid.name = "lid"
	var top := CylinderMesh.new()
	top.top_radius = 2.2
	top.bottom_radius = 3.7
	top.height = 1.6
	top.radial_segments = 8
	lid.mesh = top
	lid.position.y = 10.5
	lid.material_override = _skin("metal", 0.3)
	capsule.add_child(lid)
	return capsule


## Середина расщелины на льду.
func _rift(z: float) -> float:
	return sin(z * 0.021) * 16.0 + sin(z * 0.07) * 4.0


## Ледяная равнина с расщелиной. Снизу, как потолок, это просто неровный лёд с дырой от капсулы.
func _plain(ice: Material, ceiling := false) -> MeshInstance3D:
	var rough := FastNoiseLite.new()
	rough.seed = 3
	rough.frequency = 0.018
	var cell := 4.0
	var n := 110
	var points := PackedVector3Array()
	var order := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var x := (i - n / 2.0) * cell
			var z := (j - n / 2.0) * cell - 60.0
			var high := rough.get_noise_2d(x, z) * 9.0 + absf(rough.get_noise_2d(x * 3.0 + 90.0, z * 3.0)) * 7.0
			if not ceiling:
				var gap := absf(x - _rift(z)) + rough.get_noise_2d(x * 5.0, z * 5.0) * 7.0
				high -= 74.0 * (1.0 - smoothstep(6.0, 17.0, gap))
			points.append(Vector3(x, high, z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			if ceiling and Vector2(points[a].x + cell / 2.0, points[a].z + cell / 2.0).length() < 6.0:
				continue
			order.append_array([a, a + n + 1, a + 1, a + 1, a + n + 1, a + n + 2] if ceiling else [a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _mesh(mesh, ice, Vector3.ZERO)
