extends Node3D
## Ход игры: задания по порядку, реплики, камера, гибель и финалы.

const FUSE := 150.0 ## секунд от закладки заряда до взрыва

var goal := 0
var charge := "" ## nest или vent, когда заряд заложен
var fuse := 0.0

var _seated := false
var _over := ""
var _safe := Transform3D.IDENTITY ## последний тихий карман
var _safe_goal := 0
var _seen := {}
var _quiet := {} ## реплика -> когда её можно повторить
var _chat := 0

@onready var boat: Boat = %Boat
@onready var ocean: Node3D = %Ocean
@onready var inside: Interior = %Interior
@onready var player: Player = %Player
@onready var hud: Hud = %HUD
@onready var sound: Sound = %Sound


func _ready() -> void:
	var start := { x = Map.data.width * 0.045, z = Map.data.depth * 0.48 }
	boat.position = Map.on_floor(start, 10.0)
	boat.look_at(Map.on_floor(Map.data.wrecks[0], 10.0) * Vector3(1, 0, 1) + Vector3.UP * boat.position.y)
	_safe = boat.transform
	hud.feed.texture = boat.picture()
	hud.say(Map.data.intro)
	boat.noticed.connect(_on_noticed)
	boat.grabbed.connect(_on_grabbed)
	boat.damaged.connect(_on_damaged)
	boat.sunk.connect(func() -> void: _finish("dead"))


func _process(delta: float) -> void:
	if _over:
		if Input.is_action_just_pressed("use"):
			_restart()
		return
	var pocket: Dictionary = ocean.pocket_at(boat.position)
	boat.hidden = not pocket.is_empty()
	if boat.hidden:
		boat.hull = minf(boat.hull + delta * 4.0, 100.0)
		boat.battery = minf(boat.battery + delta * 2.0, 100.0)
	_check_places(pocket)
	_check_goal(pocket)
	if charge:
		fuse -= delta
		if fuse <= 0.0:
			_finish("dead")
			return
	if boat.battery < 20.0:
		_say_once("dark" if boat.battery == 0.0 else "cold", 60.0)
	_controls()
	_draw_gauges(pocket)


func _controls() -> void:
	var offer := "" if _seated else inside.offer()
	if Input.is_action_just_pressed("use"):
		if _seated:
			_sit(false)
		elif offer == "booth":
			_sit(true)
		elif offer == "lever":
			boat.reactor = (boat.reactor + 1) % 4
			sound.play("lever")
		elif offer:
			var person := inside.captain if offer == "captain" else inside.mechanic
			var lines: Array = Map.data.jokes if offer == "captain" else Map.data.grumble
			inside.talk(person)
			if not hud.busy():
				hud.say([lines[_chat % lines.size()]])
				_chat += 1
	elif _seated and Input.is_action_just_pressed("charge") and not charge:
		charge = _charge_spot()
		if charge:
			fuse = FUSE
			while Map.data.goals[goal].kind != "escape":
				goal += 1
	var steps := ["заглушен", "ступень 1", "ступень 2", "ступень 3"]
	match offer:
		"booth": hud.hint.text = "E  сесть за экран"
		"lever": hud.hint.text = "E  рычаг реактора: " + steps[boat.reactor]
		"captain", "mechanic": hud.hint.text = "E  поговорить"
		_:
			hud.hint.text = ""
			if _seated:
				hud.hint.text = "W S ход   A D поворот   Пробел C вверх и вниз   F фара   Q ток   E встать"
				if _charge_spot() and not charge:
					hud.hint.text = "G  заложить заряд под %s" % ("кладку" if _charge_spot() == "nest" else "вулкан")


func _sit(down: bool) -> void:
	_seated = down
	player.frozen = down
	boat.piloted = down
	hud.feed.visible = down
	if down and Map.data.goals[goal].kind == "booth":
		goal += 1


