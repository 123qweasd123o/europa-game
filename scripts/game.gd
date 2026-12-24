extends Node3D
## Ход игры: что делает каждая кнопка в лодке, задания по порядку, ящики и кассеты,
## гибель и сохранение. Последний акт лежит отдельно, в finale.gd.

const SAVE := "user://save.json"
const STORY := 3 ## номер сюжета в сохранении, старые не подходят
const SHOTS := "user://photos/"
const FILM_RANGE := 48.0 ## с какого расстояния животное на экране попадает в запись
const FILM_TIME := 1.6 ## сколько секунд оно должно быть в кадре
const HELM_FOV := 68.0 ## угол зрения в кресле: экран занимает почти всё
const ARM_FOV := 62.0 ## и у пульта руки
const LEVER_PULL := 0.011 ## сколько рычаг проходит за точку движения мыши
const SEA_MURK := 0.021 ## муть воды, то же число в sea.gdshaderinc
const DARK_SEA := Color(0.0003, 0.0007, 0.0008) ## во что уходит даль: там черно
const NIGHT_SEA := Color(0.0016, 0.004, 0.0026)
const LAKE_SEA := Color(0.03, 0.098, 0.108)
const HOT := 0.7 ## при таком перегреве трансформатора самописец предупреждает
const AHEAD := 34.0 ## на столько метров вперёд по маршруту смотрят приборы
const AT_BOX := 34.0 ## подошли к вехе, значит, и обломок найден
const ASTRAY := 70.0 ## дальше этого от маршрута они ведут обратно к нему

var goal := 0
var archive := Archive.new()
var shots := {} ## животное -> файл с кадром записи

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
var _was_seated := false ## за руку взялись прямо из кресла
var _held := "" ## что игрок держит нажатым
var _quiet := {} ## реплика -> когда её можно повторить
var _back := "" ## куда вернуться из настроек и альбома
var _was_hidden := false
var _air := 0.0
var _night := 0.0
var _warned := {} ## о ком из животных уже рассказали
var _next_warn := 3.0
var _marked := false ## игрок поставил на карте верную отметку
var _filming := {} ## животное -> сколько секунд оно уже в кадре

@onready var boat: Boat = %Boat
@onready var ocean: Node3D = %Ocean
@onready var inside: Interior = %Interior
@onready var player: Player = %Player
@onready var hud: Hud = %HUD
@onready var arm: Arm = %Arm
@onready var finale: Finale = %Finale
@onready var sound: Sound = %Sound
@onready var title: Node3D = %Title
@onready var chart: Chart = %HUD.get_node("%Chart")
@onready var kryshka: Kryshka = %Kryshka


