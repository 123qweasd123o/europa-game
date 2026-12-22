class_name Talks
extends RefCounted
## Разговоры с экипажем из data/dialogues.json. Герой молчит и отвечает жестами.

var seen := {} ## какие разговоры уже были

var _all: Array


func _init() -> void:
	_all = JSON.parse_string(FileAccess.get_file_as_string("res://data/dialogues.json"))


## Следующий новый разговор с человеком (к капитан, м механик) или пустой словарь.
## Самые поздние по сюжету важнее: их нельзя пропустить.
func next(who: String, goal: int, places: Dictionary) -> Dictionary:
	var best := {}
	for talk: Dictionary in _all:
		if talk.who != who or seen.has(talk.id) or goal < talk.from or goal > talk.get("until", 99):
			continue
		if talk.has("need") and not places.has(talk.need.get_slice(":", 1)):
			continue
		if best.is_empty() or talk.get("until", 99) < best.get("until", 99):
			best = talk
	return best
