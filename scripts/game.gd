extends Node3D
## Ход игры: меню, задания по порядку, ящики, реплики, фото, гибель и сохранение.
## Последний акт лежит отдельно, в finale.gd.

const SAVE := "user://save.json"
const SHOTS := "user://photos/"
const SHOT_RANGE := 75.0 ## с какого расстояния снимок засчитывается
const ORDER_TIME := 2.5 ## через сколько Брукс выполняет приказ по реактору

var goal := 0
var archive := Archive.new()
var shots := {} ## животное -> файл снимка

var _playing := false ## false, пока открыто главное меню
var _seated := false
var _over := ""
var _safe := Transform3D.IDENTITY ## последний тихий карман
var _safe_goal := 0
var _seen := {} ## где уже были: имена обломков и буквы карманов
var _heard := {} ## сколько записей уже прослушано в каждом месте
var _boxes: Array ## что записано на чёрных ящиках
var _tapes: Array ## записи доктора Вэнс в карманах
var _adrift_saved := false ## сохранение уже из рубки без лодки
var _talks := Talks.new()
var _quiet := {} ## реплика -> когда её можно повторить
var _chat := 0
var _order := -1
var _order_wait := 0.0
var _back := "" ## куда вернуться из настроек и альбома
var _was_hidden := false
var _air := 0.0

@onready var boat: Boat = %Boat
@onready var ocean: Node3D = %Ocean
@onready var inside: Interior = %Interior
@onready var player: Player = %Player
@onready var hud: Hud = %HUD
@onready var arm: Arm = %Arm
@onready var finale: Finale = %Finale
@onready var sound: Sound = %Sound


func _ready() -> void:
	var writings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/boxes.json"))
	_boxes = writings.boxes
	_tapes = writings.tapes
	finale.setup(self)
	finale.lost_modules.connect(_on_lost_modules)
	finale.signal_sent.connect(_finish.bind("signal"))
	arm.took.connect(_on_took)
	arm.unsealed.connect(_say_once.bind("seal", 20.0))
	arm.sparked.connect(func() -> void:
		sound.play("stone", 0.4)
		boat.trauma = maxf(boat.trauma, 0.25))
	arm.blocked.connect(func() -> void: hud.note("ui_arm_blocked"))
	hud.installed.connect(_install)
	boat.lured.connect(func(done: bool) -> void:
		if not done:
			_say_once("decoy_none", 10.0)
			return
		sound.play("bite", 0.3)
		_say_once("decoy", 60.0)
		hud.note(tr("ui_lure_away") % boat.lures))
	hud.feed.texture = boat.picture()
	hud.echo.attach(boat)
	hud.picked.connect(_on_menu)
	hud.typed.connect(sound.play.bind("letter"))
	hud.talk_ended.connect(func() -> void: player.frozen = false)
	player.stepped.connect(sound.play.bind("step"))
	boat.noticed.connect(_on_noticed)
	boat.grabbed.connect(_on_grabbed)
	boat.damaged.connect(_on_damaged)
	boat.shocked.connect(_on_shocked)
	boat.sunk.connect(func() -> void: _finish("dead"))
	inside.leaked.connect(func(place: String) -> void:
		hud.note(tr("ui_leak_at") % tr(place))
		_say_once("leak", 5.0))
	inside.patched.connect(func() -> void:
		sound.play("lever")
		_say_once("patched", 5.0))
	_place_start()
	_title()