func _ready() -> void:
	_read_writings()
	finale.setup(self)
	sound.arm = arm
	inside.setup(offer)
	inside.gauge.attach(boat)
	inside.echo.attach(boat)
	inside.finder.attach(boat)
	(boat.get_node("%ArmGlass") as ArmGlass).arm = arm
	inside.echo.iron = (Map.data.wrecks + [Map.data.probe]).map(func(wreck: Dictionary) -> Vector2: return Vector2(wreck.x, wreck.z))
	inside.echo.touched.connect(func(danger: bool) -> void: # не на каждый оборот, иначе это просто шум
		if _once_in("contact" if danger else "blip", 20.0 if danger else 9.0):
			sound.play("contact" if danger else "blip", 0.02))
	chart.picked.connect(_on_pick)
	(%HUD.get_node("%Book") as Book).flipped.connect(sound.play.bind("paper"))
	%Dread.busy = hud.busy
	%Prologue.done.connect(begin.bind(true))
	hud.feed.texture = boat.picture()
	hud.picked.connect(_on_menu)
	arm.took.connect(_on_took)
	arm.blocked.connect(func() -> void:
		hud.note("ui_arm_blocked")
		_leave_arm())
	arm.unfolded.connect(func() -> void:
		sound.play("lever")
		_say_once("arm", 120.0))
	boat.lured.connect(func(done: bool) -> void:
		if done:
			sound.play("lever", 0.2)
		_say_once("decoy" if done else "decoy_none", 6.0))
	player.stepped.connect(sound.play.bind("step"))
	boat.noticed.connect(func(beast: String) -> void: _say_once("brood" if beast == "kochegar" else ("hunt_" + beast if Map.data.say.has("hunt_" + beast) else "hunt"), 25.0))
	boat.dazzled.connect(func(_beast: String) -> void: _say_once("light", 25.0))
	boat.grabbed.connect(func(beast: String) -> void: _say_once("sachok" if beast == "sachok" else "petlya", 15.0))
	boat.damaged.connect(_on_damaged)
	boat.shocked.connect(func() -> void: hud.flash(Color(0.55, 0.85, 1.0), 0.3))
	boat.blinded.connect(_say_once.bind("blind", 8.0))
	boat.overheated.connect(_blow_fuse.bind("fuse_heat"))
	inside.struck.connect(_blow_fuse.bind("fuse_hit"))
	kryshka.setup(boat)
	kryshka.warned.connect(func(step: int) -> void:
		log_line("rise_%d" % step)
		if step == 2:
			sound.play("moan", 0.04)
			inside.flicker(0.5))
	kryshka.began.connect(func() -> void: # лодка замирает, взгляд прилипает к экрану
		release()
		hud.put_away()
		hud.hush()
		inside.press("btn_fwd", false)
		boat.drive = 0.0
		boat.steer = 0.0
		boat.lift = 0.0
		boat.anchored = true
		boat.zoomed = false
		boat.hidden = true # остальные звери разбежались
		get_tree().call_group("beasts", "zap")
		player.frozen = true
		player.sit(inside.helm_eye(), 60.0)
		inside.flicker(1.2)
		sound.play("creak", 0.1))
	kryshka.turned.connect(func() -> void:
		sound.play("roar", 0.02)
		log_line("kryshka_1"))
	kryshka.closing.connect(sound.play.bind("jaws", 0.0))
	kryshka.swallowed.connect(_swallowed)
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
	if kryshka.hunting:
		return # она уже летит на нас, управлять нечем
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
	_film_beasts(delta)
	_warn_beasts(delta)
	if player.seated and Input.get_vector("left", "right", "forward", "back").length() > 0.5:
		_get_up()
	var target := heading()
	inside.gauge.target = target
	inside.echo.goal = target
	inside.finder.target = target


# --- руки игрока ---

func _unhandled_input(event: InputEvent) -> void:
	if not _playing or _over or kryshka.hunting:
		return
	if hud.reading(): # лист или карту убирает любой щелчок мимо, правая кнопка и Escape
		for id: String in ["press", "use", "leave", "pause"]:
			if event.is_action_pressed(id):
				get_viewport().set_input_as_handled()
				_put_away()
				return
	elif event.is_action_pressed("pause"):
		_pause(true)
	elif event.is_action_pressed("leave") and player.seated:
		_get_up()
	elif event.is_action_pressed("press") or event.is_action_pressed("use"):
		if not player.seated:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if inside.hover:
			press(inside.hover)
	elif event.is_action_released("press") or event.is_action_released("use"):
		release()
	elif event is InputEventMouseMotion and _held == "lever_depth":
		inside.lever = clampf(inside.lever - event.relative.y * LEVER_PULL, -1.0, 1.0)


func _put_away() -> void:
	hud.put_away()
	player.frozen = false
	_set_mouse()
	sound.play("paper")


