extends Node
## Настройки игрока. Хранятся отдельно от сохранения, доступны везде как Settings.

signal changed

const FILE := "user://settings.cfg"

var mouse := 1.0 ## чувствительность
var invert := false
var volume := 0.8
var bright := 1.0
var shake := 1.0
var fullscreen := false


func _ready() -> void:
	var file := ConfigFile.new()
	if file.load(FILE) == OK:
		for id: String in ["mouse", "invert", "volume", "bright", "shake", "fullscreen"]:
			set(id, file.get_value("game", id, get(id)))
	apply()


func change(id: String, value: Variant) -> void:
	set(id, value)
	var file := ConfigFile.new()
	for key: String in ["mouse", "invert", "volume", "bright", "shake", "fullscreen"]:
		file.set_value("game", key, get(key))
	file.save(FILE)
	apply()


func apply() -> void:
	AudioServer.set_bus_mute(0, volume <= 0.0)
	if volume > 0.0:
		AudioServer.set_bus_volume_linear(0, volume)
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != mode and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(mode)
	changed.emit()


## Поворот взгляда за этот кадр: мышь копится в события, стик читаем сразу.
func stick_look(delta: float) -> Vector2:
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	return aim(stick * delta * 900.0)


func aim(moved: Vector2) -> Vector2:
	return Vector2(moved.x, -moved.y if invert else moved.y) * 0.0022 * mouse
