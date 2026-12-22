extends Node3D
## Ход игры: меню, задания по порядку, реплики, фото, гибель, финалы и сохранение.

const SAVE := "user://save.json"
const SHOTS := "user://photos/"
const FUSE := 150.0 ## секунд от закладки заряда до взрыва
const SHOT_RANGE := 75.0 ## с какого расстояния снимок засчитывается
const ORDER_TIME := 2.5 ## через сколько Савва выполняет приказ по реактору

var goal := 0
var charge := "" ## nest или vent, когда заряд заложен
var fuse := 0.0
var shots := {} ## животное -> файл снимка

var _playing := false ## false, пока открыто главное меню
var _seated := false
var _over := ""
var _safe := Transform3D.IDENTITY ## последний тихий карман
var _safe_goal := 0
var _seen := {} ## где уже были: имена обломков и буквы карманов
var _heard := {} ## сколько записей уже прослушано в каждом месте
var _records: Array
var _talks := Talks.new()
var _quiet := {} ## реплика -> когда её можно повторить
var _chat := 0
var _order := -1
var _order_wait := 0.0
var _back := "" ## куда вернуться из настроек и альбома
var _was_hidden := false

@onready var boat: Boat = %Boat
@onready var ocean: Node3D = %Ocean
@onready var inside: Interior = %Interior
@onready var player: Player = %Player
@onready var hud: Hud = %HUD
@onready var sound: Sound = %Sound


func _ready() -> void:
	_records = JSON.parse_string(FileAccess.get_file_as_string("res://data/records.json"))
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
		hud.say([{ who = "м", text = "Пробоина, %s! Бросай всё, заделывай!" % place }], true))
	inside.patched.connect(func() -> void:
		sound.play("lever")
		hud.say([{ who = "м", text = "Держит. Пока держит." }]))
	_place_start()
	_title()


func _process(delta: float) -> void:
	_draw_screen(delta)
	if not _playing or _over:
		return
	var pocket: Dictionary = ocean.pocket_at(boat.position)
	boat.hidden = not pocket.is_empty()
	if boat.hidden:
		boat.hull = minf(boat.hull + delta * 4.0, 100.0)
		boat.battery = minf(boat.battery + delta * 2.0, 100.0)
	_check_places(pocket)
	_check_goal(pocket)
	if _over:
		return
	if charge:
		fuse -= delta
		if fuse <= 0.0:
			_finish("dead")
			return
	if boat.battery < 20.0:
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
	elif event is InputEventMouseButton and event.pressed and _playing and not hud.talking():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not _seated or hud.talking():
		return
	if event.is_action_pressed("photo"):
		take_photo()
	elif event.is_action_pressed("reactor_up"):
		_tell_savva(1)
	elif event.is_action_pressed("reactor_down"):
		_tell_savva(-1)
	elif event.is_action_pressed("charge") and not charge and _charge_spot():
		charge = _charge_spot()
		fuse = FUSE
		while Map.data.goals[goal].kind != "escape":
			goal += 1
		sound.play("lever")


# --- меню и сохранение ---

func _title() -> void:
	_playing = false
	player.frozen = true
	hud.feed.visible = true
	hud.show_title(FileAccess.file_exists(SAVE))


func begin(fresh: bool) -> void:
	if fresh:
		DirAccess.remove_absolute(SAVE)
	else:
		_load()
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
		"back": hud.open(_back)
		"title":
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
	}))


func _load() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if not data is Dictionary:
		return
	goal = int(data.goal)
	_safe_goal = goal
	_seen = data.seen
	_heard = data.heard
	_talks.seen = data.talks
	shots = data.shots
	boat.transform = Transform3D(Basis(Vector3.UP, data.turn), Vector3(data.at[0], data.at[1], data.at[2]))
	_safe = boat.transform