## Мышь свободна, пока сидим или читаем. На ходу она поворачивает голову.
func _set_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.seated or hud.reading() else Input.MOUSE_MODE_CAPTURED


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
		"book": return "ui_do_book"
		"seat": return "" if player.seated else "ui_do_seat"
		"fuse": return "" if inside.fused else "ui_do_fuse"
		"lever_power": return "" if boat.adrift else "ui_do_power"
		"pull_buoy": return "ui_do_buoy" if goal_kind() == "buoy" and finale.step == "drift" else ""
	if not inside.powered():
		return ""
	if id == "btn_arm":
		return "" if boat.adrift else ("ui_do_arm_off" if arm.working else "ui_do_arm")
	if id.begins_with("arm_"):
		return "ui_do_" + id if arm.ready_to_work() else ""
	if boat.adrift and id in ["btn_shock", "btn_decoy"]:
		return ""
	if id == "btn_decoy" and not archive.installed.has("decoy"):
		return "ui_do_no_decoy"
	return "ui_do_" + id


func press(id: String) -> void:
	_held = id
	if id != "arm_screen":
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
		"seat": sit_down()
		"btn_camera":
			boat.zoomed = not boat.zoomed
			sound.play("zoom", 0.0)
		"btn_lamp":
			boat.switch_lamp()
		"btn_night":
			boat.switch_night()
			sound.play("night" if boat.night else "zoom", 0.0)
		"btn_shock": _shock()
		"btn_decoy":
			inside.press(id, true)
			if archive.installed.has("decoy"):
				boat.drop_lure()
		"btn_arm":
			if arm.working:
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
		"book":
			hud.show_book(shots, archive.found)
			_lift_paper()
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
	arm.point = Vector2.INF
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
	inside.press("btn_camera", boat.zoomed)
	inside.press("btn_lamp", boat.lamp.visible)
	inside.press("btn_night", boat.night)
	for id: String in ["btn_left", "btn_right", "btn_shock", "arm_left", "arm_right", "arm_up", "arm_down", "arm_out", "arm_in", "arm_grip"]:
		inside.press(id, _held == id)
	boat.steer = float(_held == "btn_left") - float(_held == "btn_right") if on else 0.0
	arm.move = Vector3(float(_held == "arm_right") - float(_held == "arm_left"),
		float(_held == "arm_up") - float(_held == "arm_down"), float(_held == "arm_out") - float(_held == "arm_in"))
	arm.squeeze = _held == "arm_grip"
	arm.point = inside.arm_cursor() if _held == "arm_screen" else Vector2.INF
	if _held == "lever_depth":
		inside.lever = clampf(inside.lever - Settings.stick_look(delta).y * 1.5, -1.0, 1.0)
	else:
		inside.lever = move_toward(inside.lever, 0.0, delta * 3.0) # пружина
	boat.lift = inside.lever if absf(inside.lever) > 0.08 and on else 0.0
	var done := inside.patch(delta, _held.begins_with("leak_"))
	if arm.working:
		inside.show_reach(_reach_text())
	hud.patch_bar.value = done
	hud.patch_bar.visible = done > 0.0


## Гидрофон узнаёт животное раньше, чем его видно, и бортовой архив читает заметку доктора Вэнс:
## на что оно плывёт и что делать. Про каждый вид один раз.
func _warn_beasts(delta: float) -> void:
	_next_warn -= delta
	if _next_warn > 0.0 or boat.hidden:
		return
	_next_warn = 0.5
	var urgent := ""
	var close := INF
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		var stats: Dictionary = Map.data.beasts[beast.id]
		if _warned.has(beast.id) or not stats.has("tip"):
			continue
		var gap := beast.global_position.distance_to(boat.global_position)
		if gap < stats.warn and gap - (60.0 if beast.dangerous() else 0.0) < close:
			urgent = beast.id
			close = gap - (60.0 if beast.dangerous() else 0.0)
	if urgent == "" or (hud.busy() and not Map.data.beasts[urgent].mode in ["hunt", "net", "ambush"]):
		return
	_warned[urgent] = true
	hud.say([{ who = "vance", name = "who_guide", text = Map.data.beasts[urgent].tip, wait = 1.0 }])


