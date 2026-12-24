extends ProjectTest

## Exercises shared enemy definitions, loadout selection and repeated equipment changes

const HUMANOID: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BARBARIAN: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const AXE: WeaponAsset = preload("uid://bddhvg1ytve8r") # stone_axe.tres
const CLUB: WeaponAsset = preload("uid://6m8vbwphmr1c") # stone_spiked_club.tres
const KATANA: WeaponAsset = preload("uid://cr636gvdsdnu3") # stone_katana.tres
const SWORD: WeaponAsset = preload("uid://bgdv4xkrfy3vg") # stone_sword.tres


func run_tests() -> void:
	_test_shared_definition()
	_test_shield_loadout()

	for randomize_weapon: bool in [false, true]:
		var npc: HumanoidEnemy = HUMANOID.instantiate()
		var definition: HumanoidEnemyDefinition = BARBARIAN.duplicate()
		definition.weapons = [SWORD, CLUB]
		definition.randomize_weapon = randomize_weapon
		npc.definition = definition
		var controller: WeaponController = npc.get_node("%WeaponController")
		var attack_component: AttackComponent = npc.get_node(^"%AttackComponent")
		controller.apply_weapon_damage = true
		controller.apply_weapon_attack_rate = true
		add_child(npc)
		var animation_player: AnimationPlayer = npc.get_node(^"%AnimationPlayer")
		var reset: Animation = animation_player.get_animation(&"RESET")
		var bounds_track: int = reset.find_track(^"Rig_Medium/Skeleton3D/RightHandAttachment/WeaponSwingTrail:custom_aabb", Animation.TYPE_VALUE)
		var weapon_visual: WeaponVisual = npc.get_node(^"%WeaponVisual")
		var feedback: EntityDamageFeedback = npc.get_node(^"%EntityDamageFeedback")
		assert(weapon_visual.weapon_replaced.is_connected(feedback.refresh_meshes), "Weapon feedback missing in " + name)
		var trail: Trail3D = weapon_visual.swing_trail
		assert(trail and bounds_track >= 0, "Missing trail or bounds reset in " + name)
		assert(reset.track_get_key_value(bounds_track, 0) == AABB(), "Trail RESET must clear generated bounds in " + name)
		assert(controller.weapons.has(controller.equipped_weapon), "Weapon outside loadout in " + name)
		assert(randomize_weapon or controller.equipped_weapon == SWORD, "Expected first weapon in " + name)

		for weapon: WeaponAsset in [CLUB, AXE, SWORD, KATANA, AXE, CLUB]:
			controller.equip_weapon(weapon)
			var base: Attack = attack_component.attack
			var effective: Attack = attack_component.get_effective_attack()
			assert(effective.damage == maxi(1, roundi(base.damage * weapon.damage_multiplier)), "Wrong melee damage in " + name)
			assert(is_equal_approx(effective.rate, base.rate / weapon.attack_speed_multiplier), "Wrong attack rate in " + name)
			assert(weapon_visual.socket.get_child_count() == 1, "Weapon meshes accumulated in " + name)
			var mounted_weapon: Node3D = weapon_visual.socket.get_child(0)
			for mesh: MeshInstance3D in mounted_weapon.find_children("*", "MeshInstance3D", true, false):
				assert(mesh.material_overlay, "Equipped mesh missed damage feedback in " + name)
			var grip_basis: Basis = Basis(Vector3.UP, PI) if weapon in [AXE, KATANA] else Basis.IDENTITY
			assert(mounted_weapon.transform.is_equal_approx(Transform3D(grip_basis, Vector3.ZERO)), "Wrong weapon grip transform in " + name)
		for apply_damage: bool in [false, true]:
			for apply_rate: bool in [false, true]:
				controller.apply_weapon_damage = apply_damage
				controller.apply_weapon_attack_rate = apply_rate
				controller.equip_weapon(CLUB)
				var base: Attack = attack_component.attack
				var effective: Attack = attack_component.get_effective_attack()
				var damage: int = roundi(base.damage * CLUB.damage_multiplier) if apply_damage else base.damage
				var rate: float = base.rate / CLUB.attack_speed_multiplier if apply_rate else base.rate
				assert(effective.damage == damage and is_equal_approx(effective.rate, rate), "Wrong weapon modifiers in " + name)
		npc.free()
	print("Weapon controller test completed")


func _test_shared_definition() -> void:
	var first: HumanoidEnemy = HUMANOID.instantiate()
	var second: HumanoidEnemy = HUMANOID.instantiate()
	first.definition = BARBARIAN
	second.definition = BARBARIAN
	add_child(first)
	add_child(second)
	var first_attack: AttackComponent = first.get_node(^"%AttackComponent")
	var second_attack: AttackComponent = second.get_node(^"%AttackComponent")

	assert(first.health.current_health == BARBARIAN.health.max_health, "Definition health applied too late in " + name)
	assert(first.npc_movement_controller.get_speed() == BARBARIAN.movement.speed, "Definition movement missing in " + name)
	assert(first.ai_config == BARBARIAN.ai_config and first.goap_agent != second.goap_agent, "GOAP setup incorrect in " + name)
	assert(first.projectile_attack_component == null and second.projectile_attack_component == null, "Melee variant has ranged capability in " + name)
	var effective: Attack = first_attack.get_effective_attack()
	first.health.take_damage(effective)
	first_attack.start_cooldown()
	assert(first.health.current_health < second.health.current_health, "Enemy damage was shared in " + name)
	assert(not first_attack.can_attack() and second_attack.can_attack(), "Enemy cooldown was shared in " + name)
	assert(first_attack.attack != second_attack.attack, "Enemy attack stats were shared in " + name)
	first.free()
	second.free()


func _test_shield_loadout() -> void:
	var shipped: HumanoidEnemyDefinition = BARBARIAN
	assert(shipped.block_chance_percent > 0.0 and not shipped.shields.is_empty(), "Barbarians cannot block in " + name)
	assert(shipped.shield_chance_percent > 0.0 and shipped.shield_chance_percent < 100.0, "Barbarians no longer mix shields in " + name)
	var two_handed: WeaponAsset = SWORD.duplicate()
	two_handed.requires_both_hands = true
	assert(not _spawns_with_shield(SWORD, 0.0), "Zero chance equipped shield in " + name)
	assert(_spawns_with_shield(SWORD, 100.0), "Full chance left shield out in " + name)
	assert(not _spawns_with_shield(two_handed, 100.0), "Two-handed weapon left room for shield in " + name)


## Mounted shield, its damage overlay and block permission must agree
func _spawns_with_shield(weapon: WeaponAsset, chance_percent: float) -> bool:
	var definition: HumanoidEnemyDefinition = BARBARIAN.duplicate()
	definition.weapons = [weapon]
	definition.shield_chance_percent = chance_percent
	var npc: HumanoidEnemy = HUMANOID.instantiate()
	npc.definition = definition
	add_child(npc)
	var off_hand_visual: OffHandVisual = npc.get_node(^"%OffHandVisual")
	var guard: EnemyGuardController = npc.get_node(^"%GuardController")
	var mounted: bool = off_hand_visual.socket.get_child_count() == 1
	assert(guard.has_shield == mounted, "Block permission does not match held shield in " + name)
	for mesh: MeshInstance3D in off_hand_visual.socket.find_children("*", "MeshInstance3D", true, false):
		assert(mesh.material_overlay, "Held shield missed damage feedback in " + name)
	npc.free()
	return mounted