func _place_start() -> void:
	var start := { x = Map.data.width * 0.045, z = Map.data.depth * 0.48 }
	boat.position = Map.on_floor(start, 12.0)
	var to: Dictionary = Map.data.wrecks[0]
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
			"booth": _sit(true)
			"lever":
				boat.reactor = (boat.reactor + 1) % 4
				sound.play("lever")
			"captain", "mechanic": _talk(offer)
			"" when _seated: _sit(false)
	var steps := ["заглушен", "ступень 1", "ступень 2", "ступень 3"]
	match offer:
		"leak": hud.hint.text = "Держи E, чтобы заделать пробоину"
		"booth": hud.hint.text = "E  сесть за экран"
		"lever": hud.hint.text = "E  рычаг реактора: " + steps[boat.reactor]
		"captain", "mechanic":
			var fresh := not _talks.next(_who(offer), goal, _seen).is_empty()
			hud.hint.text = "E  поговорить" + ("  (есть новое)" if fresh else "")
		_:
			hud.hint.text = ""
	if not _seated:
		return
	if charge == "" and _charge_spot():
		hud.hint.text = "G  заложить заряд под %s" % ("кладку" if _charge_spot() == "nest" else "вулкан")
	else:
		hud.hint.text = "WASD ход   Пробел C вверх вниз   Shift рывок   T круиз   ЛКМ снимок   ПКМ импульс\nQ ток   F фара   R V реактор   E встать"


func _sit(down: bool) -> void:
	if down == _seated:
		return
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


func _tell_savva(step: int) -> void:
	var now := _order if _order >= 0 else boat.reactor
	var want := clampi(now + step, 0, 3)
	if want == now:
		return
	_order = want
	_order_wait = ORDER_TIME
	hud.note("Савва переводит реактор: %d" % want)


func _who(offer: String) -> String:
	return "к" if offer == "captain" else "м"


func _talk(offer: String) -> void:
	var talk := _talks.next(_who(offer), goal, _seen)
	inside.talk(inside.captain if offer == "captain" else inside.mechanic)
	if talk.is_empty():
		if not hud.busy():
			var lines: Array = Map.data.jokes if offer == "captain" else Map.data.grumble
			hud.say([lines[_chat % lines.size()]])
			_chat += 1
		return
	_talks.seen[talk.id] = true
	player.face(inside.captain if offer == "captain" else inside.mechanic)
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
		hud.note("В кадре никого")
		return
	var title: String = Map.data.beasts[best.id].name
	if shots.has(best.id):
		hud.note(title + ": уже снято")
		return
	DirAccess.make_dir_recursive_absolute(SHOTS)
	var file := SHOTS + best.id + ".jpg"
	if DisplayServer.get_name() != "headless":
		boat.picture().get_image().save_jpg(file)
	shots[best.id] = file
	sound.play("found", 0.0)
	hud.note("Доказательство: %s, %d из %d" % [title, shots.size(), Map.data.beasts.size()])
	_say_once("photo", 90.0)


# --- места и задания ---

## Рядом с кладкой или жерлом можно заложить заряд, когда до них дошла история.
func _charge_spot() -> String:
	if Map.data.goals[goal].kind != "nest":
		return ""
	for id: String in ["nest", "vent"]:
		if _near(Map.data[id], 28.0):
			return id
	return ""


func _check_places(pocket: Dictionary) -> void:
	for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
		if not _near(wreck, wreck.radius):
			continue
		if not _seen.has(wreck.name):
			_seen[wreck.name] = true
			hud.say(wreck.lines)
			hud.note(wreck.name)
		_play_record(wreck.name)
	if pocket.is_empty():
		_was_hidden = false
		return
	_safe = boat.transform
	if not _seen.has(pocket.id):
		_seen[pocket.id] = true
		for place: Dictionary in Map.data.pockets:
			if place.id == pocket.id:
				hud.say(place.lines)
	_play_record(pocket.id)