func _process(delta: float) -> void:
	_draw_screen(delta)
	if not _playing or _over:
		return
	var pocket: Dictionary = ocean.pocket_at(boat.position)
	var resting := not pocket.is_empty() and not boat.adrift
	boat.hidden = resting or finale.holds_boat()
	if resting:
		boat.hull = minf(boat.hull + delta * 4.0, 100.0)
		boat.battery = minf(boat.battery + delta * 2.0, 100.0)
		if archive.installed.has("decoy"):
			boat.lures = Boat.LURES
	_check_places(pocket)
	_check_goal(pocket)
	if _over:
		return
	_clear_air(delta)
	if boat.battery < 20.0 and not boat.adrift:
		_say_once("dark" if boat.battery == 0.0 else "cold", 60.0)
	if _order >= 0:
		_order_wait -= delta
		if _order_wait <= 0.0:
			boat.reactor = _order
			_order = -1
			sound.play("lever")
	_controls(delta)
	_draw_gauges(pocket)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and _playing and not _over and not hud.talking():
		_pause(true)
	elif event.is_action_pressed("archive") and _playing and not _over and not hud.talking():
		_pause(true)
		_back = ""
		_open_archive()
	elif event is InputEventMouseButton and event.pressed and _playing and not hud.talking():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not _seated or hud.talking():
		return
	if arm.working:
		if event.is_action_pressed("grip"):
			arm.stop()
	elif event.is_action_pressed("grip"):
		_use_grip()
	elif event.is_action_pressed("photo"):
		take_photo()
	elif boat.adrift:
		return
	elif event.is_action_pressed("reactor_up"):
		_tell_brooks(1)
	elif event.is_action_pressed("reactor_down"):
		_tell_brooks(-1)


## G за пультом: достать ящик манипулятором или, уже в Кармане, запустить буй.
func _use_grip() -> void:
	if Map.data.goals[goal].kind == "buoy":
		finale.launch_buoy()
	elif not boat.adrift and arm.nearest():
		arm.start(arm.nearest())
		_say_once("arm", 120.0)


# --- меню и сохранение ---

func _title() -> void:
	_playing = false
	player.frozen = true
	hud.feed.visible = true
	hud.show_title(FileAccess.file_exists(SAVE))


func begin(fresh: bool) -> void:
	fresh = fresh or not _load()
	if fresh:
		DirAccess.remove_absolute(SAVE)
	_playing = true
	player.frozen = false
	hud.feed.visible = false
	hud.open("")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if fresh:
		hud.say(Map.data.intro)


func _pause(on: bool) -> void:
	get_tree().paused = on
	hud.open("Pause" if on else "")
	if not on:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_menu(action: String) -> void:
	match action:
		"new": begin(true)
		"continue": begin(false)
		"resume": _pause(false)
		"options":
			_back = "Pause" if _playing else "Title"
			hud.open("Options")
		"album":
			_back = "Pause"
			hud.show_album(shots)
		"archive":
			_back = "Pause"
			_open_archive()
		"back":
			if _back:
				hud.open(_back)
			else:
				_pause(false)
		"title":
			RenderingServer.global_shader_parameter_set("air", 0.0)
			get_tree().paused = false
			get_tree().reload_current_scene()
		"ending": _after_ending()
		"quit": get_tree().quit()


func save() -> void:
	var place := _safe.origin
	var file := FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		goal = _safe_goal, at = [place.x, place.y, place.z], turn = _safe.basis.get_euler().y,
		seen = _seen, heard = _heard, talks = _talks.seen, shots = shots,
		boxes = archive.found, upgrades = archive.installed, adrift = _adrift_saved, story = 2,
	}))


## Возвращает false, если сохранения нет или оно от прежнего сюжета.
func _load() -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if not data is Dictionary or data.get("story") != 2:
		return false
	archive.found = data.boxes
	archive.installed = data.upgrades
	_use_archive()
	for id: String in archive.found:
		ocean.take_box(id)
	_adrift_saved = data.adrift
	finale.reset(_adrift_saved)
	goal = int(data.goal)
	_safe_goal = goal
	_seen = data.seen
	_heard = data.heard
	_talks.seen = data.talks
	shots = data.shots
	boat.transform = Transform3D(Basis(Vector3.UP, data.turn), Vector3(data.at[0], data.at[1], data.at[2]))
	_safe = boat.transform
	return true


