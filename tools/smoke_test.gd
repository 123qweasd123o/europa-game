extends SceneTree
## Быстрая проверка, что игра проходится. Стирает сохранение игры!
## Нажимает настоящие кнопки в лодке, как это делает игрок мышкой.
## intro: смотрит заставку новой игры целиком, потом ещё раз и пропускает её щелчком.
## walk: садится в кресло и встаёт, проверяет экран, радар и отметку на карте, бродит по лодке
##       и ищет, где можно застрять, плывёт к лодке 18, достаёт ящик и ставит его в стойку, чинит течь.
## danger: ловит петлю, сбрасывает её разрядом, уводит приманкой, гибнет и возвращается.
## story: проходит все задания подряд до сигнала на Марс, лодку по местам переносит сам.
## godot --headless --fixed-fps 60 -s res://tools/smoke_test.gd
## Можно запустить одну часть, добавив в конце:  -- walk,  -- danger,  -- story  или  -- end (только финал),
## -- lake (Рубикон и озеро), -- goals:13-26 (кусок сюжета)

var game: Node
var map: Node
var failed := 0
var _climb := 0.0 ## упёрлись в склон: сколько метров ещё подняться или опуститься


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	map = root.get_node("Map")
	root.size = Vector2i(1280, 720)
	var part := OS.get_cmdline_user_args()
	if part.is_empty() or "intro" in part:
		await _test_intro()
	if part.is_empty() or "walk" in part:
		await _test_walk()
	if part.is_empty() or "danger" in part:
		await _test_danger()
	if part.is_empty() or "story" in part:
		await _start()
		await _play_through()
	if "lake" in part:
		await _start()
		game.finale.reset(true)
		game.keep_adrift()
		game.boat.position = map.on_floor({ x = 2200, z = 520 }, 16.0)
		await _play_drift()
	for piece in part: # кусок сюжета, например goals:13-26
		if piece.begins_with("goals:"):
			var ends := piece.trim_prefix("goals:").split("-")
			await _start()
			_skip_to(int(ends[0]))
			await _play_through(int(ends[1]))
	if "end" in part:
		await _start()
		game.goal = map.data.goals.find_custom(func(task: Dictionary) -> bool: return task.kind == "bomb")
		await _play_end()
	print("ИТОГ: ", "всё работает" if failed == 0 else "не прошло проверок: %d" % failed)
	quit(failed)


func _test_intro() -> void:
	for skip in [false, true]:
		game = load("res://scenes/main.tscn").instantiate()
		root.add_child(game)
		await _wait(0.3)
		game._on_menu("new")
		await _wait(3.0)
		_check("заставка идёт, игра ещё не началась", not game._playing)
		if skip:
			await _click()
		else:
			await _wait(92.0)
		await _wait(0.5)
		_check("после заставки игрок сидит у пульта", game._playing and game.player.seated and game.player.eyes.current)
		_check("заставка за собой убрала", game.get_node("%Prologue").get_children().all(func(n: Node) -> bool: return n.is_queued_for_deletion()))
		game.free()
	game = null


