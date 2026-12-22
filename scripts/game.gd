extends Node3D
## Ход игры: что делает каждая кнопка в лодке, задания по порядку, ящики и кассеты,
## гибель и сохранение. Последний акт лежит отдельно, в finale.gd.

const SAVE := "user://save.json"
const STORY := 3 ## номер сюжета в сохранении, старые не подходят
const SHOTS := "user://photos/"
const SHOT_RANGE := 55.0 ## с какого расстояния снимок животного засчитывается
const LEVER_PULL := 0.011 ## сколько рычаг проходит за точку движения мыши
const FUSE_TIME := [420.0, 760.0] ## раз во сколько секунд само выбивает предохранитель

var goal := 0
var archive := Archive.new()
var shots := {} ## животное -> файл снимка

var _playing := false ## false, пока открыто главное меню
var _over := ""
var _safe := Transform3D.IDENTITY ## откуда продолжим после гибели
var _safe_goal := 0
var _seen := {} ## где уже были: id обломков и карманов
var _boxes := {} ## номер ящика -> что на нём записано
var _tapes := {} ## карман -> запись доктора Вэнс
var _cassettes := {} ## номер ящика -> кассета Коула и Брукса, лежавшая внутри
var _notes := {} ## лист -> автор, заголовок и строки
var _tape := 0 ## какая кассета вставлена: номер ящика
var _tape_new := false
var _adrift_saved := false ## сохранение уже после взрыва
var _held := "" ## что игрок держит нажатым
var _quiet := {} ## реплика -> когда её можно повторить
var _back := "" ## куда вернуться из настроек и альбома
var _was_hidden := false
var _air := 0.0
var _fuse_left := 600.0

@onready var boat: Boat = %Boat
@onready var ocean: Node3D = %Ocean
@onready var inside: Interior = %Interior
@onready var player: Player = %Player
@onready var hud: Hud = %HUD
@onready var arm: Arm = %Arm
@onready var finale: Finale = %Finale
@onready var sound: Sound = %Sound
@onready var title: Node3D = %Title


func _ready() -> void:
	_read_writings()
	finale.setup(self)
	inside.setup(offer)
	inside.gauge.attach(boat)
	inside.echo.attach(boat)
	hud.feed.texture = boat.picture()
	hud.picked.connect(_on_menu)
	arm.took.connect(_on_took)
	arm.unsealed.connect(_say_once.bind("seal", 20.0))
	arm.blocked.connect(func() -> void:
		hud.note("ui_arm_blocked")
		_leave_arm())
	arm.sparked.connect(func() -> void:
		sound.play("stone", 0.4)
		boat.trauma = maxf(boat.trauma, 0.25))
	boat.lured.connect(func(done: bool) -> void:
		if done:
			sound.play("bite", 0.3)
		_say_once("decoy" if done else "decoy_none", 6.0))
	player.stepped.connect(sound.play.bind("step"))
	boat.noticed.connect(func(beast: String) -> void: _say_once("brood" if beast == "kochegar" else "hunt", 25.0))
	boat.grabbed.connect(func(beast: String) -> void: _say_once("sachok" if beast == "sachok" else "petlya", 15.0))
	boat.damaged.connect(_on_damaged)
	boat.shocked.connect(func() -> void: hud.flash(Color(0.55, 0.85, 1.0), 0.3))
	boat.sunk.connect(finish.bind("dead"))
	inside.leaked.connect(_say_once.bind("leak", 5.0))
	inside.patched.connect(func() -> void:
		sound.play("lever")
		_say_once("patched", 5.0))
	_place_start()
	_open_title()


func _read_writings() -> void:
	var box_file: Dictionary = _json("res://data/boxes.json")
	for box: Dictionary in box_file.boxes:
		_boxes[int(box.n)] = box.lines
	for tape: Dictionary in box_file.tapes:
		_tapes[tape.pocket] = tape.lines
	for tape: Dictionary in box_file.cassettes:
		_cassettes[int(tape.after)] = tape.lines
	for sheet: Dictionary in _json("res://data/notes.json"):
		_notes[sheet.id] = sheet