func _place_start() -> void:
	var start := { x = Map.data.width * 0.045, z = Map.data.depth * 0.48 }
	boat.position = Map.on_floor(start, 12.0)
	var to := Map.place("boat19")
	boat.look_at(Vector3(to.x, boat.position.y, to.z))
	_safe = boat.transform


# --- управление ---

func _controls(delta: float) -> void:
	if hud.talking():
		return
	var offer := "" if _seated else inside.offer()
	hud.patch_bar.value = inside.patch(delta, offer == "leak" and Input.is_action_pressed("use"))
	hud.patch_bar.visible = hud.patch_bar.value > 0.0
	if Input.is_action_just_pressed("use"):
		match offer:
			"pilot": _sit(true)
			"archive":
				_pause(true)
				_back = ""
				_open_archive()
			"lever" when finale.step == "lever": finale.pull_lever()
			"lever" when finale.step == "":
				boat.reactor = (boat.reactor + 1) % 4
				sound.play("lever")
			"cole", "brooks": _talk(offer)
			"" when _seated: _sit(false)
	hud.hint.text = _hint(offer)


func _hint(offer: String) -> String:
	if _seated:
		if finale.holds_boat():
			return ""
		if arm.working:
			var gap := arm.gap_to_box()
			if gap > Arm.GRIP:
				return tr("ui_hint_arm") % gap
			return tr("ui_hint_cut") if arm.target.seals > 0 else tr("ui_hint_grab")
		if boat.adrift:
			return tr("ui_hint_buoy") if Map.data.goals[goal].kind == "buoy" else tr("ui_hint_drift")
		if finale.step == "lever":
			return tr("ui_hint_stand")
		var keys := tr("ui_hint_pilot")
		if arm.nearest():
			keys = tr("ui_hint_box") + "\n" + keys
		return keys
	match offer:
		"leak": return tr("ui_hint_leak")
		"pilot": return "" if finale.holds_boat() else tr("ui_hint_seat")
		"archive": return tr("ui_hint_archive") + ("  " + tr("ui_hint_new") if archive.waiting() else "")
		"lever":
			return tr("ui_hint_overheat") if finale.step == "lever" else tr("ui_hint_lever") % boat.reactor
		"cole", "brooks":
			return tr("ui_hint_talk") + ("  " + tr("ui_hint_new") if _next_talk(offer) else "")
	return ""

func _sit(down: bool) -> void:
	if down == _seated or (down and finale.holds_boat()):
		return
	if not down:
		arm.stop()
		if arm.working:
			return # клешня несёт ящик, бросать нельзя
	_seated = down
	player.frozen = down
	boat.piloted = down
	hud.feed.visible = down
	if down:
		hud.set_shader("power", 0.0)
		sound.play("screen")
		if Map.data.goals[goal].kind == "booth":
			goal += 1
	else:
		boat.look = Vector2.ZERO


func _tell_brooks(step: int) -> void:
	var now := _order if _order >= 0 else boat.reactor
	var want := clampi(now + step, 0, 3)
	if want == now:
		return
	_order = want
	_order_wait = ORDER_TIME
	hud.note(tr("ui_reactor_order") % want)


func _next_talk(who: String) -> Dictionary:
	var task: Dictionary = Map.data.goals[goal]
	return _talks.next(who, goal, _seen, task.target if task.kind == "talk" else "")


func _talk(who: String) -> void:
	if finale.holds_boat():
		return
	var person := inside.captain if who == "cole" else inside.mechanic
	var talk := _next_talk(who)
	inside.talk(person)
	if talk.is_empty():
		if not hud.busy():
			var lines: Array = Map.data.jokes if who == "cole" else Map.data.grumble
			hud.say([lines[_chat % lines.size()]])
			_chat += 1
		return
	_talks.seen[talk.id] = true
	player.face(person)
	player.frozen = true
	hud.start_talk(talk)