## Самописец сам записывает животное, если оно немного побыло на большом экране.
func _film_beasts(delta: float) -> void:
	if not inside.powered() or player.eyes.global_position.z > Interior.FRONT:
		_filming.clear()
		return
	var seen := {}
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if shots.has(beast.id) or seen.has(beast.id):
			continue
		var reach := FILM_RANGE * (1.5 if boat.zoomed else 1.0) * (1.4 if boat.night else (1.0 if boat.lamp.visible else 0.6))
		if beast.id in ["kochegar", "viselnik"]:
			reach += 50.0
		if beast.global_position.distance_to(boat.camera.global_position) < reach and boat.camera.is_position_in_frustum(beast.global_position):
			seen[beast.id] = _filming.get(beast.id, 0.0) + delta
	_filming = seen
	for id: String in seen:
		if seen[id] > FILM_TIME:
			_film(id)
			return


func _film(id: String) -> void:
	DirAccess.make_dir_recursive_absolute(SHOTS)
	var file := SHOTS + id + ".jpg"
	shots[id] = file
	inside.finder.recording = 3.0
	sound.play("photo")
	if DisplayServer.get_name() != "headless":
		boat.picture().get_image().save_jpg(file)
	hud.note(tr("ui_photo_new") % [tr(Map.data.beasts[id].name), shots.size(), Map.data.beasts.size()])


func _shock() -> void:
	var held := get_tree().get_nodes_in_group("beasts").any(func(beast: Beast) -> bool: return beast.stuck)
	if boat.battery >= Boat.SHOCK_COST and held:
		hud.hush()
		log_line("shaken")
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
	_was_seated = player.seated
	boat.zoomed = false
	arm.start(arm.nearest())
	player.sit(inside.arm_eye(), ARM_FOV)
	sound.play("lever")


## Кресло у пульта: экран перед лицом, кнопки под рукой.
func sit_down(at_once := false) -> void:
	if at_once:
		player.position = Vector3(0, inside.position.y, -3.1)
		player.rotation = Vector3.ZERO
	player.sit(inside.helm_eye(), HELM_FOV, at_once)
	sound.play("seat")


## Встать можно правой кнопкой мыши или просто шагнув в сторону.
func _get_up() -> void:
	if arm.working:
		_leave_arm()
		return
	release()
	player.stand()
	sound.play("seat")


func _leave_arm() -> void:
	release()
	arm.stop()
	if arm.working:
		return # клешня несёт ящик, бросать нельзя
	inside.show_reach("")
	if _was_seated:
		sit_down()
	else:
		player.stand()


func _reach_text() -> String:
	if not arm.ready_to_work():
		return "ui_arm_" + arm.step
	var gap := arm.gap_to_box()
	if gap > Arm.GRIP:
		return tr("ui_arm_gap") % gap
	return "ui_arm_grab"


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
	inside.give_book(archive.found.has("boat18"))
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
	var known: Array = ocean.pockets.filter(func(pocket: Dictionary) -> bool:
		return _seen.has(pocket.id) or (pocket.hidden and archive.installed.has("pockets")))
	chart.plan = archive.found.has("boat18")
	chart.taken = archive.found
	chart.open(boat, Map.data.wrecks.filter(func(wreck: Dictionary) -> bool: return _seen.has(wreck.id)), known, Map.data.goals[goal].target if at_sea() else "")
	_show_chart()
	_lift_paper()


func _show_chart() -> void:
	hud.show_map(goal_text(), tr("ui_map_text") % [archive.found.size(), archive.total(), tr(Map.zone_at(boat.position.x).name)])


## Игрок ткнул в карту. В нужном круге или квадрате карандаш обводит само место.
## Можно отметить и чужой круг: приборы поведут к его середине.
func _on_pick(place: Vector2) -> void:
	var spot := Map.place(Map.data.goals[goal].target) if at_sea() else {}
	var guess := chart.guess_at(place)
	_marked = not spot.is_empty() and (guess.get("id") == spot.id or (guess.is_empty() and Chart.same_square(place, Vector2(spot.x, spot.z))))
	if _marked:
		chart.set_pin(Vector2(spot.x, spot.z), spot.name)
	elif guess:
		chart.set_pin(guess.at, guess.name)
	else:
		chart.set_pin(place, "")
	sound.play("pencil")
	hud.show_goal(goal_text())
	_show_chart()


