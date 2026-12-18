extends Node3D

## Shader warmup sample, plays impact effects when shown so their particle shaders compile on single warmup frame [br]
## Scene processes always, since particles under disabled samples neither simulate nor emit

@export var effects: Array[OneShotVFX]


func _ready() -> void:
	assert(not effects.is_empty(), "No impact effects to warm up in " + name)
	visibility_changed.connect(_on_visibility_changed)


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		for effect: OneShotVFX in effects:
			effect.play()
