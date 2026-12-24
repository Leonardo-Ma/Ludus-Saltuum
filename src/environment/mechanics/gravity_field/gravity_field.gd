class_name GravityField
extends TriggerArea3D

## Overrides player gravity while inside

@export_range(0.0, 50.0, 0.1, "suffix:m/s²") var gravity_override: float = 3.0


func _child_ready() -> void:
	pass


func _on_trigger_entered(body: Node3D) -> void:
	if body.is_in_group(Groups.PLAYERS):
		var entity: AggressiveEntity = body
		entity.movement.add_gravity_override(self, gravity_override / float(ProjectSettings.get_setting("physics/3d/default_gravity")))


func _on_trigger_exited(body: Node3D) -> void:
	if body.is_in_group(Groups.PLAYERS):
		var entity: AggressiveEntity = body
		entity.movement.remove_gravity_override(self)
