extends MultiMeshInstance3D
## Мелкие огоньки вдали. Здесь только их число и случайные места, двигает их sparks.gdshader.

const COUNT := 1100

@export var mesh: Mesh


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var cloud := MultiMesh.new()
	cloud.transform_format = MultiMesh.TRANSFORM_3D
	cloud.use_custom_data = true
	cloud.mesh = mesh
	cloud.instance_count = COUNT
	for i in COUNT:
		cloud.set_instance_transform(i, Transform3D.IDENTITY)
		cloud.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	multimesh = cloud
