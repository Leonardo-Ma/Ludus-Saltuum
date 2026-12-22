class_name ProjectileAttackComponent
extends Node

## Component for managing projectile-based attacks

const COMBAT_FACTIONS: Array[String] = [Groups.PLAYERS, Groups.ENEMIES]

@export var projectile_attack: ProjectileAttack
## Optional lifetime parent for all shots from this component
@export var projectile_parent: Node3D

@onready var _cooldown: Cooldown = Cooldown.new(&"ProjectileCooldown")


func _ready() -> void:
	add_child(_cooldown, false, Node.INTERNAL_MODE_BACK)


#region Cooldown
## Preview for callers gating windup or animation before firing
func can_fire() -> bool:
	return _cooldown.is_ready()


func reset_cooldown() -> void:
	_cooldown.reset()


func get_cooldown() -> Cooldown:
	return _cooldown


## Uses projectile attack rate plus its random delay
func _start_cooldown() -> void:
	assert(projectile_attack, "Projectile stats missing in " + name)
	_cooldown.start(projectile_attack.roll_cooldown_duration())
#endregion


#region Firing
## Refused while cooling down, accepted shot starts cooldown
func try_fire(target_position: Vector3, shooter: AggressiveEntity) -> bool:
	return try_fire_direction(_get_muzzle_position(shooter).direction_to(target_position), shooter) != null


## Returns the launched projectile, null while cooling down. Accepted shot starts cooldown
func try_fire_direction(direction: Vector3, shooter: AggressiveEntity) -> Projectile:
	assert(projectile_attack and projectile_attack.projectile_scene, "Projectile scene missing in " + name)
	if not can_fire():
		return null

	var projectile: Projectile = projectile_attack.projectile_scene.instantiate() as Projectile
	assert(projectile, "projectile_scene root must be Projectile in " + name)
	# Consumed before tree entry and launch, their synchronous signals could otherwise refire through ready cooldown
	_start_cooldown()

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
#endregion
