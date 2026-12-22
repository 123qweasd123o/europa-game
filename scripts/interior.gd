class_name Interior
extends Node3D
## Лодка изнутри, три сваренных модуля: рубка с постом пилота, инженерный отсек с архивом
## и реакторный с рычагом. Здесь же экипаж и пробоины.

signal leaked(place: String)
signal patched

const PATCH_TIME := 2.2 ## сколько держать E, чтобы заделать пробоину
const CABIN_END := -3.0 ## z переборки между рубкой и остальной лодкой
const LEAK_DAMAGE := 0.45 ## % корпуса в секунду от каждой
## Где может пробить корпус: точка на стене и отсек.
const HOLES: Array[Dictionary] = [
	{ at = Vector3(1.75, 1.5, -5.4), place = "ui_cabin" },
	{ at = Vector3(-1.75, 1.6, -4.3), place = "ui_cabin" },
	{ at = Vector3(-1.75, 1.75, 1.5), place = "ui_engineering" },
	{ at = Vector3(1.75, 1.4, 1.5), place = "ui_engineering" },
	{ at = Vector3(-1.75, 1.5, 4.6), place = "ui_reactor_room" },
	{ at = Vector3(1.75, 1.6, 4.7), place = "ui_reactor_room" },
]

@export var boat: Boat
@export var player: Player

var patching := 0.0

var _leaks := {} # номер дыры -> струя
var _blackout := 0.0

@onready var pilot: Node3D = %Pilot
@onready var archive: Node3D = %Archive
@onready var lever: Node3D = %Lever
@onready var captain: Node3D = %Captain
@onready var mechanic: Node3D = %Mechanic


func _ready() -> void:
	for part: Node3D in [%Salon, pilot]:
		for mesh: MeshInstance3D in part.find_children("*", "MeshInstance3D"):
			mesh.create_trimesh_collision()
	(archive as MeshInstance3D).create_convex_collision()
	for person: Node3D in [captain, mechanic]:
		var anim: AnimationPlayer = person.find_child("AnimationPlayer")
		anim.play("idle")
		anim.seek(randf())
	var screen: MeshInstance3D = pilot.get_node("Screen")
	var paper := screen.material_override.duplicate() as StandardMaterial3D
	paper.albedo_texture = boat.picture()
	screen.material_override = paper


func _process(delta: float) -> void:
	var near := _flat(pilot) < 3.0 and boat.battery > 0.0
	pilot.get_node("Screen").visible = near
	pilot.get_node("Glow").visible = near
	var tilt := lerpf(0.7, -0.7, boat.reactor / 3.0)
	lever.rotation.x = lerpf(lever.rotation.x, tilt, minf(delta * 8.0, 1.0))
	var t := Time.get_ticks_msec() * 0.001
	%ReactorLight.light_energy = 0.0 if boat.adrift else 0.3 + boat.heat * 0.6 + sin(t * 4.0) * 0.1 + sin(t * 11.0) * 0.05
	_blackout = maxf(_blackout - delta, 0.0)
	for lamp: Light3D in %Lamps.get_children():
		var light := 0.9 if boat.battery > 15.0 else 0.35
		if boat.battery == 0.0:
			light = 0.06
		elif boat.adrift:
			light = 0.16
		if _blackout > 0.0:
			light *= randf_range(0.0, 0.8)
		lamp.light_energy = lerpf(lamp.light_energy, light, minf(delta * 20.0, 1.0))
	%Alarm.light_energy = (0.5 + 0.5 * sin(t * 4.0)) * 1.6 if boat.hull < 35.0 or not _leaks.is_empty() else 0.0
	boat.leaks = _leaks.size()
	boat.hurt(_leaks.size() * LEAK_DAMAGE * delta, "")


## Удар: гаснет свет, трясёт, сильный может пробить корпус.
func jolt(amount: float, kind: String) -> void:
	_blackout = 0.3 + amount * 0.04
	player.trauma = minf(player.trauma + 0.3 + amount * 0.02, 1.0)
	%Sparks.restart()
	if kind == "bite" and amount >= 8.0 and randf() < 0.65:
		open_leak()


func open_leak() -> void:
	if boat.adrift:
		return
	var free := range(HOLES.size()).filter(func(i: int) -> bool: return not _leaks.has(i))
	if free.is_empty() or _leaks.size() >= 3:
		return
	var i: int = free.pick_random()
	var jet: Node3D = %Leak.duplicate()
	add_child(jet)
	jet.position = HOLES[i].at
	jet.rotation.y = PI / 2 if HOLES[i].at.x > 0.0 else -PI / 2 # струя бьёт внутрь
	jet.visible = true
	jet.emitting = true
	_leaks[i] = jet
	leaked.emit(HOLES[i].place)


func leak_places() -> String:
	var places := {}
	for i: int in _leaks:
		places[HOLES[i].place] = true
	return ", ".join(PackedStringArray(places.keys()))


func seal_all() -> void:
	for i: int in _leaks:
		_leaks[i].queue_free()
	_leaks.clear()


## Держим E у пробоины. Возвращает долю готовности.
func patch(delta: float, holding: bool) -> float:
	var hole := _near_leak()
	if hole < 0 or not holding:
		patching = 0.0
		return 0.0
	patching += delta
	if patching >= PATCH_TIME:
		_leaks[hole].queue_free()
		_leaks.erase(hole)
		patching = 0.0
		patched.emit()
	return patching / PATCH_TIME


## Что сейчас можно сделать клавишей E: leak, pilot, lever, archive, cole, brooks или ничего.
func offer() -> String:
	if _near_leak() >= 0:
		return "leak"
	var best := ""
	var closest := 1.6
	var things := { pilot = pilot, cole = captain }
	if not boat.adrift:
		things.merge({ lever = lever, archive = archive, brooks = mechanic })
	for id: String in things:
		if _flat(things[id]) < closest:
			closest = _flat(things[id])
			best = id
	return best


func in_cabin() -> bool:
	return player.position.z < CABIN_END - 0.4


## Люк рубки закрывается навсегда: за ним больше нет лодки.
func close_hatch(now := false) -> void:
	var hatch: Node3D = %Hatch
	hatch.visible = true
	hatch.get_node("Shape").set_deferred("disabled", false)
	if not now:
		hatch.position.x = 3.0
		create_tween().tween_property(hatch, "position:x", 0.0, 0.7).set_trans(Tween.TRANS_BOUNCE)


func lose_modules() -> void:
	seal_all()
	mechanic.visible = false


func talk(person: Node3D) -> void:
	var anim: AnimationPlayer = person.find_child("AnimationPlayer")
	anim.play("attack", 0.3) # у людей этот клип — жест при разговоре
	anim.queue("idle")
	var way := player.global_position - person.global_position
	create_tween().tween_property(person, "rotation:y", person.rotation.y + angle_difference(person.rotation.y, atan2(way.x, way.z)), 0.5)


func _near_leak() -> int:
	for i: int in _leaks:
		if _flat(_leaks[i]) < 1.9:
			return i
	return -1


func _flat(node: Node3D) -> float:
	var way := node.global_position - player.global_position
	return Vector2(way.x, way.z).length()