## Новое место: старая отметка стирается, самописец называет квадрат.
func _ask_mark() -> void:
	_marked = false
	chart.set_pin(Vector2.INF, "")
	if at_sea():
		var spot := Map.place(Map.data.goals[goal].target)
		hud.say([{ who = "log", text = "say_mark", fill = [tr(spot.name), Chart.square(Vector2(spot.x, spot.z))] }])


func _lift_paper() -> void:
	sound.play("paper")
	player.frozen = true
	release()
	_set_mouse()


func _wreck_of(n: int) -> String:
	for wreck: Dictionary in Map.data.wrecks:
		if int(wreck.get("n", 0)) == n:
			return wreck.id
	return ""


# --- места и задания ---

func _check_places(pocket: Dictionary) -> void:
	for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
		if not _seen.has(wreck.id) and (near(wreck, wreck.radius) or (wreck.has("box") and near(wreck.box, AT_BOX))):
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
	_ask_mark()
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
	if at_sea() and not _marked:
		var spot := Map.place(Map.data.goals[goal].target)
		return tr("ui_goal_mark") % [tr(spot.name), Chart.square(Vector2(spot.x, spot.z))]
	return tr(Map.data.goals[goal].text)


## Задание в море: место для него игрок сам отмечает на карте.
func at_sea() -> bool:
	return goal_kind() in ["wreck", "pocket"]


## Куда показывают приборы: в море на отметку игрока, рядом с делом на само дело.
func heading() -> Vector3:
	if at_sea():
		if chart.pin == Vector2.INF:
			return Vector3.INF
		var place := _along_route() if _marked else chart.pin
		return Map.on_floor({ x = place.x, z = place.y })
	var spot := goal_spot()
	return Map.on_floor(spot) if spot else Vector3.INF


## Ближайший поворот маршрута по дороге к отметке. Рядом с местом это само место.
func _along_route() -> Vector2:
	var end: int = Map.stops[goal]
	var here := Vector2(boat.position.x, boat.position.z)
	if here.distance_to(chart.pin) < AHEAD:
		return chart.pin
	var from: int = Map.stops.get(goal - 1, 0)
	var step := Map.nearest_step(here, mini(from, end), end)
	if here.distance_to(Map.route[step]) > ASTRAY:
		return Map.route[step]
	var left := AHEAD
	while step < end and left > 0.0:
		left -= Map.route[step].distance_to(Map.route[step + 1])
		step += 1
	return Map.route[step]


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
	kryshka.watch(delta, finale.step == "" and not boat.hidden and not arm.working)
	if finale.step != "":
		boat.strain = 0.0 # уходим от бомбы, тут уже не до трансформатора
	elif boat.strain > HOT and boat.reactor == 3:
		_say_once("heat", 25.0)


## Предохранитель выбивает только по двум причинам: перегрелся трансформатор или сильно ударили.
func _blow_fuse(why: String) -> void:
	if finale.step != "" or not inside.fused:
		return
	inside.blow_fuse()
	boat.reactor = mini(boat.reactor, 2)
	hud.hush()
	log_line(why)


## Лодка в пасти. Экран гаснет, дальше обычная гибель.
func _swallowed() -> void:
	boat.blame("kryshka")
	player.trauma = 1.0
	log_line("kryshka_2")
	inside.flicker(3.0)
	finish("dead")