## Рядом с кладкой или жерлом можно заложить заряд, когда до них дошла история.
func _charge_spot() -> String:
	if Map.data.goals[goal].kind != "nest":
		return ""
	for id: String in ["nest", "vent"]:
		var spot: Dictionary = Map.data[id]
		if Vector2(boat.position.x - spot.x, boat.position.z - spot.z).length() < 28.0:
			return id
	return ""


func _check_places(pocket: Dictionary) -> void:
	for wreck: Dictionary in Map.data.wrecks + [Map.data.probe]:
		if _near(wreck, wreck.radius) and not _seen.has(wreck.name):
			_seen[wreck.name] = true
			hud.say(wreck.lines)
	if pocket.is_empty():
		return
	_safe = boat.transform
	_safe_goal = goal
	if not _seen.has(pocket.id):
		_seen[pocket.id] = true
		for place: Dictionary in Map.data.pockets:
			if place.id == pocket.id:
				hud.say(place.lines)


func _check_goal(pocket: Dictionary) -> void:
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


func _draw_gauges(pocket: Dictionary) -> void:
	hud.goal.text = Map.data.goals[goal].text
	if charge:
		hud.goal.text += "\nДо взрыва %d с" % ceili(fuse)
	hud.gauges.visible = _seated
	if not _seated:
		return
	var spot := _goal_spot()
	var course := ""
	if spot:
		var way := boat.to_local(Vector3(spot.x, boat.position.y, spot.z))
		var angle := roundi(rad_to_deg(atan2(way.x, -way.z)))
		var side := "прямо" if absi(angle) < 6 else ("вправо %d°" if angle > 0 else "влево %d°") % absi(angle)
		course = "Цель     %d м, %s\n" % [way.length(), side]
	hud.gauges.text = "%s\n%sСкорость %.1f м/с\nДо дна   %d м\nКорпус   %d%%\nБатарея  %d%%\nРеактор  %d\nТепло    %d м%s" % [
		pocket.get("name", Map.zone_at(boat.position.x).name), course, boat.velocity.length(),
		boat.position.y - Map.floor_at(boat.position.x, boat.position.z),
		ceili(boat.hull), ceili(boat.battery), boat.reactor, roundi(boat.heat_radius()),
		"\nНас не чуют" if boat.hidden else ""]
	(hud.feed.material as ShaderMaterial).set_shader_parameter("damage", 1.0 - boat.hull / 100.0)


func _on_noticed(beast: String) -> void:
	_say_once("brood" if beast == "kochegar" else "hunt", 25.0)


func _on_grabbed(beast: String) -> void:
	_say_once("sachok" if beast == "sachok" else "petlya", 15.0)


func _on_damaged(_amount: float, kind: String) -> void:
	if kind == "stone":
		_say_once("stone", 15.0)
	elif kind == "bite":
		_say_once("bite2" if boat.hull < 50.0 else "bite", 12.0)


func _say_once(id: String, pause: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now >= _quiet.get(id, 0.0):
		_quiet[id] = now + pause
		hud.say([Map.data.say[id]], true)


func _near(spot: Dictionary, distance: float) -> bool:
	return Vector2(boat.position.x - spot.x, boat.position.z - spot.z).length() < distance


func _finish(ending: String) -> void:
	_over = ending
	_sit(false)
	player.frozen = true
	boat.set_physics_process(false)
	hud.show_ending(Map.data.endings[ending], "E  вернуться в карман" if ending == "dead" else "E  начать сначала")


func _restart() -> void:
	if _over != "dead":
		get_tree().reload_current_scene()
		return
	_over = ""
	charge = ""
	goal = _safe_goal
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		beast.zap()
	boat.transform = _safe
	boat.velocity = Vector3.ZERO
	boat.hull = 100.0
	boat.battery = 80.0
	boat.reactor = 1
	boat.heat = 1.0
	boat.netted = false
	boat.set_physics_process(true)
	player.frozen = false
	hud.hide_ending()