func _json(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _process(delta: float) -> void:
	hud.set_cabin("hit", player.trauma * player.trauma)
	hud.set_cabin("alarm", 0.6 if boat.hull < 25.0 else 0.0)
	if not _playing or _over:
		return
	var pocket: Dictionary = ocean.pocket_at(boat.position)
	boat.hidden = not pocket.is_empty() and not boat.adrift
	if boat.hidden:
		boat.hull = minf(boat.hull + delta * 1.5, 100.0)
		boat.battery = minf(boat.battery + delta * 1.0, 100.0)
		if archive.installed.has("decoy"):
			boat.lures = Boat.LURES
	_hold(delta)
	_check_places(pocket)
	_check_goal(pocket)
	if _over:
		return
	_clear_air(delta)
	_watch_boat(delta)
	hud.name_thing(tr(offer(inside.hover)) if inside.hover and not hud.reading() else "")
	var spot := goal_spot()
	var target := Map.on_floor(spot) if spot else Vector3.INF
	inside.gauge.target = target
	inside.echo.goal = target


# --- руки игрока ---

func _unhandled_input(event: InputEvent) -> void:
	if not _playing or _over:
		return
	if event.is_action_pressed("pause"):
		_pause(true)
	elif hud.reading():
		if event.is_action_pressed("press") or event.is_action_pressed("use") or event.is_action_pressed("leave"):
			hud.put_away()
			player.frozen = false
			sound.play("paper")
	elif event.is_action_pressed("leave") and player.seated:
		_leave_arm()
	elif event.is_action_pressed("press") or event.is_action_pressed("use"):
		if not player.seated:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if inside.hover:
			press(inside.hover)
	elif event.is_action_released("press") or event.is_action_released("use"):
		release()
	elif event is InputEventMouseMotion and _held == "lever_depth":
		inside.lever = clampf(inside.lever - event.relative.y * LEVER_PULL, -1.0, 1.0)


## Что будет, если нажать эту вещь сейчас. Ключ надписи или пусто, если нажать нельзя.
func offer(id: String) -> String:
	if inside.carrying:
		return "ui_do_place" if id.begins_with("slot_") else ""
	if id.begins_with("leak_"):
		return "ui_do_patch"
	if id.begins_with("slot_"):
		return "ui_do_replay" if archive.found.has(_wreck_of(int(id.trim_prefix("slot_")))) else ""
	if id.begins_with("note_"):
		return "ui_do_read"
	match id:
		"tray_door": return "ui_do_tray" if inside.tray else ""
		"tape_player": return "ui_do_tape" if _tape > 0 else ""
		"chart": return "ui_do_chart"
		"fuse": return "" if inside.fused else "ui_do_fuse"
		"lever_power": return "" if boat.adrift else "ui_do_power"
		"pull_buoy": return "ui_do_buoy" if goal_kind() == "buoy" and finale.step == "drift" else ""
	if not inside.powered():
		return ""
	if id == "btn_arm":
		return "" if boat.adrift else ("ui_do_arm_off" if player.seated else "ui_do_arm")
	if id.begins_with("arm_"):
		return "ui_do_" + id if arm.working else ""
	if boat.adrift and id in ["btn_shock", "btn_decoy"]:
		return ""
	if id == "btn_decoy" and not archive.installed.has("decoy"):
		return "ui_do_no_decoy"
	return "ui_do_" + id


func press(id: String) -> void:
	_held = id
	sound.play("button")
	if id.begins_with("slot_"):
		_use_slot(int(id.trim_prefix("slot_")))
		return
	if id.begins_with("note_"):
		_read(id)
		return
	match id:
		"btn_fwd": boat.drive = 0.0 if boat.drive > 0.0 else 1.0
		"btn_back": boat.drive = 0.0 if boat.drive < 0.0 else -1.0
		"lever_depth": player.steady = true
		"btn_camera": take_photo()
		"btn_lamp":
			inside.press(id, true)
			boat.lamp.visible = not boat.lamp.visible
		"btn_ping":
			inside.press(id, true)
			boat.pulse()
		"btn_shock": _shock()
		"btn_decoy":
			inside.press(id, true)
			if archive.installed.has("decoy"):
				boat.drop_lure()
		"btn_arm":
			if player.seated:
				_leave_arm()
			else:
				_use_arm()
		"lever_power":
			boat.reactor = boat.reactor % 3 + 1
			sound.play("lever")
			if boat.reactor == 1:
				_say_once("cooling", 60.0)
		"fuse":
			inside.fused = true
			sound.play("lever")
			log_line("fuse_ok")
		"tray_door":
			sound.play("lever")
			inside.take_box()
			_say_once("slot", 60.0)
		"tape_player":
			_tape_new = false
			sound.play("tape")
			hud.say(_cassettes[_tape], true)
		"chart": _open_chart()
		"pull_buoy":
			inside.pull_buoy()
			finale.launch_buoy()


func release() -> void:
	if _held:
		inside.press(_held, false)
	_held = ""
	player.steady = false
	boat.steer = 0.0
	arm.move = Vector3.ZERO
	arm.squeeze = false


## То, что работает, пока кнопку держат.
func _hold(delta: float) -> void:
	if _held and inside.hover != _held and _held != "lever_depth" and not _held.begins_with("leak_"):
		release() # палец соскользнул
	var on := inside.powered()
	if not on:
		boat.drive = 0.0
	inside.press("btn_fwd", boat.drive > 0.0)
	inside.press("btn_back", boat.drive < 0.0)
	inside.press("btn_arm", arm.working)
	for id: String in ["btn_left", "btn_right", "btn_camera", "btn_shock", "arm_left", "arm_right", "arm_up", "arm_down", "arm_out", "arm_in", "arm_grip"]:
		inside.press(id, _held == id)
	boat.steer = float(_held == "btn_left") - float(_held == "btn_right") if on else 0.0
	arm.move = Vector3(float(_held == "arm_right") - float(_held == "arm_left"),
		float(_held == "arm_up") - float(_held == "arm_down"), float(_held == "arm_out") - float(_held == "arm_in"))
	arm.squeeze = _held == "arm_grip"
	if _held == "lever_depth":
		inside.lever = clampf(inside.lever - Settings.stick_look(delta).y * 1.5, -1.0, 1.0)
	else:
		inside.lever = move_toward(inside.lever, 0.0, delta * 3.0) # пружина
	boat.lift = inside.lever if absf(inside.lever) > 0.08 and on else 0.0
	var done := inside.patch(delta, _held.begins_with("leak_"))
	if arm.working:
		done = arm.cutting
		inside.show_reach(_reach_text())
	hud.patch_bar.value = done
	hud.patch_bar.visible = done > 0.0


## Красная кнопка: один снимок носовой камерой. Животное в кадре попадает в альбом.
func take_photo() -> void:
	sound.play("photo")
	boat.spend(0.3)
	boat.shoot()
	inside.develop()
	var best: Beast = null
	var score := INF
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		var gap := beast.global_position.distance_to(boat.camera.global_position)
		var reach := SHOT_RANGE + (50.0 if beast.id in ["kochegar", "viselnik"] else 0.0)
		if gap > reach or not boat.camera.is_position_in_frustum(beast.global_position):
			continue
		var rank := gap + (1000.0 if shots.has(beast.id) else 0.0) # новое животное важнее
		if rank < score:
			score = rank
			best = beast
	if best == null or shots.has(best.id):
		return
	DirAccess.make_dir_recursive_absolute(SHOTS)
	var file := SHOTS + best.id + ".jpg"
	shots[best.id] = file
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		boat.picture().get_image().save_jpg(file)
	await get_tree().create_timer(2.0).timeout
	hud.note(tr("ui_photo_new") % [tr(Map.data.beasts[best.id].name), shots.size(), Map.data.beasts.size()])


func _shock() -> void:
	if not boat.shock():
		_say_once("cold", 5.0)
	elif goal_kind() == "bomb" and near(Map.place("boat19"), Finale.SPARK):
		goal += 1
		finale.light_bomb()


func _use_arm() -> void:
	if not arm.nearest():
		hud.note("ui_arm_far")
		return
	boat.drive = 0.0
	arm.start(arm.nearest())
	player.sit(inside.part("eye_arm"))
	sound.play("lever")
	_say_once("arm", 120.0)


func _leave_arm() -> void:
	release()
	arm.stop()
	if arm.working:
		return # клешня несёт ящик, бросать нельзя
	inside.show_reach("")
	player.stand()


func _reach_text() -> String:
	if not arm.ready_to_work():
		return "ui_arm_wait"
	var gap := arm.gap_to_box()
	if gap > Arm.GRIP:
		return tr("ui_arm_gap") % gap
	return "ui_arm_cut" if arm.target.seals > 0 else "ui_arm_grab"


# --- ящики, кассеты, листы, карта ---

func _on_took(id: String) -> void:
	inside.fill_tray(id)
	inside.show_reach("")
	player.stand()
	release()
	sound.play("stone")
	log_line("tray")


func _use_slot(n: int) -> void:
	if not inside.carrying:
		sound.play("tape")
		hud.say(_boxes[n], true)
		return
	var id := inside.carrying
	if n != int(Map.place(id).n):
		log_line("slot_wrong")
		return
	inside.store_box(n)
	sound.play("lever")
	archive.found[id] = true
	hud.say([Map.data.say.box] + _boxes[n], true)
	if _cassettes.has(n):
		_tape = n
		_tape_new = true
		hud.say([Map.data.say.cassette])
	for fresh in archive.install():
		hud.say([Map.data.say["up_" + fresh]])
	_use_archive()


## Включает всё, что уже собрано из ящиков.
func _use_archive() -> void:
	archive.apply(boat)
	inside.echo.names = archive.installed.has("hydrophone")
	inside.echo.blind = archive.installed.has("blindspots")
	if archive.installed.has("decoy") and boat.lures == 0:
		boat.lures = 1


func _read(id: String) -> void:
	var sheet: Dictionary = _notes[id]
	var words := PackedStringArray()
	for line: String in sheet.lines:
		words.append(tr(line))
	words.append("— " + tr(Map.data.who[sheet.who].name).get_slice(",", 0))
	hud.show_sheet(tr(sheet.title), "\n\n".join(words))
	_lift_paper()


func _open_chart() -> void:
	var known: Array = ocean.pockets.filter(func(pocket: Dictionary) -> bool: return not pocket.hidden or archive.installed.has("pockets"))
	var marks: Array = Map.data.wrecks.filter(func(wreck: Dictionary) -> bool:
		return _seen.has(wreck.id) or Map.data.goals[goal].get("target") == wreck.id or not wreck.id in ["boat19", "ark1"])
	(%HUD.get_node("%Chart") as Chart).open(boat, goal_spot(), marks, known, _seen)
	hud.show_map(goal_text(), tr("ui_map_text") % [archive.found.size(), archive.total(), tr(Map.zone_at(boat.position.x).name)])
	_lift_paper()


func _lift_paper() -> void:
	sound.play("paper")
	player.frozen = true
	release()


func _wreck_of(n: int) -> String:
	for wreck: Dictionary in Map.data.wrecks:
		if int(wreck.get("n", 0)) == n:
			return wreck.id
	return ""


# --- места и задания ---

func _check_places(pocket: Dictionary) -> void:
	for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
		if not _seen.has(wreck.id) and near(wreck, wreck.radius):
			_seen[wreck.id] = true
			hud.say(wreck.lines)
			hud.note(wreck.name)
	if pocket.is_empty():
		_was_hidden = false
		return
	if not _seen.has(pocket.id):
		_seen[pocket.id] = true
		hud.note(pocket.name)
		for place: Dictionary in Map.data.pockets:
			if place.id == pocket.id:
				hud.say(place.lines)
		if _tapes.has(pocket.id):
			hud.say(_tapes[pocket.id])
	if not _was_hidden and not boat.adrift and finale.step == "":
		_was_hidden = true
		_keep()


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
		"bomb":
			if near(Map.place("boat19"), Finale.SPARK):
				finale.say("bomb_ready")
		"gate":
			if boat.position.x > Map.GATE.x + 4.0:
				goal += 1
		"lake":
			if boat.surfaced():
				goal += 1
				finale.say("lake")
	if goal == before:
		return
	sound.play("found", 0.0)
	hud.show_goal(goal_text())
	if not boat.adrift and finale.step == "" and not inside.carrying:
		_keep()


## Запоминает это место: сюда вернёмся после гибели.
func _keep() -> void:
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.hunting() or beast.stuck:
			return # не посреди погони
	_safe = boat.transform
	_safe_goal = goal
	save()


func goal_kind() -> String:
	return Map.data.goals[goal].kind


func goal_text() -> String:
	return tr(Map.data.goals[goal].text)


## Куда сейчас плыть. Пусто, если дело внутри лодки.
func goal_spot() -> Dictionary:
	var task: Dictionary = Map.data.goals[goal]
	match task.kind:
		"wreck", "pocket", "bomb":
			return Map.place(task.target)
		"box":
			return {} if inside.tray == task.target or inside.carrying == task.target else Map.place(task.target).box
		"gate":
			return { x = Map.GATE.x + 10.0, z = Map.GATE.y }
		"lake":
			var ahead := boat.position.x + 40.0
			return { x = minf(ahead, Map.LAKE.x), z = Map.lane(ahead) }
	return {}


func near(spot: Dictionary, distance: float) -> bool:
	return Vector2(boat.position.x - spot.x, boat.position.z - spot.z).length() < distance


# --- состояние лодки ---

func _watch_boat(delta: float) -> void:
	if boat.battery < 20.0 and not boat.adrift:
		_say_once("dark" if boat.battery == 0.0 else "cold", 60.0)
	if boat.swelling > 0.0:
		_say_once("rise_2" if boat.swelling > 8.0 else "rise_1", 9.0)
		if _once_in("swell", 1.6):
			sound.play("creak", 0.4)
			player.trauma = maxf(player.trauma, 0.25 + boat.swelling * 0.02)
	_fuse_left -= delta
	if _fuse_left < 0.0:
		_fuse_left = randf_range(FUSE_TIME[0], FUSE_TIME[1])
		if finale.step == "" and not arm.working and not boat.hidden:
			inside.blow_fuse()
	if not inside.fused:
		_say_once("fuse", 40.0)


## В Кармане камера всплывает: вода остаётся снизу, вокруг воздух.
func _clear_air(delta: float) -> void:
	_air = move_toward(_air, 1.0 if boat.surfaced() else 0.0, delta * 0.5)
	RenderingServer.global_shader_parameter_set("air", _air)
	var sea: Environment = (%Water as WorldEnvironment).environment
	sea.fog_density = lerpf(0.034, 0.006, _air)
	sea.ambient_light_energy = lerpf(0.1, 1.5, _air)


func _on_damaged(amount: float, kind: String) -> void:
	inside.jolt(amount, kind)
	if kind == "stone":
		_say_once("stone", 15.0)
	elif kind == "bite":
		_say_once("bite2" if boat.hull < 50.0 else "bite", 12.0)


## Строка самописца из world.json, раздел say.
func log_line(id: String) -> void:
	hud.say([Map.data.say[id]], not hud.busy())


func _say_once(id: String, pause: float) -> void:
	if _once_in(id, pause):
		log_line(id)


func _once_in(id: String, pause: float) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _quiet.get(id, 0.0):
		return false
	_quiet[id] = now + pause
	return true


# --- меню и сохранение ---

func _open_title() -> void:
	_playing = false
	player.frozen = true
	hud.feed.visible = true
	title.start(boat, %Water)
	hud.show_title(FileAccess.file_exists(SAVE))


func begin(fresh: bool) -> void:
	fresh = fresh or not _load()
	if fresh:
		DirAccess.remove_absolute(SAVE)
	title.stop()
	hud.feed.visible = false
	hud.open("")
	_playing = true
	player.frozen = false
	_fuse_left = randf_range(FUSE_TIME[0], FUSE_TIME[1])
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	boat.shoot()
	hud.flash(Color.BLACK, 1.0)
	if fresh:
		hud.say(Map.data.intro)
	hud.show_goal(goal_text())


func _pause(on: bool) -> void:
	get_tree().paused = on
	release()
	hud.open("Pause" if on else "")
	if not on:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.seated else Input.MOUSE_MODE_CAPTURED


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
		"back": hud.open(_back)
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
		seen = _seen, shots = shots, boxes = archive.found, upgrades = archive.installed,
		tray = _loose_box(), tape = _tape, adrift = _adrift_saved, story = STORY,
	}))