func _test_walk() -> void:
	await _start(true, false)
	var boat: Node3D = game.boat
	_check("игра начинается в кресле", game.player.seated)
	game._process(0.0)
	await _wait(0.2)
	_check("экран перед лицом живой", game.inside.finder.is_visible_in_tree() and boat.picture() != null)
	var beam: float = game.inside.echo.beam
	await _wait(1.0)
	_check("радар крутится сам", game.inside.echo.beam != beam)
	await _test_chart()
	await _leave_seat()
	_check("правая кнопка поднимает из кресла", not game.player.seated)
	_check("застрять негде: из каждой точки пола можно выйти", _try_to_get_stuck())
	await _walk(Vector2(0, 2.3))
	_check("игрок дошёл до кормы", game.player.position.z > 2.1)
	await _press("lever_power")
	_check("рычаг меняет мощность", boat.reactor == 2)
	await _walk(Vector2(0, -3.1))
	_check("игрок прошёл через люк к пульту", game.player.position.z < -2.9)

	await _press("note_1")
	_check("лист открывается и ходить нельзя", game.hud.reading() and game.player.frozen)
	await _click()
	_check("лист убирается", not game.hud.reading() and not game.player.frozen)
	_check("тетради ещё нет, она в ящике лодки 18", not game.inside.part("book").visible)
	await _press("btn_night")
	_check("ночное зрение включается вместо фары", boat.night and not boat.lamp.visible)
	var charge: float = boat.battery
	var gain: float = boat.CHARGE[boat.reactor]
	await _wait(1.0)
	_check("ночное зрение тратит заряд", boat.battery < charge + gain - boat.NIGHT_COST * 0.6)
	await _press("btn_lamp")
	_check("фара гасит ночное зрение", boat.lamp.visible and not boat.night)
	await _press("btn_camera")
	_check("кнопка приближает картинку", boat.zoomed)
	await _press("btn_camera")
	await _press("btn_lamp")
	_check("фара гаснет", not boat.lamp.visible)
	await _press("btn_lamp")
	game.inside.fused = false
	await _wait(0.1)
	_check("без предохранителя пульт мёртв", game.offer("btn_fwd") == "" and game.offer("fuse") != "")
	await _press("fuse")
	_check("предохранитель вставлен", game.inside.fused)

	var high := boat.position.y
	await _lever(1.0, 3.0)
	_check("рычаг поднимает лодку", boat.position.y > high + 2.0)
	await _press("btn_fwd")
	_check("кнопка хода остаётся нажатой", boat.drive == 1.0)
	await _drive(map.place("boat18").box, 9.0, 130.0, 26.0)
	_check("лодка доплыла до лодки 18", game.goal == 1)
	await _press("btn_fwd")
	_check("второе нажатие останавливает", boat.drive == 0.0)
	await _grab(true)
	_check("рука уложила ящик в шлюз", game.inside.tray == "boat18")
	await _press("tray_door")
	await _wait(2.6)
	_check("ящик в руках", game.inside.carrying == "boat18")
	await _press("slot_17")
	_check("в чужое гнездо ящик не встаёт", game.inside.carrying == "boat18")
	await _press("slot_18")
	await _wait(0.2)
	_check("ящик в своём гнезде", game.archive.found.has("boat18") and game.goal == 2)
	await _press("tape_player")
	_check("кассета играет", game.hud.busy())
	await _press("book")
	var book: Control = game.hud.get_node("%Book")
	var page: String = book._title.text
	await _wait(0.5)
	book.flip(1)
	_check("тетрадь открывается и листается", game.hud.reading() and book._title.text != page)
	await _click()
	game.press("chart")
	game.release()
	_check("на карте 19-го экипажа точные места", game.chart.guesses.all(func(guess: Dictionary) -> bool:
		return guess.exact or guess.id in game.chart.UNKNOWN))
	await _click()
	_check("в новом месте прозвучала его музыка", game.get_node("%Dread")._song == "m_pole")

	game.inside.open_leak()
	var hole: String = "leak_%d" % game.inside._leaks.keys()[0]
	await _press(hole, 3.4)
	_check("течь заделана", game.inside.leaking() == 0)


func _test_danger() -> void:
	await _start()
	var boat: Node3D = game.boat
	var petlya: Node3D
	for beast: Node3D in get_nodes_in_group("beasts"):
		if beast.id == "petlya":
			petlya = beast
			break
	boat.position = petlya.position + Vector3(0, 0, 14)
	boat.battery = 100.0
	await _wait(14.0)
	_check("петля чует тепло и присасывается", petlya.stuck)
	_check("о петле предупредили", game._warned.has("petlya"))
	await _press("btn_shock")
	_check("разряд сбрасывает петлю", not petlya.stuck)
	await _wait(8.0)
	_check("после разряда петля уплывает и не возвращается", not petlya.stuck and not petlya.hunting() and petlya.position.distance_to(boat.position) > 20.0)
	boat.position = petlya.position + Vector3(0, 0, 25)
	game.archive.installed.decoy = true
	boat.reactor = 1
	boat.lures = 1
	petlya._rest = 0.0
	await _press("btn_decoy")
	await _wait(2.0)
	_check("приманка уводит петлю", petlya._warmest_lure() != null and not petlya.hunting() and boat.lures == 0)
	boat.position = petlya.position + Vector3(0, 1, 32)
	await _wait(0.3)
	boat.look_at(petlya.position)
	game.sit_down(true)
	await _wait(3.0)
	_check("животное само попало в запись", not game.shots.is_empty())
	await _leave_seat()

	await _test_light()

	await _test_heights()
	await _test_fuse()
	boat.position = map.on_floor(map.data.pockets[0], 12.0)
	await _wait(0.5)
	_check("в тихом месте игра сохраняется", FileAccess.file_exists("user://save.json"))
	boat.hurt(1000.0, "bite")
	await _wait(0.2)
	_check("гибель показывает финал", game._over == "dead")
	await _wait(2.0)
	game.hud.picked.emit("ending")
	await _wait(0.2)
	_check("после гибели игра продолжается", game._over == "" and boat.hull > 90.0)
	game.archive.found.boat18 = true
	game.inside.fill_tray("boat17")
	game._tape = 18
	game._keep()
	var luck: int = game.ocean.luck
	await _start(false)
	_check("скалы после загрузки на тех же местах", luck != 0 and game.ocean.luck == luck)
	_check("сохранение загружается: ящик в стойке, второй ждёт в шлюзе", game.archive.found.has("boat18")
		and game.inside.part("slot_18").has_node("box") and game.offer("tray_door") != "" and game.offer("tape_player") != "")


