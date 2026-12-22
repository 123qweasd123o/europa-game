@tool
extends EditorScenePostImport
## Срабатывает сам при импорте каждой модели.

func _post_import(scene: Node) -> Object:
	# Покой и движение идут по кругу, атака играет один раз.
	for player: AnimationPlayer in scene.find_children("*", "AnimationPlayer"):
		for clip in player.get_animation_list():
			if clip.ends_with("idle") or clip.ends_with("move"):
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	return scene
