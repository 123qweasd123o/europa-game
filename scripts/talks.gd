class_name Talks
extends RefCounted
## Разговоры с экипажем из data/dialogues.json. Герой молчит и отвечает жестами.

var seen := {} ## какие разговоры уже были

var _all: Array


func _init() -> void:
	_all = JSON.parse_string(FileAccess.get_file_as_string("res://data/dialogues.json"))


## Следующий новый разговор с человеком (cole капитан, brooks механик) или пустой словарь.
## Самые поздние по сюжету важнее: их нельзя пропустить.
## wanted это id разговора, которого ждёт задание: он идёт раньше всех.
func next(who: String, goal: int, places: Dictionary, wanted := "") -> Dictionary:
	for talk: Dictionary in _all:
		if wanted and talk.id == wanted and talk.who == who and not seen.has(wanted):
			return talk
	var best := {}
	for talk: Dictionary in _all:
		if talk.who != who or seen.has(talk.id) or goal < talk.from or goal > talk.get("until", 99):
			continue
		if talk.has("need") and not places.has(talk.need.get_slice(":", 1)):
			continue
		if best.is_empty() or talk.get("until", 99) < best.get("until", 99):
			best = talk
	return best


func find(id: String) -> Dictionary:
	for talk: Dictionary in _all:
		if talk.id == id:
			return talk
	return {}
