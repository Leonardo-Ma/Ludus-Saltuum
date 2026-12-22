@tool
class_name HumanoidEnemy
extends NPCEntity

## Applies variant data before components enter tree and previews its loadout in editor

## Assign before adding a newly spawned enemy to tree
@export var definition: EnemyDefinition:
	set(value):
		if definition == value:
			return
		assert(Engine.is_editor_hint() or (not is_inside_tree() and goap_agent == null), "Assign EnemyDefinition before adding " + name + " to tree")
		if Engine.is_editor_hint() and is_inside_tree() and definition:
			definition.changed.disconnect(_refresh_preview)
		definition = value
		if Engine.is_editor_hint() and is_inside_tree():
			if definition:
				definition.changed.connect(_refresh_preview)
			_refresh_preview()


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		if definition:
			definition.changed.connect(_refresh_preview)
		_refresh_preview.call_deferred()
	elif goap_agent == null:
		_apply_definition()


#region Runtime Definition
func _apply_definition() -> void:
	assert(definition, "EnemyDefinition missing in " + name)
	assert(definition.character and definition.character.character_mesh, "Character mesh missing in " + name)
	assert(definition.ai_config, "AIConfig missing in " + name)
	assert(definition.animation_profile, "AnimationProfile missing in " + name)
	assert(definition.health and definition.movement and definition.attack, "Enemy stats missing in " + name)

	var visual: CharacterVisual = %Visual
	var weapon_controller: WeaponController = %WeaponController
	var health_component: HealthComponent = %HealthComponent
	var melee: AttackComponent = %AttackComponent
	var projectile: ProjectileAttackComponent = %ProjectileAttackComponent
	var movement: NPCMovementController = %NPCMovementController
	var animation: AnimationController = %AnimationController
	assert(
		visual and weapon_controller and health_component and melee and projectile and movement and animation,
		"Humanoid enemy components missing in " + name,
	)

	if ai_config == null:
		ai_config = definition.ai_config
	visual.set_initial_character(definition.character)
	animation.profile = definition.animation_profile
	health_component.health = definition.health.duplicate()
	movement.movement = definition.movement.duplicate()
	melee.attack = definition.attack.duplicate()
	if definition.projectile_attack:
		assert(definition.projectile_attack.projectile_scene, "Projectile scene missing in " + name)
		projectile.projectile_attack = definition.projectile_attack.duplicate()
		projectile_attack_component = projectile
	weapon_controller.weapons = definition.weapons.duplicate()
	weapon_controller.randomize_weapon = definition.randomize_weapon
	gold_reward = definition.gold_reward

	var guard: EnemyGuardController = %GuardController
	var contact_hurtbox: Hurtbox = %Hurtbox
	guard.guard_arc_degrees = definition.guard_arc_degrees
	guard.configure_odds(definition.block_chance_percent, definition.parry_chance_percent, definition.projectile_deflect_chance_percent)
	contact_hurtbox.add_defense_resolver(guard.resolve_contact)
#endregion


#region Editor Preview and Warnings
func _exit_tree() -> void:
	if Engine.is_editor_hint() and definition:
		definition.changed.disconnect(_refresh_preview)


func _get_configuration_warnings() -> PackedStringArray:
	if definition == null:
		return ["Assign an EnemyDefinition to configure this enemy"]
	var warnings: PackedStringArray = []
	if definition.block_chance_percent + definition.parry_chance_percent > 100.0:
		warnings.append("Parry and block exceed 100% against melee. Parry takes priority and caps block chance.")
	if definition.block_chance_percent + definition.projectile_deflect_chance_percent > 100.0:
		warnings.append("Deflect and block exceed 100% against projectiles. Deflect takes priority and caps block chance.")
	return warnings


func _refresh_preview() -> void:
	update_configuration_warnings()
	if not is_inside_tree() or not is_node_ready():
		return

	var visual: CharacterVisual = %Visual
	var weapon_controller: WeaponController = %WeaponController
	assert(visual and weapon_controller, "Humanoid enemy preview components missing in " + name)

	var weapons: Array[WeaponAsset] = []
	if definition:
		weapons = definition.weapons
	visual.preview_character(definition.character if definition else null)
	weapon_controller.preview_loadout(weapons)
#endregion
