class_name Hud
extends CanvasLayer
## Надписи поверх игры: записи с ящиков и кассет, имя вещи под прицелом, лист, карта и меню.
## Приборов здесь нет, они в самой лодке.

signal picked(action: String) ## выбран пункт меню

var now := "" ## ключ реплики, которая сейчас на экране

var _queue: Array[Dictionary] = []
var _left := 0.0

@onready var feed: TextureRect = %Feed ## море на заставке
@onready var patch_bar: ProgressBar = %PatchBar
@onready var _line: RichTextLabel = %Line
@onready var _note: Label = %Note
@onready var _goal: Label = %Goal


func _ready() -> void:
	for button: Button in find_children("*", "Button", true, false):
		if button.has_meta("action"):
			button.pressed.connect(func() -> void: picked.emit(button.get_meta("action")))
	for id: String in ["mouse", "volume", "bright", "shake"]:
		var slider: HSlider = %Options.find_child(id)
		slider.value = Settings.get(id)
		slider.value_changed.connect(func(value: float) -> void: Settings.change(id, value))
	for id: String in ["invert", "fullscreen"]:
		var box: CheckButton = %Options.find_child(id)
		box.button_pressed = Settings.get(id)
		box.toggled.connect(func(on: bool) -> void: Settings.change(id, on))
	var langs: OptionButton = %Options.find_child("lang")
	for code: String in Settings.LANGUAGES:
		langs.add_item(Settings.LANGUAGES[code])
	langs.selected = Settings.LANGUAGES.keys().find(Settings.lang)
	langs.item_selected.connect(func(index: int) -> void: Settings.change("lang", Settings.LANGUAGES.keys()[index]))
	Settings.changed.connect(_use_settings)
	_use_settings()


func _process(delta: float) -> void:
	_note.modulate.a = maxf(_note.modulate.a - delta * 0.3, 0.0)
	_goal.visible = not reading() # на листе и карте всё это уже написано
	_goal.modulate.a = maxf(_goal.modulate.a - delta * 0.2, 0.0)
	%LineBack.visible = _line.text != ""
	%Flash.color.a = move_toward(%Flash.color.a, 0.0, delta * 1.8)
	if get_tree().paused:
		return
	_left -= delta
	if _left > 0.0:
		return
	if _queue.is_empty():
		_line.text = ""
		now = ""
		return
	var line: Dictionary = _queue.pop_front()
	var who: Dictionary = Map.data.who[line.who]
	var words: String = tr(line.text) % line.get("fill", [])
	_line.text = "[center][code][font_size=15][color=%s]%s[/color][/font_size][/code]\n%s[/center]" % [Color(who.color).darkened(0.05).to_html(false), tr(line.get("name", who.name)).to_upper(), words]
	now = line.text
	_left = 2.4 + words.length() * 0.062 + line.get("wait", 0.0) # говорят медленно


# --- записи ---

func say(lines: Array, at_once := false) -> void:
	if at_once:
		hush()
	for line: Dictionary in lines:
		_queue.append(line)


func hush() -> void:
	_queue.clear()
	_left = 0.0
	_line.text = ""
	now = ""


func busy() -> bool:
	return _left > 0.0 or not _queue.is_empty()


# --- на ходу ---

## Имя вещи, на которую смотрит игрок.
func name_thing(text: String) -> void:
	%Name.text = text


func show_goal(text: String) -> void:
	_goal.text = text
	_goal.modulate.a = 2.4


func note(text: String) -> void:
	_note.text = text
	_note.modulate.a = 1.6


func flash(colour := Color.WHITE, strength := 0.9) -> void:
	%Flash.color = Color(colour, strength)


func set_cabin(id: String, value: float) -> void:
	(%Cabin.material as ShaderMaterial).set_shader_parameter(id, value)


# --- лист и карта в руках ---

func reading() -> bool:
	return %Sheet.visible or %Map.visible or %Book.visible


func show_sheet(title: String, text: String) -> void:
	%SheetTitle.text = title
	%SheetText.text = text
	%Sheet.visible = true


func show_map(title: String, text: String) -> void:
	%MapTitle.text = title
	%MapText.text = text
	%Map.visible = true


func show_book(shots: Dictionary, known: Dictionary) -> void:
	%Book.shots = shots
	%Book.known = known
	%Book.open()
	%Book.visible = true


func put_away() -> void:
	%Sheet.visible = false
	%Map.visible = false
	%Book.visible = false


## Экран буя: полоса передачи и текст под ней. Доля меньше нуля убирает экран.
func show_signal(text: String, share: float) -> void:
	%Signal.visible = share >= 0.0
	%SignalText.text = text
	%SignalBar.value = share


# --- заставка ---

## Кадр заставки: сколько черноты поверх, текст, какая его доля уже напечатана, счётчик.
func show_story(black: float, text: String, share: float, count := "") -> void:
	%Story.visible = true
	%Black.color.a = black
	%StoryText.text = text
	%StoryText.visible_ratio = share
	%StoryCount.text = count


func hide_story() -> void:
	%Story.visible = false


# --- меню ---

## Показывает одно меню: Title, Pause, Options, Album, Ending или ничего.
func open(id: String) -> void:
	for page: Control in %Pages.get_children():
		page.visible = page.name == id
	%Pages.visible = id != ""
	%Overlay.visible = id == ""
	if id == "":
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not Input.get_connected_joypads().is_empty():
		for button: Button in %Pages.get_node(id).find_children("*", "Button"):
			if button.visible:
				button.grab_focus()
				break


func show_title(has_save: bool) -> void:
	%ContinueButton.visible = has_save
	open("Title")


func show_ending(title: String, text: String, button: String) -> void:
	hush()
	%EndTitle.text = title
	%EndText.text = text
	%EndButton.text = button
	open("Ending")


func show_album(shots: Dictionary) -> void:
	for old in %Shots.get_children():
		old.queue_free()
	for id: String in Map.data.beasts:
		var card := VBoxContainer.new()
		var picture := TextureRect.new()
		picture.custom_minimum_size = Vector2(176, 99)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		var title := Label.new()
		title.add_theme_font_size_override("font_size", 16)
		title.text = "???"
		if shots.has(id):
			title.text = tr(Map.data.beasts[id].name)
			card.tooltip_text = tr(Map.data.beasts[id].note)
			var image := Image.load_from_file(shots[id])
			if image:
				picture.texture = ImageTexture.create_from_image(image)
		card.add_child(picture)
		card.add_child(title)
		%Shots.add_child(card)
	%AlbumTitle.text = tr("ui_photo_count") % [shots.size(), Map.data.beasts.size()]
	open("Album")


func _use_settings() -> void:
	set_cabin("gain", Settings.bright)
