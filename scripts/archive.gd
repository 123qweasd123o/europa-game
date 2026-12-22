class_name Archive
extends RefCounted
## Бортовой архив: какие чёрные ящики подняты и какие улучшения поставлены.

var found := {} ## id обломка -> true
var installed := {} ## id улучшения -> true


## Сколько поднято ящиков одного вида: eng лодки, bio записи о животных, ark ковчеги.
func count(kind: String) -> int:
	var sum := 0
	for wreck: Dictionary in Map.data.wrecks:
		if wreck.has("box") and wreck.box.kind == kind and found.has(wreck.id):
			sum += 1
	return sum


func total() -> int:
	return Map.data.wrecks.filter(func(wreck: Dictionary) -> bool: return wreck.has("box")).size()


func ready_for(upgrade: Dictionary) -> bool:
	return not installed.has(upgrade.id) and count(upgrade.kind) >= int(upgrade.needs)


## Ставит всё, на что уже хватает данных. Возвращает, что появилось нового.
func install() -> Array[String]:
	var fresh: Array[String] = []
	for upgrade: Dictionary in Map.data.upgrades:
		if ready_for(upgrade):
			installed[upgrade.id] = true
			fresh.append(upgrade.id)
	return fresh


func apply(boat: Boat) -> void:
	boat.cooling = installed.has("cooling")
	boat.big_battery = installed.has("battery")
	if not installed.has("decoy"):
		boat.lures = 0