## Ящик, который уже в лодке, но ещё не в гнезде.
func _loose_box() -> String:
	return inside.tray if inside.tray else inside.carrying


## Возвращает false, если сохранения нет или оно от прежнего сюжета.
func _load() -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if not data is Dictionary or data.get("story") != STORY:
		return false
	archive.found = data.boxes
	archive.installed = data.upgrades
	for id: String in archive.found:
		ocean.take_box(id)
		inside.fill_slot(int(Map.place(id).n))
	if data.tray:
		ocean.take_box(data.tray)
	inside.reset_box(data.tray)
	_use_archive()
	_tape = int(data.tape)
	_adrift_saved = data.adrift
	finale.reset(_adrift_saved)
	goal = int(data.goal)
	_safe_goal = goal
	_seen = data.seen
	shots = data.shots
	boat.transform = Transform3D(Basis(Vector3.UP, data.turn), Vector3(data.at[0], data.at[1], data.at[2]))
	_safe = boat.transform
	return true


## Взрыв позади, реактора нет. Отсюда и начнём, если не дотянем.
func keep_adrift() -> void:
	while goal_kind() != "gate":
		goal += 1
	_adrift_saved = true
	_safe = boat.transform
	_safe_goal = goal
	hud.show_goal(goal_text())
	save()


