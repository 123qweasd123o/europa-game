extends Node
## Настройки игрока. Хранятся отдельно от сохранения, доступны везде как Settings.

signal changed

const FILE := "user://settings.cfg"
const KEYS: Array[String] = ["mouse", "invert", "volume", "bright", "shake", "fullscreen", "lang"]
## Языки игры. Новый язык: колонка в locale/*.csv и строка здесь.
const LANGUAGES := { en = "English", ru = "Русский" }

var mouse := 1.0 ## чувствительность
var invert := false
var volume := 0.8
var bright := 1.0
var shake := 1.0
var fullscreen := false
var lang := "en"


func _ready() -> void:
	if LANGUAGES.has(OS.get_locale_language()):
		lang = OS.get_locale_language()
	var file := ConfigFile.new()
	if file.load(FILE) == OK:
		for id: String in KEYS:
			set(id, file.get_value("game", id, get(id)))
	apply()


func change(id: String, value: Variant) -> void:
	set(id, value)
	var file := ConfigFile.new()
	for key: String in KEYS:
		file.set_value("game", key, get(key))
	file.save(FILE)
	apply()


func apply() -> void:
	TranslationServer.set_locale(lang)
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
