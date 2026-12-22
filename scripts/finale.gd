class_name Finale
extends Node
## Последний акт. Экипаж 19-й превратил свой реактор в бомбу, но запустить её не успел.
## Игрок даёт разряд, Брудер уходит на жар, взрыв открывает Рубикон, дальше только батарея.

const SPARK := 42.0 ## с какого расстояния разряд достаёт до лодки 19
const FUSE := 85.0 ## секунд от разряда до взрыва
const SAFE := 95.0 ## ближе этого взрыв убивает
const START_CHARGE := 15.0
const UPLOAD := 26.0

var step := "" ## "", lit, blast, drift, melt, upload, done
var left := 0.0

var _game: Node
var _steps := {} ## шаги из data/finale.json по их id
var _marks := {}
var _heat := OmniLight3D.new()
var _brooder: Beast
var _next_beat := 0.0


func setup(game: Node) -> void:
	_game = game
	for part: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/finale.json")):
		_steps[part.id] = part
	_heat.light_color = Color(1.0, 0.42, 0.14)
	_heat.omni_range = 120.0
	_heat.light_energy = 0.0
	add_child(_heat)
	_heat.position = _bomb()
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.id == "kochegar":
			_brooder = beast
	_glow(false)


func say(id: String) -> void:
	if not _marks.has(id):
		_marks[id] = true
		_game.hud.say(_steps[id].lines, true)


func light_bomb() -> void:
	step = "lit"
	left = FUSE
	_glow(true)
	_game.sound.play("boom", 0.2)
	say("bomb_lit")
	_brooder.chase_away(_bomb() + Vector3.UP * 14.0)


## Возврат к сохранению.
func reset(adrift: bool) -> void:
	step = "drift" if adrift else ""
	_marks.clear()
	_game.hud.show_signal("", -1.0)
	_heat.light_energy = 0.0
	_glow(false)
	if not adrift:
		if is_instance_valid(_brooder):
			_brooder.go_home()
		return
	_game.boat.lose_reactor()
	_game.boat.battery = START_CHARGE
	_remove_brooder()


func _process(delta: float) -> void:
	if not _game or _game._over:
		return
	var boat: Boat = _game.boat
	_beat(delta, boat)
	left -= delta
	match step:
		"lit":
			_heat.light_energy = lerpf(26.0, 6.0, left / FUSE) + sin(left * 9.0) * 2.0
			if left < FUSE - 14.0:
				say("brooder_comes")
			if left <= 0.0:
				_blast()
		"blast":
			_heat.light_energy = move_toward(_heat.light_energy, 0.0, delta * 26.0)
			if left <= 0.0:
				step = "drift"
				say("silence")
		"drift":
			if boat.position.x > Map.GATE.x + 160.0:
				say("rubicon_mid")
			elif boat.position.x > Map.GATE.x - 25.0:
				say("gate")
			if _game.goal_kind() == "buoy" and not _game.hud.busy():
				say("buoy")
		"melt":
			if left <= 0.0:
				step = "upload"
				left = UPLOAD
		"upload":
			_upload()


func _blast() -> void:
	var boat: Boat = _game.boat
	_game.sound.play("boom", 0.0)
	_game.hud.flash(Color(1.0, 0.75, 0.45), 1.0)
	_game.player.trauma = 1.0
	boat.trauma = 1.0
	if boat.position.distance_to(_bomb()) < SAFE:
		_game.finish("dead")
		return
	step = "blast"
	left = 9.0
	_heat.light_energy = 160.0
	_glow(false)
	_remove_brooder()
	boat.lose_reactor()
	boat.battery = START_CHARGE
	boat.velocity += (boat.position - _bomb()).normalized() * 6.0
	_game.inside.jolt(20.0, "blast")
	_game.keep_adrift()
	say("blast")


func _remove_brooder() -> void:
	if is_instance_valid(_brooder):
		_brooder.queue_free()


func _bomb() -> Vector3:
	return Map.on_floor(Map.place("boat19"), 3.0)


func _glow(on: bool) -> void:
	var wreck: Node3D = _game.ocean.wrecks.get("boat19")
	if wreck:
		var hot := wreck.find_child("glow", true, false) as Node3D
		if hot:
			hot.visible = on


## Сердце Брудера слышно издалека: один удар в десять секунд, на жаре чаще.
func _beat(delta: float, boat: Boat) -> void:
	_next_beat -= delta
	if _next_beat > 0.0 or not is_instance_valid(_brooder) or boat.position.x < 1750.0:
		return
	_next_beat = 3.0 if step == "lit" else 10.0
	_game.sound.play_at("heart", _brooder.global_position.distance_to(boat.position), 700.0)


## Буй уходит вверх по шахте, на экране видно его огонь.
func launch_buoy() -> void:
	step = "melt"
	left = 12.0
	var boat: Boat = _game.boat
	boat.drive = 0.0
	_game.sound.play("boom", 0.1)
	_game.player.trauma = 0.7
	say("signal")
	var buoy: Node3D = load("res://models/buoy.glb").instantiate()
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.5, 0.2)
	fire.light_energy = 8.0
	fire.omni_range = 40.0
	fire.position.y = -1.5
	buoy.add_child(fire)
	buoy.scale = Vector3.ONE * 2.0
	_game.add_child(buoy)
	buoy.global_position = boat.to_global(Vector3(3, -1, -26))
	boat.watch("BowView", true) # последний раз камера показывает живую картинку
	var roof := Map.roof_at(buoy.position.x, buoy.position.z)
	var way := create_tween().set_parallel()
	way.tween_property(buoy, "position:y", roof, 11.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	way.tween_property(buoy, "rotation:y", 40.0, 11.0)


## Буй передаёт координаты и ящики. Батарея садится вместе с полосой.
func _upload() -> void:
	var share := clampf(1.0 - left / UPLOAD, 0.0, 1.0)
	_game.boat.battery = minf(_game.boat.battery, lerpf(4.0, 1.0, share))
	if _game.hud.now in [_steps.signal.lines[4].text, _steps.signal.lines[5].text] or (share >= 1.0 and not _game.hud.busy()):
		_game.hud.show_signal("", -1.0) # дальше только голос с кассеты
		if not _game.hud.busy():
			step = "done"
			_game.finish("signal")
		return
	var text := tr("ui_upload_map")
	if share < 0.6:
		text = tr("ui_upload_boxes") % [_game.archive.found.size(), _game.archive.total()]
	_game.hud.show_signal(text, share)
