class_name Hitbox
extends Area3D

## Marks a contact area and publishes its active attack payload and attribution

## NOTE Optional. Overrides scene owner for hit attribution and self-hit filtering [br]
## Example: projectile source is its caster
var source_override: Node3D
## Damage data assigned when a swing, projectile, or hazard is ready to hit
var attack: Attack


func _ready() -> void:
	assert(collision_layer == 32768, name + " must be in layer 16") # It's in bits
	assert(collision_mask == 0, name + " must not have mask")
	assert(owner is Node3D, "3D scene owner missing in " + name)


## Returns the actor credited for this contact
func get_attributed_actor() -> Node3D:
	return source_override if is_instance_valid(source_override) else owner