## Записи погибших: по одной, пока лодка стоит рядом и никто не говорит.
func _play_record(place: String) -> void:
	if hud.busy() or not _once_in("record", 4.0):
		return
	for record: Dictionary in _records:
		if record.place != place:
			continue
		var at: int = _heard.get(place, 0)
		if at < record.lines.size():
			hud.say([{ who = record.who, name = record.name, text = "«%s»" % record.lines[at] }])
			_heard[place] = at + 1
			return


func _check_goal(pocket: Dictionary) -> void:
	var before := goal
	var task: Dictionary = Map.data.goals[goal]
	match task.kind:
		"wreck", "probe":
			if _seen.has(task.target):
				goal += 1
		"pocket":
			if pocket.get("id") == task.target:
				goal += 1
		"escape":
			if pocket.get("id") == task.target:
				_finish(charge)
				return
	if goal != before:
		sound.play("found", 0.0)
		if Map.data.goals[goal].kind == "nest" and not _talks.next("м", goal, _seen).is_empty():
			hud.note("Перед закладкой поговори с капитаном и Саввой")
	if not pocket.is_empty() and (goal != _safe_goal or not _was_hidden) and not charge:
		_safe_goal = goal
		_was_hidden = true
		save()


func _goal_spot() -> Dictionary:
	var task: Dictionary = Map.data.goals[goal]
	match task.kind:
		"wreck", "probe":
			for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
				if wreck.name == task.target:
					return wreck
		"pocket", "escape":
			for place: Dictionary in Map.data.pockets:
				if place.id == task.target:
					return place
		"nest":
			return Map.data.nest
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
	hud.goal.text = Map.data.goals[goal].text
	if charge:
		hud.goal.text += "\nДо взрыва %d с" % ceili(fuse)
	var broken := inside.leak_places()
	if broken:
		hud.goal.text += "\nПробоина: " + broken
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
		var side := "прямо" if absi(angle) < 6 else ("вправо %d°" if angle > 0 else "влево %d°") % absi(angle)
		course = "Цель     %d м, %s\n" % [way.length(), side]
	var state := "\nНас не чуют" if boat.hidden else ""
	if boat.cruise:
		state += "\nКруиз"
	if boat.netted:
		state += "\nДержат! Q ток"
	hud.gauges.text = "Камера: %s\n%s\n%sСкорость %.1f м/с\nДо дна   %d м\nДо льда  %d м\nКорпус   %d%%\nБатарея  %d%%\nРеактор  %d\nТепло    %d м%s" % [
		Boat.EYES[boat.eye].name, pocket.get("name", Map.zone_at(boat.position.x).name), course, boat.get_real_velocity().length(),
		boat.position.y - Map.floor_at(boat.position.x, boat.position.z),
		Map.ice_at(boat.position.x, boat.position.z) - boat.position.y,
		ceili(boat.hull), ceili(boat.battery), boat.reactor, roundi(boat.heat_radius()), state]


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
	_sit(false)
	player.frozen = true
	boat.set_physics_process(false)
	sound.play("boom", 0.0)
	hud.flash(Color.WHITE if ending != "dead" else Color(0.4, 0.0, 0.0), 1.0)
	player.trauma = 1.0
	await get_tree().create_timer(1.4).timeout
	var proof := "Снимков собрано: %d из %d." % [shots.size(), Map.data.beasts.size()]
	if ending != "dead":
		DirAccess.remove_absolute(SAVE)
		proof += " " + ("Этого хватит, чтобы наверху поверили." if shots.size() >= 9 else "Маловато, чтобы наверху поверили.")
	hud.show_ending(Map.data.endings[ending], proof, "Вернуться в последний карман" if ending == "dead" else "В главное меню")


func _after_ending() -> void:
	if _over != "dead":
		get_tree().reload_current_scene()
		return
	_over = ""
	charge = ""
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
	boat.set_physics_process(true)
	player.frozen = false
	hud.open("")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