func _place_start() -> void:
	var start := { x = Map.data.width * 0.045, z = Map.data.depth * 0.48 }
	boat.position = Map.on_floor(start, 12.0)
	var to := Map.place(Map.data.goals[0].target)
	boat.look_at(Vector3(to.x, boat.position.y, to.z))
	boat.rotate_y(0.35) # первый поворот игрок делает сам
	_safe = boat.transform
	player.position = inside.position + inside.part("stand_start").position


# --- конец ---

func finish(ending: String) -> void:
	if _over:
		return
	_over = ending
	release()
	arm.abort()
	inside.show_reach("")
	hud.put_away()
	player.stand()
	player.frozen = true
	boat.set_physics_process(false)
	if ending == "dead":
		sound.play("boom", 0.0)
		hud.flash(Color(0.4, 0.0, 0.0), 1.0)
		player.trauma = 1.0
	await get_tree().create_timer(1.6).timeout
	var words: Array = Map.data.endings[ending]
	var text: String = "\n\n".join(words.slice(1).map(func(key: String) -> String: return tr(key)))
	if ending == "dead":
		hud.show_ending(tr(words[0]), text, tr("ui_return_pocket"))
		return
	DirAccess.remove_absolute(SAVE)
	text += "\n\n" + tr("ui_ending_sent") % [archive.found.size(), archive.total(), shots.size(), Map.data.beasts.size()]
	hud.show_ending(tr(words[0]), text, tr("ui_to_title"))


func _after_ending() -> void:
	if _over != "dead":
		get_tree().reload_current_scene()
		return
	_over = ""
	goal = _safe_goal
	inside.seal_all()
	inside.reset_box(_loose_box())
	inside.fused = true
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		beast.zap()
	boat.transform = _safe
	boat.velocity = Vector3.ZERO
	boat.drive = 0.0
	boat.hull = 100.0
	boat.battery = 80.0
	boat.reactor = 1
	boat.heat = 1.0
	boat.netted = false
	boat.lamp.visible = true
	finale.reset(_adrift_saved)
	boat.set_physics_process(true)
	player.frozen = false
	hud.open("")
	hud.show_goal(goal_text())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