## Снимок наружной камерой. Засчитывается животное, которое попало в кадр и не слишком далеко.
func take_photo() -> void:
	sound.play("photo")
	hud.flash(Color.WHITE, 0.6)
	var best: Beast = null
	var score := INF
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		var gap := beast.global_position.distance_to(boat.camera.global_position)
		var reach := SHOT_RANGE + (40.0 if beast.id in ["kochegar", "viselnik"] else 0.0)
		if gap > reach or not boat.camera.is_position_in_frustum(beast.global_position):
			continue
		var rank := gap + (1000.0 if shots.has(beast.id) else 0.0) # новое животное важнее
		if rank < score:
			score = rank
			best = beast
	if best == null:
		hud.note("ui_photo_empty")
		return
	var title := tr(Map.data.beasts[best.id].name)
	if shots.has(best.id):
		hud.note(tr("ui_photo_again") % title)
		return
	DirAccess.make_dir_recursive_absolute(SHOTS)
	var file := SHOTS + best.id + ".jpg"
	if DisplayServer.get_name() != "headless":
		boat.picture().get_image().save_jpg(file)
	shots[best.id] = file
	sound.play("found", 0.0)
	hud.note(tr("ui_photo_new") % [title, shots.size(), Map.data.beasts.size()])
	_say_once("photo", 90.0)


# --- места и задания ---

func _check_places(pocket: Dictionary) -> void:
	for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
		if not _near(wreck, wreck.radius):
			continue
		if not _seen.has(wreck.id):
			_seen[wreck.id] = true
			hud.say(wreck.lines)
			hud.note(wreck.name)
	if pocket.is_empty():
		_was_hidden = false
		return
	_safe = boat.transform
	if not _seen.has(pocket.id):
		_seen[pocket.id] = true
		for place: Dictionary in Map.data.pockets:
			if place.id == pocket.id:
				hud.say(place.lines)
		for tape: Dictionary in _tapes:
			if tape.pocket == pocket.id:
				hud.say(tape.lines)
	if pocket.id == "b" and not archive.installed.has("decoy") and archive.count("eng") > 0:
		archive.installed.decoy = true # первую приманку Брукс собирает сам
		hud.say([Map.data.say.decoy_first])


## Ящик на борту: проигрываем запись, а данные уходят в архив.
func _on_took(id: String) -> void:
	archive.found[id] = true
	sound.play("found", 0.0)
	var place := Map.place(id)
	hud.note(tr("ui_box_taken") % [tr(place.name), tr("ui_kind_" + place.box.kind)])
	for box: Dictionary in _boxes:
		if box.wreck == id:
			hud.say([Map.data.say.box] + box.lines, true)
	var known := archive.waiting()
	archive.add_maps()
	_use_archive()
	if known:
		hud.say([Map.data.say.upgrade])


## Включает всё, что уже собрано из данных архива.
func _use_archive() -> void:
	archive.apply(boat)
	hud.echo.names = archive.installed.has("hydrophone")
	hud.echo.blind = archive.installed.has("blindspots")


func _open_archive() -> void:
	var pocket: Dictionary = ocean.pocket_at(boat.position)
	hud.show_archive(archive, _boxes, not pocket.is_empty() and not boat.adrift)


func _install(id: String) -> void:
	archive.installed[id] = true
	_use_archive()
	sound.play("lever")
	_open_archive()
	if not boat.adrift:
		save()


func _check_goal(pocket: Dictionary) -> void:
	var before := goal
	var task: Dictionary = Map.data.goals[goal]
	match task.kind:
		"wreck":
			if _seen.has(task.target):
				goal += 1
		"box":
			if archive.found.has(task.target):
				goal += 1
		"pocket":
			if pocket.get("id") == task.target:
				goal += 1
		"talk":
			if _talks.seen.has(task.target) and not hud.talking():
				goal += 1
		"rift":
			if _near(Map.data.rift, 32.0):
				finale.arrive()
		"gate":
			if boat.position.x > Map.GATE.x + 4.0:
				goal += 1
		"lake":
			if boat.surfaced():
				goal += 1
				finale.say("lake")
	if goal != before:
		sound.play("found", 0.0)
		if Map.data.goals[goal].kind == "rift":
			finale.say("plan")
	if not pocket.is_empty() and (goal != _safe_goal or not _was_hidden) and not boat.adrift and finale.step == "":
		_safe_goal = goal
		_was_hidden = true
		save()


