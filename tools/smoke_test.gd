extends SceneTree
## Быстрая проверка, что игра проходится: ходит по лодке, садится за экран,
## доплывает до лодки 12, чинит пробоину, говорит с Саввой, снимает животное,
## проверяет ток, сохранение, гибель и оба финала. Стирает сохранение игры!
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
		for ending: String in ["nest", "vent"]:
			await _start()
			await _play_through(ending)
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
	_check("у камеры загорается экран", game.inside.booths[0].get_node("Screen").visible)
	await _tap("use")
	_check("игрок сел за экран", boat.piloted and game.goal == 1)

	var lost: float = boat.hull
	await _drive(map.data.wrecks[0], 20.0, 90.0)
	_check("лодка сама доплыла до лодки 12", game.goal == 2)
	print("    корпус %d%% -> %d%%, батарея %d%%" % [lost, boat.hull, boat.battery])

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
	_check("Савва разговаривает", game.hud.talking())
	for i in 40:
		if not game.hud.talking():
			break
		await _tap("answer_1")
		await _tap("use")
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


## Переносит лодку по всем местам сюжета и закладывает заряд.
func _play_through(ending: String) -> void:
	game._sit(true)
	for i in map.data.goals.size():
		if game._over:
			break
		var task: Dictionary = map.data.goals[game.goal]
		if task.kind == "nest":
			game.boat.reactor = 0
			game.boat.heat = 0.0
			game.boat.position = map.on_floor(map.data[ending], 14.0)
			await _wait(0.2)
			await _tap("charge")
			_check("заряд заложен: " + ending, game.charge == ending)
		else:
			var height := 12.0 if task.kind in ["pocket", "escape"] else 20.0
			game.boat.position = map.on_floor(game._goal_spot(), height)
			await _wait(0.3)
	_check("финал: " + map.data.endings[ending][0], game._over == ending)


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


func _drive(spot: Dictionary, height: float, limit: float) -> void:
	var goal: int = game.goal
	for i in int(limit * 60):
		if game.goal != goal:
			break
		var boat: Node3D = game.boat
		var way := boat.to_local(Vector3(spot.x, boat.position.y, spot.z))
		_hold("left", way.x < -2.0)
		_hold("right", way.x > 2.0)
		_hold("up", boat.position.y - map.floor_at(boat.position.x, boat.position.z) < height)
		_hold("forward", true)
		await physics_frame
	for key in ["left", "right", "up", "forward"]:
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
