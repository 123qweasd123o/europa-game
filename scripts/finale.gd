class_name Finale
extends Node
## Акт IV: реактор-приманка у расщелины, гибель Брукса, Рубикон на батарее, озеро и сигнал.

signal lost_modules ## лодки больше нет, осталась рубка
signal signal_sent

const RUN := 45.0 ## секунд, чтобы добежать до рубки
const COLD := 45.0 ## столько экипаж живёт с пустой батареей
const UPLOAD := 17.0
const FALL := 13.0
const START_CHARGE := 15.0

var step := "" ## "", lever, run, jam, brooks, choice, farewell, fall, drift, melt, upload, done
var left := 0.0

var _game: Node
var _steps := {} ## шаги из data/finale.json по их id
var _reactor: Node3D
var _brooder: Beast
var _pit := Vector3.ZERO ## куда падает реактор: в расщелину за кормой
var _marks := {}


func setup(game: Node) -> void:
	_game = game
	for part: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/finale.json")):
		_steps[part.id] = part
	game.hud.talk_ended.connect(_on_talk_ended)


## Задание поверх обычного, пока идёт финал.
func task() -> String:
	match step:
		"lever": return tr("ui_goal_lever")
		"run": return tr("ui_goal_run") % ceili(left)
		"melt": return tr("ui_upload_melt")
		"upload": return tr("ui_goal_upload")
	return ""


## Можно ли садиться за пульт: пока сбрасываем реактор, лодкой не управляют.
func holds_boat() -> bool:
	return not step in ["", "lever", "drift"]


func arrive() -> void:
	if step == "":
		step = "lever"
		say("rift_arrive")


func pull_lever() -> void:
	step = "run"
	left = RUN
	_game.boat.cruise = false
	_game.boat.reactor = 3
	_game.sound.play("lever")
	say("overheat")