## Лодки больше нет. Отсюда и начнём, если рубка не дотянет.
func _on_lost_modules() -> void:
	while Map.data.goals[goal].kind != "gate":
		goal += 1
	_safe_goal = goal
	_adrift_saved = true
	_safe = Transform3D(boat.basis, boat.position)
	save()


func _goal_spot() -> Dictionary:
	var task: Dictionary = Map.data.goals[goal]
	match task.kind:
		"wreck", "pocket":
			return Map.place(task.target)
		"box":
			return Map.place(task.target).box
		"rift":
			return Map.data.rift
		"gate":
			return { x = Map.GATE.x + 10.0, z = Map.GATE.y }
		"lake":
			var ahead := boat.position.x + 40.0
			return { x = minf(ahead, Map.LAKE.x), z = Map.lane(ahead) }
	return {}


# --- картинка ---

func _draw_screen(delta: float) -> void:
	var material := hud.feed.material as ShaderMaterial
	var power: float = material.get_shader_parameter("power")
	hud.set_shader("power", move_toward(power, 1.0, delta * 1.8))
	hud.set_shader("hit", boat.trauma * boat.trauma)
	hud.set_shader("zap", clampf(boat.arc.light_energy / 40.0, 0.0, 1.0))
	hud.set_shader("damage", 1.0 - boat.hull / 100.0)
	hud.set_cabin("hit", player.trauma * player.trauma)
	hud.set_cabin("alarm", 1.0 if boat.hull < 25.0 else 0.0)


func _draw_gauges(pocket: Dictionary) -> void:
	hud.goal.text = finale.task() if not finale.step in ["", "drift"] else tr(Map.data.goals[goal].text)
	var broken := inside.leak_places()
	if broken:
		hud.goal.text += "\n" + tr("ui_leak_at") % broken
	hud.gauges.visible = _seated
	hud.echo.visible = _seated
	var spot := _goal_spot()
	hud.echo.goal = Map.on_floor(spot) if spot else Vector3.INF
	if not _seated:
		return
	var course := ""
	if spot:
		var way := boat.to_local(Vector3(spot.x, boat.position.y, spot.z))
		var angle := roundi(rad_to_deg(atan2(way.x, -way.z)))
		var side := tr("ui_ahead") if absi(angle) < 6 else tr("ui_to_right" if angle > 0 else "ui_to_left") % absi(angle)
		course = tr("ui_gauge_goal") % [way.length(), side] + "\n"
	var lines := PackedStringArray([
		tr("ui_gauge_camera") % tr(Boat.EYES[boat.eye].name),
		tr(pocket.get("name", Map.zone_at(boat.position.x).name)),
		course + tr("ui_gauge_speed") % boat.get_real_velocity().length(),
		tr("ui_gauge_floor") % (boat.position.y - Map.floor_at(boat.position.x, boat.position.z)),
		tr("ui_gauge_ice") % (Map.ice_at(boat.position.x, boat.position.z) - boat.position.y),
		tr("ui_gauge_hull") % ceili(boat.hull),
		tr("ui_gauge_battery") % ceili(boat.battery)])
	if not boat.adrift:
		lines.append(tr("ui_gauge_reactor") % boat.reactor)
		lines.append(tr("ui_gauge_heat") % roundi(boat.heat_radius()))
	if archive.installed.has("decoy") and not boat.adrift:
		lines.append(tr("ui_gauge_lures") % boat.lures)
	if pocket.is_empty() and not boat.adrift:
		lines.append(_pocket_course())
	if boat.hidden:
		lines.append(tr("ui_state_hidden"))
	if boat.cruise:
		lines.append(tr("ui_state_cruise"))
	if boat.netted:
		lines.append(tr("ui_state_held"))
	if arm.working and arm.cutting > 0.0:
		hud.patch_bar.visible = true
		hud.patch_bar.value = arm.cutting
	hud.gauges.text = "\n".join(lines)