## Выше скал сначала предупреждение, потом тень, потом нападение. Внизу она отстаёт.
func _test_heights() -> void:
	var boat: Node3D = game.boat
	var spot: Vector2 = map.route[600]
	var low: float = map.limit_at(spot.x, spot.y) - 6.0
	boat.reactor = 1
	boat.velocity = Vector3.ZERO
	boat.position = Vector3(spot.x, low, spot.y)
	await _wait(1.0)
	_check("между скал нас не видно", boat.above < 0.0 and game.kryshka.seen == 0.0)
	boat.position.y = low + 14.0
	await _wait(1.0)
	_check("выше скал предупреждают", game.kryshka._said == 1 and boat.hull > 0.0)
	boat.position.y = low
	await _wait(3.0)
	_check("ушли вниз, и она забыла", game.kryshka.seen == 0.0 and not game.kryshka.hunting)
	game.sit_down(true)
	for i in 60:
		boat.position.y = low + 24.0
		boat.hull = 100.0
		await _wait(0.5)
		if game.kryshka.hunting:
			break
	_check("не ушли, и она напала", game.kryshka.hunting and game._over == "")
	for i in 40:
		await _wait(0.5)
		if game._over:
			break
	_check("она проглотила лодку", game._over == "dead" and boat.foe == "kryshka")
	await _wait(3.0)
	game.hud.picked.emit("ending")
	await _wait(0.3)
	_check("после неё игра продолжается внизу", game._over == "" and boat.above < 0.0 and not game.kryshka.hunting)
	await _leave_seat()


## Предохранитель сам по себе не выбивает: только перегрев на третьей мощности и сильный удар.
func _test_fuse() -> void:
	var boat: Node3D = game.boat
	boat.position = map.on_floor(map.data.pockets[0], 12.0)
	boat.battery = 100.0
	boat.reactor = 3
	boat.strain = 0.0
	await _wait(5.0)
	_check("на третьей мощности трансформатор греется, но ещё держит", boat.strain > 0.03 and game.inside.fused)
	boat.strain = 0.97
	await _wait(4.0)
	_check("перегрев выбивает предохранитель", not game.inside.fused and boat.reactor == 2)
	await _press("fuse")
	boat.reactor = 1
	boat.hurt(26.0, "stone")
	await _wait(0.1)
	_check("сильный удар тоже", not game.inside.fused)
	await _press("fuse")
	boat.hull = 100.0


## Зев издалека тепла не чует, но плывёт на фару. Ночное зрение он не видит.
func _test_light() -> void:
	var boat: Node3D = game.boat
	var zev: Node3D = get_nodes_in_group("beasts").filter(func(beast: Node3D) -> bool: return beast.id == "zev")[0]
	for light in ["night", "lamp"]:
		zev.go_home()
		zev.zap()
		zev._rest = 0.0
		boat.position = zev.position + Vector3(0, 2, 80)
		boat.rotation = Vector3.ZERO
		boat.velocity = Vector3.ZERO
		boat.reactor = 1
		boat.heat = 1.0
		boat.lamp.visible = light == "lamp"
		boat.night = light == "night"
		await _wait(1.5)
		if light == "night":
			_check("ночное зрение зев не замечает", not zev.hunting())
		else:
			_check("на фару зев плывёт", zev.hunting())
			boat.switch_lamp()
			await _wait(0.5)
			_check("фара погасла, и он теряет лодку", not zev.hunting())
	boat.switch_lamp()
	zev.go_home()


