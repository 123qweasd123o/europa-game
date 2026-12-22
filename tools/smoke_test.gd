extends SceneTree
## Быстрая проверка, что игра проходится. Стирает сохранение игры!
## walk: ходит по лодке, садится за пульт, доплывает до лодки 19, достаёт ящик манипулятором,
##       чинит пробоину, говорит с Бруксом, проверяет ток, приманку, снимок, гибель и сохранение.
## story: проходит все задания подряд до сигнала на Марс, лодку переносит по местам сам.
## godot --headless --fixed-fps 60 -s res://tools/smoke_test.gd
## Можно запустить одну часть, добавив в конце:  -- walk  или  -- story

var game: Node
var map: Node
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	map = root.get_node("Map")
	var part := OS.get_cmdline_user_args()
	if part.is_empty() or "walk" in part:
		await _test_walk()
	if part.is_empty() or "story" in part:
		await _start()
		await _play_through()
	print("ИТОГ: ", "всё работает" if failed == 0 else "не прошло проверок: %d" % failed)
	quit(failed)


func _test_walk() -> void:
	await _start()
	var boat: Node3D = game.boat

	await _walk(Vector2(0, 5.2))
	_check("игрок проходит через все отсеки", game.player.position.z > 4.8)
	await _tap("use")
	_check("рычаг переключает реактор", boat.reactor == 2)
	await _walk(Vector2(0.1, 0.2))
	await _walk(Vector2(0, -6.1))
	await _walk(Vector2(-0.4, -6.1))
	_check("у пульта горит экран", game.inside.pilot.get_node("Screen").visible)
	await _tap("use")
	_check("игрок сел за пульт", boat.piloted and game.goal == 1)

	await _drive(map.place("boat19"), 20.0, 90.0)
	_check("лодка сама доплыла до лодки 19", game.goal == 2)
	await _drive(map.place("boat19").box, 9.0, 12.0, 26.0)
	await _grab()
	_check("манипулятор достал чёрный ящик", game.archive.found.has("boat19") and game.goal == 3)

	game.inside.open_leak()
	game._sit(false)
	var hole: Vector3 = game.inside._leaks.values()[0].position
	await _walk(Vector2(0, hole.z))
	Input.action_press("use")
	await _wait(3.0)
	Input.action_release("use")
	_check("пробоина заделывается", game.inside._leaks.is_empty())

	await _walk(Vector2(0.3, 6.9))
	await _tap("use")
	_check("Брукс разговаривает", game.hud.talking())
	await _answer_all()
	_check("разговор заканчивается", not game.hud.talking() and not game.player.frozen)
	await _walk(Vector2(0, 5.0))
	game._sit(true)

	var petlya: Node3D
	for beast: Node3D in get_nodes_in_group("beasts"):
		if beast.id == "petlya":
			petlya = beast
			break
	boat.position = petlya.position + Vector3(0, 0, 20)
	boat.battery = 100.0
	await _wait(12.0)
	_check("петля чует тепло и присасывается", petlya.stuck)
	await _tap("shock")
	_check("ток сбрасывает петлю", not petlya.stuck)
	boat.reactor = 1
	boat.lures = 1
	petlya._rest = 0.0
	await _tap("lure")
	await _wait(3.0)
	_check("приманка уводит петлю", petlya._warmest_lure() != null and not petlya.hunting() and boat.lures == 0)
	boat.position = petlya.position + Vector3(0, 1, 35)
	await _wait(0.3)
	boat.look_at(petlya.position)
	boat.look_from(0)
	await _wait(0.05)
	await _tap("photo")
	_check("снимок засчитан", not game.shots.is_empty())
	boat.position = map.on_floor(map.data.pockets[0], 12.0)
	await _wait(0.5)
	_check("в кармане игра сохраняется", FileAccess.file_exists("user://save.json"))

	boat.hurt(1000.0, "bite")
	await _wait(0.2)
	_check("гибель показывает финал", game._over == "dead")
	await _wait(2.0)
	game.hud.picked.emit("ending")
	await _wait(0.2)
	_check("после гибели игра продолжается", game._over == "" and boat.hull > 90.0)