## Ближайший тихий карман. Скрытые видно только после данных станции 4.
func _pocket_course() -> String:
	var best := {}
	var closest := INF
	for pocket: Dictionary in ocean.pockets:
		var gap := boat.position.distance_to(pocket.position)
		if gap < closest and (not pocket.hidden or archive.installed.has("pockets")):
			closest = gap
			best = pocket
	return tr("ui_gauge_pocket") % [closest, tr(best.name)]


## В Кармане камера всплывает: вода остаётся снизу, вокруг воздух.
func _clear_air(delta: float) -> void:
	_air = move_toward(_air, 1.0 if boat.surfaced() else 0.0, delta * 0.5)
	RenderingServer.global_shader_parameter_set("air", _air)
	var sea: Environment = (%Water as WorldEnvironment).environment
	sea.fog_density = lerpf(0.034, 0.006, _air)
	sea.ambient_light_energy = lerpf(0.1, 1.5, _air)


# --- события ---

func _on_noticed(beast: String) -> void:
	_say_once("brood" if beast == "kochegar" else "hunt", 25.0)


func _on_grabbed(beast: String) -> void:
	_say_once("sachok" if beast == "sachok" else "petlya", 15.0)


func _on_damaged(amount: float, kind: String) -> void:
	inside.jolt(amount, kind)
	if kind == "stone":
		_say_once("stone", 15.0)
	elif kind == "bite":
		_say_once("bite2" if boat.hull < 50.0 else "bite", 12.0)


func _on_shocked() -> void:
	hud.flash(Color(0.55, 0.85, 1.0), 0.35)


func _say_once(id: String, pause: float) -> void:
	if not hud.talking() and _once_in(id, pause):
		hud.say([Map.data.say[id]], true)


func _once_in(id: String, pause: float) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _quiet.get(id, 0.0):
		return false
	_quiet[id] = now + pause
	return true


func _near(spot: Dictionary, distance: float) -> bool:
	return Vector2(boat.position.x - spot.x, boat.position.z - spot.z).length() < distance


# --- финалы ---

func _finish(ending: String) -> void:
	if _over:
		return
	_over = ending
	arm.abort()
	_sit(false)
	player.frozen = true
	boat.set_physics_process(false)
	if ending == "dead":
		sound.play("boom", 0.0)
		hud.flash(Color(0.4, 0.0, 0.0), 1.0)
		player.trauma = 1.0
	await get_tree().create_timer(1.4).timeout
	if ending == "dead":
		var words: Array = Map.data.endings.dead
		hud.show_ending(tr(words[0]), "\n\n".join(words.slice(1).map(func(key: String) -> String: return tr(key))), tr("ui_return_pocket"))
		return
	DirAccess.remove_absolute(SAVE)
	var words: Array = Map.data.endings.signal
	var text: String = "\n\n".join(words.slice(1).map(func(key: String) -> String: return tr(key)))
	text += "\n\n" + tr("ui_ending_sent") % [archive.found.size(), archive.total(), shots.size(), Map.data.beasts.size()]
	hud.show_ending(tr(words[0]), text, tr("ui_to_title"))


func _after_ending() -> void:
	if _over != "dead":
		get_tree().reload_current_scene()
		return
	_over = ""
	goal = _safe_goal
	_order = -1
	inside.seal_all()
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		beast.zap()
	boat.transform = _safe
	boat.velocity = Vector3.ZERO
	boat.hull = 100.0
	boat.battery = 80.0
	boat.reactor = 1
	boat.heat = 1.0
	boat.netted = false
	boat.cruise = false
	boat.lamp.visible = true
	arm.abort()
	finale.reset(_adrift_saved)
	boat.set_physics_process(true)
	player.frozen = false
	hud.open("")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
