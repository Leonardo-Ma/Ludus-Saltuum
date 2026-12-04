class_name GrappleBar
extends StaticBody3D

## Authored hook, prompt, landing and alternate approach locations for grapple pull

@export var hook_point: Marker3D
@export var prompt_point: Marker3D
@export var landing_point: Marker3D
@export var approach_points: Array[Marker3D]


func _ready() -> void:
	assert(hook_point and prompt_point and landing_point, "Grapple markers missing in " + name)
	for point: Marker3D in approach_points:
		assert(point, "Grapple approach marker missing in " + name)
