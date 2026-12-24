class_name StatusCollectible
extends CollectibleData

@export_category("Buff Mechanics")
@export var status_effect: StatusEffect
## Replaces effect default duration for this pickup
@export var override_duration: bool = false
## Ignored unless override_duration
@export_range(0.01, 3600.0, 0.01, "suffix:s") var duration: float = 10.0


func apply_effect(player: PlayerEntity) -> void:
	assert(status_effect != null, "Status buff collectible " + resource_path + " missing effect resource.")
	var status_manager: StatusManager = player.status_manager

	assert(status_manager != null, "Status buff collectible " + resource_path + " missing StatusManager.")

	var spec: StatusSpec = StatusSpec.new(status_effect)
	if override_duration:
		spec.override_duration(duration)
	status_manager.apply_status(spec)


func _resource_to_validate() -> Resource:
	return status_effect
