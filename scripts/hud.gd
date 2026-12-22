class_name Hud
extends CanvasLayer
## Всё, что нарисовано поверх игры: реплики, разговоры, приборы, экран камеры и меню.

signal talk_ended
signal typed ## напечаталась буква реплики
signal picked(action: String) ## выбран пункт меню

var _queue: Array[Dictionary] = []
var _left := 0.0
var _talk := {}
var _node := {}
var _answers: Array = []
var _print := 0.0

@onready var feed: TextureRect = %Feed
@onready var gauges: Label = %Gauges
@onready var goal: Label = %Goal
@onready var hint: Label = %Hint
@onready var echo: Echo = %Echo
@onready var patch_bar: ProgressBar = %PatchBar
@onready var _line: RichTextLabel = %Line
@onready var _note: Label = %Note


func _ready() -> void:
	for button: Button in find_children("*", "Button", true, false):
		if button.has_meta("action"):
			button.pressed.connect(func() -> void: picked.emit(button.get_meta("action")))
	for i in 3:
		(%Answers.get_child(i) as Button).pressed.connect(answer.bind(i))
	for id: String in ["mouse", "volume", "bright", "shake"]:
		var slider: HSlider = %Options.find_child(id)
		slider.value = Settings.get(id)
		slider.value_changed.connect(func(value: float) -> void: Settings.change(id, value))
	for id: String in ["invert", "fullscreen"]:
		var box: CheckButton = %Options.find_child(id)
		box.button_pressed = Settings.get(id)
		box.toggled.connect(func(on: bool) -> void: Settings.change(id, on))
	Settings.changed.connect(_use_settings)
	_use_settings()


func _process(delta: float) -> void:
	_note.modulate.a = maxf(_note.modulate.a - delta * 0.3, 0.0)
	%Flash.color.a = move_toward(%Flash.color.a, 0.0, delta * 1.8)
	if not _talk.is_empty():
		_type(delta)
		return
	_left -= delta
	if _left > 0.0:
		return
	if _queue.is_empty():
		_line.text = ""
		return
	var line: Dictionary = _queue.pop_front()
	var who: Dictionary = Map.data.who[line.who]
	_line.text = "[center][color=%s]%s:[/color] %s[/center]" % [who.color, line.get("name", who.name), line.text]
	_left = 1.8 + line.text.length() * 0.055


func _unhandled_input(event: InputEvent) -> void:
	if _talk.is_empty():
		return
	for i in 3:
		if event.is_action_pressed("answer_%d" % (i + 1)):
			answer(i)
			get_viewport().set_input_as_handled()
	if event.is_action_pressed("use") and get_viewport().gui_get_focus_owner() == null:
		_next_or_skip()
		get_viewport().set_input_as_handled()


# --- реплики на ходу ---

func say(lines: Array, now := false) -> void:
	if now:
		hush()
	for line: Dictionary in lines:
		_queue.append(line)


func hush() -> void:
	_queue.clear()
	_left = 0.0
	_line.text = ""


func busy() -> bool:
	return _left > 0.0 or not _queue.is_empty() or talking()


# --- разговоры ---

func talking() -> bool:
	return not _talk.is_empty()


func start_talk(talk: Dictionary) -> void:
	hush()
	_talk = talk
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	%Talk.show()
	_open(talk.start)


func answer(index: int) -> void:
	if index < _answers.size() and %Answers.visible:
		_open(_answers[index].to)


func _open(id: String) -> void:
	_node = _talk.nodes[id]
	var who: Dictionary = Map.data.who[_talk.who]
	%TalkName.text = who.name
	%TalkName.modulate = Color(who.color)
	%TalkText.text = _node.text
	%TalkText.visible_characters = 0
	_print = 0.0
	_answers = _node.get("answers", [])
	%Answers.hide()
	%TalkSkip.text = ""
	get_viewport().gui_release_focus()


func _type(delta: float) -> void:
	if %Answers.visible or %TalkSkip.text:
		return
	var before: int = %TalkText.visible_characters
	_print += delta * 38.0
	%TalkText.visible_characters = int(_print)
	if int(_print) / 3 != before / 3:
		typed.emit()
	if _print >= _node.text.length():
		_finish_typing()


func _finish_typing() -> void:
	%TalkText.visible_characters = -1
	if _answers.is_empty():
		%TalkSkip.text = "E  закончить"
		return
	for i in 3:
		var button: Button = %Answers.get_child(i)
		button.visible = i < _answers.size()
		if button.visible:
			button.text = "%d.  %s" % [i + 1, _answers[i].gesture]
	%Answers.show()
	if not Input.get_connected_joypads().is_empty():
		%Answers.get_child(0).grab_focus()


func _next_or_skip() -> void:
	if %TalkSkip.text:
		_talk = {}
		%Talk.hide()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		talk_ended.emit()
	elif not %Answers.visible:
		_finish_typing()


# --- экраны ---

## Показывает одно меню: Title, Pause, Options, Album, Ending или ничего.
func open(id: String) -> void:
	for page: Control in %Pages.get_children():
		page.visible = page.name == id
	%Pages.visible = id != ""
	%Overlay.visible = id == ""
	if id == "":
		return
	hush()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not Input.get_connected_joypads().is_empty():
		for button: Button in %Pages.get_node(id).find_children("*", "Button"):
			if button.visible:
				button.grab_focus()
				break


func show_title(has_save: bool) -> void:
	%ContinueButton.visible = has_save
	open("Title")


func show_ending(texts: Array, photos: String, button: String) -> void:
	%EndTitle.text = texts[0]
	%EndText.text = "\n\n".join(PackedStringArray([texts[1], texts[2], photos]))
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
			title.text = Map.data.beasts[id].name
			var image := Image.load_from_file(shots[id])
			if image:
				picture.texture = ImageTexture.create_from_image(image)
		card.add_child(picture)
		card.add_child(title)
		%Shots.add_child(card)
	%AlbumTitle.text = "Снимки: %d из %d" % [shots.size(), Map.data.beasts.size()]
	open("Album")


func note(text: String) -> void:
	_note.text = text
	_note.modulate.a = 1.6


func flash(colour := Color.WHITE, strength := 0.9) -> void:
	%Flash.color = Color(colour, strength)


func set_shader(id: String, value: float) -> void:
	(feed.material as ShaderMaterial).set_shader_parameter(id, value)


func set_cabin(id: String, value: float) -> void:
	(%Cabin.material as ShaderMaterial).set_shader_parameter(id, value)


func _use_settings() -> void:
	set_shader("gain", Settings.bright)
	set_cabin("gain", Settings.bright)