## Открывает карту и ставит две отметки: сначала в чужой круг, потом в круг лодки 18. Убирает карту.
func _test_chart() -> void:
	_check("точки ещё нет, приборам показывать некуда", game.heading() == Vector3.INF)
	game.press("chart")
	game.release()
	_check("карта открывается и отпускает мышь", game.hud.reading() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var wreck: Dictionary = map.place("boat18")
	for guess: Dictionary in game.chart.guesses:
		var real: Dictionary = map.place(guess.id)
		if guess.at.distance_to(Vector2(real.x, real.z)) > game.chart.ABOUT:
			_check("круг на карте врёт: " + guess.id, false)
	await _wait(2.0) # карта сама наезжает на нужное место
	var other: Dictionary = game.chart.guesses.filter(func(guess: Dictionary) -> bool: return guess.id == "boat15")[0]
	game.chart.picked.emit(other.at)
	_check("чужой круг не считается, но приборы ведут к нему", not game._marked and game.heading() != Vector3.INF)
	var red: Dictionary = game.chart.guesses.filter(func(guess: Dictionary) -> bool: return guess.id == "boat18")[0]
	await _click_chart(red.at)
	_check("щелчок по красному кругу ставит отметку на лодку 18", game._marked and game.chart.pin == Vector2(wreck.x, wreck.z))
	var step: Vector2 = Vector2(game.heading().x, game.heading().z)
	_check("приборы ведут по маршруту", step.distance_to(game.chart.pin) < 1.0 or step in map.route)
	await _tap("pause")
	_check("Escape убирает карту и не открывает меню", not game.hud.reading() and not paused and not game.player.frozen)
	await _tap("pause")
	_check("второй Escape открывает меню", paused)
	game._pause(false)
	game.press("chart")
	game.release()
	game._pause(true) # меню поверх карты больше не открыть, но мышь всё равно должна остаться свободной
	game._pause(false)
	_check("после меню мышь по карте работает", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	await _tap("leave")
	_check("правая кнопка тоже убирает карту", not game.hud.reading() and not game.player.frozen)


## Нажимает и отпускает действие из настроек ввода.
func _tap(action: String) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = down
		Input.parse_input_event(event)
		await _wait(0.1)


## Щёлкает мышью по месту на карте, как это делает игрок.
func _click_chart(place: Vector2) -> void:
	var point: Vector2 = game.chart.get_global_transform() * game.chart._spot(place.x, place.y)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = root.get_final_transform() * point
		event.global_position = event.position
		Input.parse_input_event(event)
		await _wait(0.1)


func _leave_seat() -> void:
	game._get_up()
	await _wait(1.0)


## Со всех точек пола идём во все стороны. Плохо, если есть место, откуда не выйти ни в одну.
func _try_to_get_stuck() -> bool:
	var player: Node3D = game.player
	var home := player.position
	for room: Rect2 in player._floor:
		for i in 7:
			for j in 7:
				var from: Vector2 = room.position + room.size * Vector2(i, j) / 6.0
				# Просто идём к люку и к корме, скользя по стенам.
				for to: Vector2 in [Vector2(0, -3.1), Vector2(0, 2.3)]:
					player.position = Vector3(from.x, home.y, from.y)
					for step in 900:
						var here := Vector2(player.position.x, player.position.z)
						if here.distance_to(to) < 0.1:
							break
						player.walk((to - here).normalized() * 0.03)
					if Vector2(player.position.x, player.position.z).distance_to(to) > 0.2:
						print("    застрял по пути из ", from, " в ", to, " у ", player.position)
						player.position = home
						return false
	player.position = home
	return true


## Проходит все задания. Ящики берёт настоящей рукой, финал играет без пропусков.
func _play_through(last := 999) -> void:
	var boat: Node3D = game.boat
	while map.data.goals[game.goal].kind != "bomb" and game.goal < last:
		var before: int = game.goal
		var task: Dictionary = map.data.goals[before]
		boat.reactor = 1
		boat.heat = 0.0
		boat.hull = 100.0
		boat.battery = 90.0
		game.inside.fused = true
		game.inside.seal_all()
		if task.kind == "box":
			var place: Dictionary = map.place(task.target)
			var out := (Vector2(place.box.x, place.box.z) - Vector2(place.x, place.z)).normalized() * 17.0
			boat.position = map.on_floor({ x = place.box.x + out.x, z = place.box.z + out.y }, 8.0)
			await _wait(0.1)
			await _grab()
			await _press("tray_door")
			await _wait(2.6)
			await _press("slot_%d" % place.n)
		else:
			boat.position = map.on_floor(game.goal_spot(), 12.0 if task.kind == "pocket" else 20.0)
		await _wait(0.3)
		if game.goal == before:
			print("    застряли на задании ", task)
			break
	if last < 999:
		_check("пройдены задания до %d" % last, game.goal >= last)
		return
	_check("подняты все ящики от 18 до 1, затем 19", map.data.goals[game.goal].kind == "bomb" and game.archive.found.size() == 19)
	_check("все улучшения включились", game.archive.installed.size() == map.data.upgrades.size())
	await _play_end()


## Делает вид, что всё до этого задания уже пройдено.
func _skip_to(goal: int) -> void:
	for i in goal:
		var task: Dictionary = map.data.goals[i]
		game._seen[task.target] = true
		if task.kind == "box":
			game.archive.found[task.target] = true
			game.ocean.take_box(task.target)
	game.archive.install()
	game._use_archive()
	game.goal = goal


## Бомба лодки 19, Рубикон на батарее, озеро, буй.
func _play_end() -> void:
	var boat: Node3D = game.boat
	var wreck: Dictionary = map.place("boat19")
	boat.position = map.on_floor({ x = wreck.x - 24.0, z = wreck.z - 10.0 }, 14.0)
	boat.battery = 90.0
	await _wait(0.3)
	await _press("btn_shock")
	_check("разряд запустил бомбу", game.finale.step == "lit")
	game.press("lever_power")
	game.press("lever_power")
	boat.look_at(Vector3(wreck.x - 300.0, boat.position.y, wreck.z - 40.0))
	for i in 100:
		_steer({ x = wreck.x - 300.0, z = wreck.z - 40.0 }, 22.0)
		await _wait(1.0)
		if game.finale.step == "drift" or game._over:
			break
	_check("ушли от взрыва, Брудера больше нет", game._over == "" and boat.adrift
		and get_nodes_in_group("beasts").all(func(b: Node3D) -> bool: return b.id != "kochegar"))
	_check("после взрыва игра сохранена", FileAccess.file_exists("user://save.json"))
	await _play_drift()


## Рубикон на остатке батареи, озеро и буй.
func _play_drift() -> void:
	var boat: Node3D = game.boat
	for i in 60 * 420:
		if game._over or game.goal_kind() == "buoy":
			break
		_steer(game.goal_spot(), 9.0 if boat.position.x < 2715 else 60.0)
		await physics_frame
	game.release()
	print("    батарея в озере %d%%, место %s" % [boat.battery, boat.position.round()])
	_check("лодка всплыла в Кармане", game.goal_kind() == "buoy")
	await _press("pull_buoy")
	_check("буй ушёл", game.finale.step == "melt")
	for i in 90:
		await _wait(1.0)
		if game._over:
			break
	_check("Марс принял сигнал", game._over == "signal")


## Включает руку, ждёт, пока она вытянется, и ведёт клешню к ящику: кнопками или мышью по экрану.
func _grab(by_mouse := false) -> void:
	await _press("btn_arm")
	var arm: Node3D = game.arm
	if not arm.working:
		print("    рука не включилась: ", game.hud._note.text)
		return
	for i in 60 * 30:
		if arm.ready_to_work() or not arm.working:
			break
		await physics_frame
	if by_mouse:
		var still: Vector3 = arm._at
		await _wait(1.5)
		_check("рука вытянулась и сама не двигается", arm.ready_to_work() and arm._at.distance_to(still) < 0.02 and game.boat.velocity == Vector3.ZERO)
	for i in 60 * 70:
		if not arm.working:
			break
		if arm.target and is_instance_valid(arm.target) and arm.ready_to_work():
			var way: Vector3 = game.boat.to_local(arm.target.grip()) - arm._at
			if arm.gap_to_box() < arm.GRIP * 0.8:
				_keep("arm_grip")
			elif by_mouse:
				_keep("arm_screen")
				var eye: Camera3D = game.boat.arm_camera
				game.inside.set_process(false)
				var on_glass := eye.unproject_position(arm.target.grip()) / Vector2((eye.get_viewport() as SubViewport).size)
				game.set_process(false) # курсор ставим сами, как мышь
				arm.point = on_glass
			elif absf(way.x) > 0.3:
				_keep("arm_right" if way.x > 0.0 else "arm_left")
			elif absf(way.y) > 0.3:
				_keep("arm_up" if way.y > 0.0 else "arm_down")
			else:
				_keep("arm_out" if way.z < 0.0 else "arm_in")
			if not by_mouse or arm.gap_to_box() < arm.GRIP * 0.8:
				game.set_process(true)
		await physics_frame
	if arm.working:
		print("    рука не достала %s: %s, до ящика %.1f, клешня %s, ящик %s" % [arm.target.id, arm.step, arm.gap_to_box(), arm._at, game.boat.to_local(arm.target.grip())])
	game.set_process(true)
	game.release()
	await _wait(0.2)


## Держит кнопку, будто игрок смотрит на неё и не отпускает мышь.
func _keep(id: String) -> void:
	game.inside.set_process(false)
	game.inside.hover = id
	if game._held != id:
		game.release()
		game.press(id)


## Подходит к вещи, наводит на неё взгляд и щёлкает мышью.
func _press(id: String, hold := 0.1) -> void:
	game.inside.set_process(true)
	var thing: RefCounted = game.inside._things[id]
	var at: Vector3 = thing.node.global_transform * thing.box.get_center()
	var player: Node3D = game.player
	var helm: bool = at.z < -3.4 and not player.seated and not player.frozen
	if player.seated and at.z >= -3.4 and not game.arm.working:
		await _leave_seat()
	if helm: # приборы у экрана нажимают из кресла
		game.sit_down(true)
	if player.seated and not game.arm.working:
		for i in 90: # ведём курсор к кнопке, голова поворачивается за ним
			var cursor := InputEventMouseMotion.new()
			cursor.position = root.get_final_transform() * player.eyes.unproject_position(at).clamp(Vector2.ONE, Vector2(1279, 719))
			cursor.global_position = cursor.position
			Input.parse_input_event(cursor)
			await physics_frame
		if game.inside.hover != id:
			print("    курсор на ", id, " попал в «", game.inside.hover, "»")
	elif not player.frozen:
		var spot: Vector2 = player._on_floor(Vector2(at.x, at.z) + Vector2(-signf(at.x) * (1.0 if id.begins_with("slot_") else 0.5), 0.0))
		player.position.x = spot.x
		player.position.z = spot.y
		await _wait(0.1)
		var way: Vector3 = at - player.eyes.global_position
		player.rotation.y = atan2(-way.x, -way.z)
		player.eyes.rotation.x = atan2(way.y, Vector2(way.x, way.z).length())
		await _wait(0.05)
		if game.inside.hover != id:
			print("    взгляд на ", id, " попал в «", game.inside.hover, "»")
	await _click(hold)
	if helm and not game.arm.working and not game.hud.reading():
		await _leave_seat()


func _lever(way: float, seconds: float) -> void:
	game.press("lever_depth")
	for i in int(seconds * 60.0):
		game.inside.lever = way
		await physics_frame
	game.release()


func _click(hold := 0.1) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = "press"
		event.pressed = down
		Input.parse_input_event(event)
		await _wait(hold if down else 0.1)


func _start(fresh := true, get_up := true) -> void:
	if game:
		game.free()
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _wait(0.3)
	game.begin(fresh)
	await _wait(0.3)
	if get_up:
		await _leave_seat()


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
	for i in int(limit * 60):
		if game.near(spot, near):
			break
		_steer(spot, height)
		await physics_frame
	game.boat.steer = 0.0


func _steer(spot: Dictionary, height: float) -> void:
	var boat: Node3D = game.boat
	var way := boat.to_local(Vector3(spot.x, boat.position.y, spot.z))
	var turn := atan2(way.x, -way.z)
	boat.drive = 1.0 if absf(turn) < 1.0 else 0.0
	_keep("btn_left" if turn < 0.0 else "btn_right") if absf(turn) > 0.06 else game.release()
	var gap: float = height - (boat.position.y - map.floor_at(boat.position.x, boat.position.z))
	# Упёрлись в склон: поднимаемся над ним, упёрлись в свод: опускаемся, как сделал бы игрок.
	_climb = move_toward(_climb, 0.0, 0.01)
	if boat.get_slide_collision_count() > 0:
		_climb = 12.0 if boat.get_slide_collision(0).get_normal().y > -0.3 else -6.0
	gap += _climb
	game.inside.lever = 0.0 if absf(gap) < 1.0 else signf(gap)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(what: String, good: bool) -> void:
	print("  да   " if good else "  НЕТ  ", what)
	if not good:
		failed += 1