## Проходит все задания. Ящики берёт настоящим манипулятором, финал играет без пропусков.
func _play_through() -> void:
	game._sit(true)
	var boat: Node3D = game.boat
	while map.data.goals[game.goal].kind != "rift":
		var before: int = game.goal
		var task: Dictionary = map.data.goals[before]
		boat.reactor = 0
		boat.heat = 0.0
		boat.hull = 100.0
		match task.kind:
			"box":
				var place: Dictionary = map.place(task.target)
				var out := (Vector2(place.box.x, place.box.z) - Vector2(place.x, place.z)).normalized() * 17.0
				boat.position = map.on_floor({ x = place.box.x + out.x, z = place.box.z + out.y }, 8.0)
				await _wait(0.1)
				await _grab()
			"talk":
				game._sit(false)
				game._talk(game._talks.find(task.target).who)
				await _answer_all()
				game._sit(true)
			_:
				boat.position = map.on_floor(game._goal_spot(), 12.0 if task.kind == "pocket" else 20.0)
		await _wait(0.3)
		if game.goal == before:
			break
	_check("пройдены акты I-III, осталась расщелина", map.data.goals[game.goal].kind == "rift")
	_check("данных хватило на приманку, гидрофон и карты", game.archive.installed.has("decoy")
		and game.archive.count("bio") >= 2 and game.archive.installed.has("route"))
	boat.position = map.on_floor(map.data.rift, 14.0)
	await _wait(0.5)
	_check("у расщелины просят разогнать реактор", game.finale.step == "lever")
	game._sit(false)
	await _walk(Vector2(0, 5.2))
	await _tap("use")
	_check("реактор пошёл вразнос", game.finale.step == "run")
	await _walk(Vector2(0.1, 0.2))
	await _walk(Vector2(0, -5.0))
	for i in 90:
		await _wait(1.0)
		if game.hud.talking():
			await _answer_all()
		if game.finale.step == "drift":
			break
	_check("осталась одна рубка, Брудер ушёл", boat.adrift and get_nodes_in_group("beasts").all(func(b: Node3D) -> bool: return b.id != "kochegar"))
	_check("после отстрела игра сохранена", FileAccess.file_exists("user://save.json"))
	game._sit(true)
	boat.lamp.visible = false
	boat.look_from(0)
	for i in 60 * 260:
		if game._over or map.data.goals[game.goal].kind == "buoy":
			break
		var spot: Dictionary = game._goal_spot()
		_steer(spot, 9.0 if boat.position.x < 2715 else 60.0)
		await physics_frame
	_release()
	print("    батарея в озере %d%%, место %s" % [boat.battery, boat.position.round()])
	_check("рубка всплыла в Кармане", map.data.goals[game.goal].kind == "buoy")
	await _tap("grip")
	for i in 70:
		await _wait(1.0)
		if game._over:
			break
	_check("Марс принял сигнал", game._over == "signal")


## Ведёт клешню к ящику, режет крышки и поднимает его.
func _grab() -> void:
	await _tap("grip")
	var arm: Node3D = game.arm
	if not arm.working:
		return
	for i in 60 * 45:
		if not arm.working:
			break
		var eye: Vector3 = game.boat.camera.global_position
		if arm.target and is_instance_valid(arm.target):
			var way: Vector3 = arm.target.global_position + Vector3.UP * 0.4 - eye
			var local: Vector3 = game.boat.basis.inverse() * way
			game.boat.look = Vector2(atan2(-local.x, -local.z), atan2(local.y, Vector2(local.x, local.z).length()) + deg_to_rad(4.0))
			_hold("forward", arm._reach < way.length() - 0.2)
			_hold("back", arm._reach > way.length() + 0.2)
			_hold("photo", arm.gap_to_box() < 1.6)
		await physics_frame
	_release()
	await _wait(0.2)


func _answer_all() -> void:
	for i in 60:
		if not game.hud.talking():
			break
		await _tap("answer_1")
		await _tap("use")


func _start() -> void:
	if game:
		game.free()
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _wait(0.3)
	game.begin(true)
	await _wait(0.3)


func _walk(to: Vector2) -> void:
	for i in 900:
		var way := to - Vector2(game.player.position.x, game.player.position.z)
		if way.length() < 0.15:
			break
		game.player.rotation.y = atan2(-way.x, -way.y)
		Input.action_press("forward")
		await physics_frame
	Input.action_release("forward")
	await _wait(0.2)


func _drive(spot: Dictionary, height: float, limit: float, near := 0.0) -> void:
	var goal: int = game.goal
	for i in int(limit * 60):
		if game.goal != goal or Vector2(game.boat.position.x - spot.x, game.boat.position.z - spot.z).length() < near:
			break
		_steer(spot, height)
		await physics_frame
	_release()


func _steer(spot: Dictionary, height: float) -> void:
	var boat: Node3D = game.boat
	var way := boat.to_local(Vector3(spot.x, boat.position.y, spot.z))
	_hold("left", way.x < -2.0)
	_hold("right", way.x > 2.0)
	_hold("up", boat.position.y - map.floor_at(boat.position.x, boat.position.z) < height)
	_hold("forward", true)


func _release() -> void:
	for key in ["left", "right", "up", "forward", "back", "photo"]:
		_hold(key, false)


func _hold(action: String, down: bool) -> void:
	if down:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _tap(action: String) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = down
		Input.parse_input_event(event)
		await _wait(0.1)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(what: String, good: bool) -> void:
	print("  да   " if good else "  НЕТ  ", what)
	if not good:
		failed += 1
