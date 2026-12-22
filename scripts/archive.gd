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


## Карты и пеленги Брукс вносит сам, как только хватает данных.
func add_maps() -> void:
	for upgrade: Dictionary in Map.data.upgrades:
		if upgrade.kind == "ark" and ready_for(upgrade):
			installed[upgrade.id] = true


## Улучшения, на которые данных уже хватает, но их ещё не поставили.
func waiting() -> int:
	return Map.data.upgrades.filter(ready_for).size()


func apply(boat: Boat) -> void:
	boat.cooling = installed.has("cooling")
	boat.big_battery = installed.has("battery")
	if not installed.has("decoy"):
		boat.lures = 0
