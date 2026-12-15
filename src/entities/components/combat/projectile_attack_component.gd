class_name ProjectileAttackComponent
extends Node

## Component for managing projectile-based attacks

const COMBAT_FACTIONS: Array[String] = [Groups.PLAYERS, Groups.ENEMIES]

@export var projectile_attack: ProjectileAttack
## Optional lifetime parent for all shots from this component
@export var projectile_parent: Node3D


func fire(target_position: Vector3, shooter: AggressiveEntity) -> void:
	fire_direction(_get_muzzle_position(shooter).direction_to(target_position), shooter)


## Returns the launched projectile
func fire_direction(direction: Vector3, shooter: AggressiveEntity) -> Projectile:
	assert(projectile_attack and projectile_attack.projectile_scene, "Projectile scene missing in " + name)

	var projectile: Projectile = projectile_attack.projectile_scene.instantiate() as Projectile
	assert(projectile, "projectile_scene root must be Projectile in " + name)

	var return_target_groups: Array[String] = []
	for group: String in COMBAT_FACTIONS:
		if shooter.is_in_group(group):
			return_target_groups.append(group)
	var parent: Node = shooter.get_tree().current_scene
	if is_instance_valid(projectile_parent):
		parent = projectile_parent
		projectile.top_level = true
	parent.add_child(projectile)
	projectile.global_position = _get_muzzle_position(shooter)
	projectile.launch(projectile_attack, shooter, direction, shooter.collision_shape, return_target_groups)
	return projectile


## Shooter transform includes scale, so offset follows gigantify / shrink
func _get_muzzle_position(shooter: AggressiveEntity) -> Vector3:
	assert(projectile_attack, "Projectile stats missing in " + name)
	return shooter.global_transform * projectile_attack.muzzle_offset
