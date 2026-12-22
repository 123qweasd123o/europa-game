class_name Hud
extends CanvasLayer
## Всё, что нарисовано поверх игры: реплики, задание, приборы и экран камеры.

var _queue: Array[Dictionary] = []
var _left := 0.0

@onready var feed: TextureRect = %Feed
@onready var gauges: Label = %Gauges
@onready var goal: Label = %Goal
@onready var hint: Label = %Hint
@onready var _line: RichTextLabel = %Line
@onready var _ending: Control = %Ending


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	if _queue.is_empty():
		_line.text = ""
		return
	var line: Dictionary = _queue.pop_front()
	var who: Dictionary = Map.data.who[line.who]
	_line.text = "[center][color=%s]%s:[/color] %s[/center]" % [who.color, who.name, line.text]
	_left = 1.8 + line.text.length() * 0.055


func say(lines: Array, now := false) -> void:
	if now:
		_queue.clear()
		_left = 0.0
	for line: Dictionary in lines:
		_queue.append(line)


func busy() -> bool:
	return _left > 0.0 or not _queue.is_empty()


func show_ending(texts: Array, button: String) -> void:
	_queue.clear()
	_left = 0.0
	%EndTitle.text = texts[0]
	%EndText.text = texts[1] + "\n\n" + texts[2]
	%EndHint.text = button
	_ending.show()


func hide_ending() -> void:
	_ending.hide()
