@tool
class_name HumanoidEnemy
extends NPCEntity

## Applies variant data before components enter tree and previews its loadout in editor

## Assign before adding a newly spawned enemy to tree
@export var definition: HumanoidEnemyDefinition:
	set(value):
		if definition == value:
			return
		_assert_definition_assignable()
		if Engine.is_editor_hint() and is_inside_tree() and definition:
			definition.changed.disconnect(_refresh_preview)
		definition = value
		if Engine.is_editor_hint() and is_inside_tree():
			if definition:
				definition.changed.connect(_refresh_preview)
			_refresh_preview()


#region Runtime Definition
func _get_definition() -> EnemyDefinition:
	return definition


func _child_apply_definition() -> void:
	assert(definition.character and definition.character.character_mesh, "Character mesh missing in " + name)
	assert(definition.animation_profile, "AnimationProfile missing in " + name)

	var visual: CharacterVisual = %Visual
	var weapon_controller: WeaponController = %WeaponController
	var projectile: ProjectileAttackComponent = %ProjectileAttackComponent
	var animation: AnimationController = %AnimationController
	assert(visual and weapon_controller and projectile and animation, "Humanoid enemy components missing in " + name)
	# Inspector values on these exports would be silently replaced below
	assert(
		animation.profile == null and projectile.projectile_attack == null and weapon_controller.weapons.is_empty(),
		"Component configuration must come from HumanoidEnemyDefinition, clear it in " + name,
	)

	visual.set_initial_character(definition.character)
	animation.profile = definition.animation_profile
	if definition.projectile_attack:
		assert(definition.projectile_attack.projectile_scene, "Projectile scene missing in " + name)
		projectile.projectile_attack = definition.projectile_attack.duplicate()
		projectile_attack_component = projectile
	weapon_controller.weapons = definition.weapons.duplicate()
	weapon_controller.randomize_weapon = definition.randomize_weapon
	# Spawn weapon is picked once its controller is ready, two-handed one leaves no off hand
	weapon_controller.ready.connect(_equip_shield, CONNECT_ONE_SHOT)

	var guard: EnemyGuardController = %GuardController
	var contact_hurtbox: Hurtbox = %Hurtbox
	guard.guard_arc_degrees = definition.guard_arc_degrees
	guard.configure_odds(definition.block_chance_percent, definition.parry_chance_percent, definition.projectile_deflect_chance_percent)
	# Guard pose needs body layers held by attack and cast recovery
	guard.guard_raising.connect(_interrupt_activity)
	contact_hurtbox.add_defense_resolver(guard.resolve_contact)


func _equip_shield() -> void:
	var weapon_controller: WeaponController = %WeaponController
	if not _can_hold_shield(weapon_controller.equipped_weapon):
		return
	# Upper bound of randf_range is inclusive, so 100% needs its own check
	if definition.shield_chance_percent < 100.0 and randf_range(0.0, 100.0) >= definition.shield_chance_percent:
		return

	var shield: OffHandEquipment = definition.shields.pick_random()
	assert(shield and shield.guard, "Shield entry without guard in " + name)
	shield.validate(name)
	var off_hand_visual: OffHandVisual = %OffHandVisual
	var guard: EnemyGuardController = %GuardController
	off_hand_visual.equip(shield)
	guard.has_shield = true


func _can_hold_shield(weapon: WeaponAsset) -> bool:
	return not definition.shields.is_empty() and definition.shield_chance_percent > 0.0 and not (weapon and weapon.requires_both_hands)
#endregion


#region Editor Preview and Warnings
func _editor_enter_tree() -> void:
	if definition:
		definition.changed.connect(_refresh_preview)
	_refresh_preview.call_deferred()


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
	if definition.block_chance_percent > 0.0 and (definition.shields.is_empty() or definition.shield_chance_percent <= 0.0):
		warnings.append("Block chance has no effect without shields and shield chance.")
	return warnings


func _refresh_preview() -> void:
	update_configuration_warnings()
	if not is_inside_tree() or not is_node_ready():
		return

	var visual: CharacterVisual = %Visual
	var weapon_controller: WeaponController = %WeaponController
	var off_hand_visual: OffHandVisual = %OffHandVisual
	assert(visual and weapon_controller and off_hand_visual, "Humanoid enemy preview components missing in " + name)

	var weapons: Array[WeaponAsset] = []
	var shield: OffHandEquipment = null
	if definition:
		weapons = definition.weapons
		# Same weapon as weapon preview, any shield chance shows first shield
		if _can_hold_shield(null if weapons.is_empty() else weapons[0]):
			shield = definition.shields[0]
	visual.preview_character(definition.character if definition else null)
	weapon_controller.preview_loadout(weapons)
	off_hand_visual.preview_equipment(shield)
#endregion