func launch_buoy() -> void:
	step = "melt"
	_game.sound.play("boom", 0.1)
	_game.boat.trauma = 0.7
	say("buoy")
	var boat: Boat = _game.boat
	boat.piloted = false
	boat.look_from(0)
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
	var roof := Map.ice_at(buoy.position.x, buoy.position.z)
	var way := create_tween().set_parallel()
	way.tween_property(buoy, "position:y", roof, 9.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	way.tween_property(buoy, "rotation:y", 40.0, 9.0)
	way.tween_property(boat, "look", Vector2(-0.1, 0.75), 6.0).set_trans(Tween.TRANS_SINE)


## Возврат к сохранению.
func reset(adrift: bool) -> void:
	step = "drift" if adrift else ""
	_game.hud.show_signal("", -1.0)
	left = COLD
	if is_instance_valid(_reactor):
		_reactor.queue_free()
	if adrift:
		_game.boat.lose_modules()
		_game.boat.battery = START_CHARGE
		_game.inside.lose_modules()
		_game.inside.close_hatch(true)
		for beast: Beast in get_tree().get_nodes_in_group("beasts"):
			if beast.id == "kochegar":
				beast.queue_free()


func say(id: String) -> void:
	if not _marks.has(id):
		_marks[id] = true
		_game.hud.say(_steps[id].lines, true)


func _process(delta: float) -> void:
	if step == "" or step == "done" or _game._over:
		return
	var boat: Boat = _game.boat
	left -= delta
	match step:
		"run":
			boat.trauma = maxf(boat.trauma, 0.25)
			_game.player.trauma = maxf(_game.player.trauma, lerpf(0.35, 0.1, left / RUN))
			if _game.inside.in_cabin() and not _game.hud.busy():
				step = "jam"
				say("jam")
			elif left <= 0.0:
				_game._finish("dead")
		"jam":
			_game.player.trauma = maxf(_game.player.trauma, 0.4)
			if not _game.hud.busy():
				step = "brooks"
				_game.inside.close_hatch()
				_game.sound.play("stone")
				_game.hud.say(_steps.brooks.lines.slice(0, -1), true)
		"brooks":
			_game.player.trauma = maxf(_game.player.trauma, 0.3)
			if not _game.hud.busy():
				_ask()
		"farewell":
			_game.player.trauma = maxf(_game.player.trauma, 0.3)
			if not _game.hud.busy():
				_drop()
		"fall":
			_sink(delta)
		"drift":
			_drift(delta)
		"melt":
			if not _game.hud.busy():
				step = "upload"
				left = UPLOAD
				say("signal")
		"upload":
			_upload()


## Последний разговор с Бруксом через люк. Ответить можно только жестом.
func _ask() -> void:
	step = "choice"
	var nodes := { ask = { text = _steps.brooks.lines[-1].text, answers = [] } }
	for option: Dictionary in _steps.brooks.choice.answers:
		nodes[option.gesture] = { text = option.reply.text }
		nodes.ask.answers.append({ gesture = option.gesture, to = option.gesture })
	_game.player.frozen = true
	_game.hud.start_talk({ who = "brooks", start = "ask", nodes = nodes })


func _on_talk_ended() -> void:
	if step == "choice":
		step = "farewell"
		say("brooks_answer")


## Замки сорваны: два модуля с реактором падают в расщелину, Брудер бросается за ними.
func _drop() -> void:
	step = "fall"
	left = FALL
	say("blast")
	var boat: Boat = _game.boat
	_game.hud.flash(Color(1.0, 0.7, 0.4), 1.0)
	_game.player.trauma = 1.0
	_game.sound.play("bite")
	_game.inside.lose_modules()
	boat.lose_modules()
	boat.battery = START_CHARGE
	var far := boat.position + boat.basis.z * 60.0
	_pit = Vector3(far.x, minf(Map.floor_at(far.x, far.z), boat.position.y - 14.0), far.z)
	_reactor = Node3D.new()
	_game.add_child(_reactor)
	var hot := OmniLight3D.new()
	hot.light_color = Color(1.0, 0.4, 0.12)
	hot.omni_range = 70.0
	hot.light_energy = 16.0
	_reactor.add_child(hot)
	for side: float in [-1.0, 1.0]: # отсвет на обшивке, иначе в темноте модулей не видно
		var rim := OmniLight3D.new()
		rim.light_color = Color(1.0, 0.55, 0.25)
		rim.omni_range = 26.0
		rim.light_energy = 9.0
		rim.position = Vector3(side * 9.0, 4.0, -8.0)
		_reactor.add_child(rim)
	var copy := boat.rear.duplicate() as Node3D
	copy.visible = true
	_reactor.add_child(copy)
	for mesh: MeshInstance3D in copy.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 1
	_reactor.global_transform = boat.global_transform
	_reactor.global_position += boat.basis.z * 13.0 # из кормовой камеры видно оба модуля
	boat.velocity = -boat.basis.z * 6.0
	boat.look_from(2)
	_game.hud.feed.visible = true # падение видно на главном экране
	for beast: Beast in get_tree().get_nodes_in_group("beasts"):
		if beast.id == "kochegar":
			_brooder = beast
			beast.position = _pit + boat.basis.z * 130.0 + Vector3.UP * 45.0 # выходит из темноты навстречу
			beast.chase_away(_pit + boat.basis.z * 25.0 + Vector3.UP * 20.0)
	_game.sound.play("roar", 0.02)
	lost_modules.emit()


func _sink(delta: float) -> void:
	if is_instance_valid(_reactor):
		_reactor.global_position = _reactor.global_position.move_toward(_pit, delta * (1.5 + (FALL - left) * 0.8))
		_reactor.rotate_x(delta * 0.25)
	if left > 0.0:
		return
	_game.hud.flash(Color(1.0, 0.85, 0.6), 1.0)
	_game.player.trauma = 1.0
	_game.boat.trauma = 1.0
	_game.sound.play("boom", 0.0)
	if is_instance_valid(_reactor):
		_reactor.queue_free()
	if is_instance_valid(_brooder):
		_brooder.queue_free()
	step = "drift"
	left = COLD
	_game.hud.feed.visible = false
	_game.boat.look_from(0)


func _drift(delta: float) -> void:
	var boat: Boat = _game.boat
	if not _game.hud.busy():
		say("silence")
	if boat.position.x > Map.GATE.x + 160.0:
		say("rubicon_mid")
	elif boat.position.x > Map.GATE.x - 25.0:
		say("gate")
	if boat.battery > 0.0 or boat.surfaced():
		left = COLD
	elif left <= 0.0:
		_game._finish("dead")


## Буй передаёт координаты и ящики. Батарея садится вместе с полосой.
func _upload() -> void:
	if _marks.has("sent"):
		if not _game.hud.busy():
			step = "done"
			_game.hud.show_signal("", -1.0)
			signal_sent.emit()
		return
	var share := clampf(1.0 - left / UPLOAD, 0.0, 0.99)
	_game.boat.battery = minf(_game.boat.battery, lerpf(8.0, 1.0, share))
	var text := tr("ui_upload_map")
	if share < 0.5:
		text = tr("ui_upload_boxes") % [_game.archive.found.size(), _game.archive.total()]
	if _game.hud.now == _steps.signal.lines[3].text:
		_marks.sent = true
		share = 1.0
		text = "SIGNAL RECEIVED.\nMARS RELAY CONFIRMED."
		_game.sound.play("found", 0.0)
		_game.boat.battery = 0.0
	_game.hud.show_signal(text, share)