## В Кармане камера всплывает: вода остаётся снизу, вокруг воздух.
func _clear_air(delta: float) -> void:
	_air = move_toward(_air, 1.0 if boat.surfaced() else 0.0, delta * 0.5)
	RenderingServer.global_shader_parameter_set("air", _air)
	var sea: Environment = (%Water as WorldEnvironment).environment
	var night := move_toward(_night, float(boat.night), delta * 1.8)
	_night = night
	sea.fog_density = lerpf(SEA_MURK, 0.006, _air)
	sea.fog_light_color = DARK_SEA.lerp(NIGHT_SEA, night).lerp(LAKE_SEA, _air)
	sea.background_color = sea.fog_light_color * 0.6
	sea.ambient_light_energy = lerpf(lerpf(0.012, 0.05, night), 1.5, _air)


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
		ocean.shuffle(randi())
	title.stop()
	hud.feed.visible = false
	hud.open("")
	_playing = true
	player.frozen = false
	inside.awake = true
	sit_down(true)
	hud.flash(Color.BLACK, 1.0)
	if fresh:
		hud.say(Map.data.intro)
		get_tree().create_timer(9.0).timeout.connect(func() -> void:
			if player.seated:
				hud.note("ui_stand_tip"))
	if at_sea() and not _marked:
		_ask_mark()
	hud.show_goal(goal_text())


func _pause(on: bool) -> void:
	get_tree().paused = on
	release()
	hud.open("Pause" if on else "")
	if not on:
		_set_mouse()


func _on_menu(action: String) -> void:
	match action:
		"new":
			title.stop()
			hud.feed.visible = false
			hud.open("")
			%Prologue.start(hud, sound)
		"continue": begin(false)
		"resume": _pause(false)
		"put_away": _put_away()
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
		rocks = ocean.luck, seen = _seen, shots = shots, warned = _warned, pin = [chart.pin.x, chart.pin.y] if _marked else [], boxes = archive.found, upgrades = archive.installed,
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
	ocean.shuffle(int(data.get("rocks", 0)))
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
	var pin: Array = data.get("pin", [])
	_marked = not pin.is_empty()
	if _marked:
		chart.set_pin(Vector2(pin[0], pin[1]), Map.place(Map.data.goals[goal].target).name if at_sea() else "")
	shots = data.shots
	_warned = data.get("warned", {})
	boat.transform = Transform3D(Basis(Vector3.UP, data.turn), Vector3(data.at[0], data.at[1], data.at[2]))
	if not data.has("rocks") and at_sea():
		_lift_from_rock()
	_safe = boat.transform
	return true


## Сохранение от альфы 5: дно с тех пор другое, лодка могла оказаться внутри горы.
func _lift_from_rock() -> void:
	for cave: Dictionary in ocean.pockets:
		if Vector2(cave.position.x - boat.position.x, cave.position.z - boat.position.z).length() < 90.0:
			boat.position = cave.position
			return
	boat.position = Map.on_floor({ x = boat.position.x, z = boat.position.z }, 16.0)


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
	player.frozen = true
	boat.set_physics_process(false)
	if boat.foe == "kryshka": # уже в пасти, темно
		hud.flash(Color.BLACK, 1.0)
	else:
		player.stand()
		if ending == "dead":
			sound.play("boom", 0.0)
			hud.flash(Color(0.25, 0.0, 0.0), 1.0)
			player.trauma = 1.0
	await get_tree().create_timer(1.6).timeout
	var words: Array = Map.data.endings[ending]
	var text: String = "\n\n".join(words.slice(1).map(func(key: String) -> String: return tr(key)))
	if ending == "dead":
		if boat.foe == "kryshka":
			text = tr("end_dead_kryshka") + "\n\n" + text
		elif boat.foe: # кто погубил и как от него спасаться
			var foe: Dictionary = Map.data.beasts[boat.foe]
			text = (tr("end_dead_by") % tr(foe.name)) + "\n" + tr(foe.get("tip", foe.note)) + "\n\n" + text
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
	if goal != _safe_goal:
		goal = _safe_goal
		_ask_mark()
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
	boat.strain = 0.0
	boat.foe = ""
	kryshka.forget()
	boat.anchored = false
	boat.lamp.visible = true
	boat.night = false
	finale.reset(_adrift_saved)
	boat.set_physics_process(true)
	player.frozen = false
	hud.open("")
	hud.show_goal(goal_text())
	sit_down(true)
