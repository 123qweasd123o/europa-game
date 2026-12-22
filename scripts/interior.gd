class_name Interior
extends Node3D
## Лодка изнутри: три камеры с экранами, рычаг реактора, капитан и механик.

@export var boat: Boat
@export var player: Player

@onready var booths: Array[Node3D] = [%Booth1, %Booth2, %Booth3]
@onready var lever: Node3D = %Lever
@onready var captain: Node3D = %Captain
@onready var mechanic: Node3D = %Mechanic


func _ready() -> void:
	for booth in booths:
		booth.get_node("Screen").visible = false
	for part: Node3D in [%Salon] + booths:
		for mesh: MeshInstance3D in part.find_children("*", "MeshInstance3D"):
			mesh.create_trimesh_collision()
	for person: Node3D in [captain, mechanic]:
		person.find_child("AnimationPlayer").play("idle")
	for booth in booths:
		var screen: MeshInstance3D = booth.get_node("Screen")
		var paper := screen.material_override.duplicate() as StandardMaterial3D
		paper.albedo_texture = boat.picture()
		screen.material_override = paper


func _process(delta: float) -> void:
	for i in booths.size():
		var booth := booths[i]
		var near := _flat(booth) < 1.7
		if near and not booth.get_node("Screen").visible:
			boat.look_from(i)
		booth.get_node("Screen").visible = near
		booth.get_node("Glow").visible = near
	var tilt := lerpf(0.7, -0.7, boat.reactor / 3.0)
	lever.rotation.x = lerpf(lever.rotation.x, tilt, minf(delta * 8.0, 1.0))
	%ReactorLight.light_energy = 0.3 + boat.heat * 0.6 + sin(Time.get_ticks_msec() * 0.004) * 0.1
	for lamp: Light3D in %Lamps.get_children():
		lamp.light_energy = 0.9 if boat.battery > 0.0 else 0.08


## Что сейчас можно сделать клавишей E: booth, lever, captain, mechanic или ничего.
func offer() -> String:
	var best := ""
	var closest := 1.6
	var things := { lever = lever, captain = captain, mechanic = mechanic }
	for id: String in things:
		if _flat(things[id]) < closest:
			closest = _flat(things[id])
			best = id
	for booth in booths:
		if _flat(booth) < closest:
			closest = _flat(booth)
			best = "booth"
	return best


func talk(person: Node3D) -> void:
	var anim: AnimationPlayer = person.find_child("AnimationPlayer")
	anim.play("attack", 0.3) # у людей этот клип — жест при разговоре
	anim.queue("idle")


func _flat(node: Node3D) -> float:
	var way := node.global_position - player.global_position
	return Vector2(way.x, way.z).length()
