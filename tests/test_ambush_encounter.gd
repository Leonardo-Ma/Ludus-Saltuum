extends ProjectTest

## Verifies ambush seals entry portals on controlled arrival and opens reward portals once every enemy is defeated or unlock timer ends

const PORTAL: PackedScene = preload("uid://c32lde0fr367t") # portal.tscn
const SKELETON: PackedScene = preload("uid://bgorq0jq10mcm") # skeleton.tscn
const CLEAR_POSITION: Vector3 = Vector3(0.0, 600.0, 0.0)
const ENEMY_SPACING: float = 3.0


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false

	var holder: Node3D = Node3D.new()
	holder.position = CLEAR_POSITION
	add_child(holder)

	var entry_portal: Portal = _add_portal_pair(holder)
	var reward_portal: Portal = _add_portal_pair(holder)
	var trigger_area: Area3D = Area3D.new()
	holder.add_child(trigger_area)
	var unlock_timer: Timer = Timer.new()
	unlock_timer.one_shot = true
	holder.add_child(unlock_timer)

	var first_enemy: AggressiveEntity = _create_enemy(0)
	var second_enemy: AggressiveEntity = _create_enemy(1)

	var encounter: AmbushEncounter = AmbushEncounter.new()
	encounter.trigger_area = trigger_area
	encounter.unlock_timer = unlock_timer
	encounter.sealed_portals.assign([entry_portal, entry_portal.linked_portal])
	encounter.reward_portals.assign([reward_portal, reward_portal.linked_portal])
	encounter.enemies.assign([first_enemy, second_enemy])
	# Entering before enemies forces binding to wait until their health exists
	holder.add_child(encounter)
	holder.add_child(first_enemy)
	holder.add_child(second_enemy)
	await get_tree().process_frame

	# Bodies stay outside tree so only emitted signals reach encounter
	var controlled: CharacterBody3D = CharacterBody3D.new()
	controlled.add_to_group(Groups.CONTROLLED)
	var bystander: CharacterBody3D = CharacterBody3D.new()

	_test_initial_state(encounter)
	_test_seal(encounter, controlled, bystander)
	_test_reward_portals(encounter, first_enemy, second_enemy)
	_test_unlock_timeout(encounter, second_enemy)

	holder.free()
	controlled.free()
	bystander.free()
	get_tree().paused = was_paused
	print("Ambush encounter test completed.")


func _add_portal_pair(holder: Node3D) -> Portal:
	var portal: Portal = PORTAL.instantiate()
	var linked: Portal = PORTAL.instantiate()
	portal.linked_portal = linked
	linked.linked_portal = portal
	holder.add_child(portal)
	holder.add_child(linked)
	return portal


## Disabled so AI and gravity stay idle while health signals still fire
func _create_enemy(index: int) -> AggressiveEntity:
	var enemy: AggressiveEntity = SKELETON.instantiate()
	enemy.position = Vector3(ENEMY_SPACING * index, 0.0, 0.0)
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	return enemy


func _test_initial_state(encounter: AmbushEncounter) -> void:
	assert(_all_disabled(encounter.reward_portals), "Reward portals opened while enemies alive in " + name)
	assert(_none_disabled(encounter.sealed_portals), "Entry portals sealed before arrival in " + name)
	assert(encounter.unlock_timer.is_stopped(), "Unlock timer started before arrival in " + name)


func _test_seal(encounter: AmbushEncounter, controlled: CharacterBody3D, bystander: CharacterBody3D) -> void:
	encounter.trigger_area.body_entered.emit(bystander)
	assert(_none_disabled(encounter.sealed_portals), "Uncontrolled body sealed entry portals in " + name)
	assert(encounter.unlock_timer.is_stopped(), "Uncontrolled body started unlock timer in " + name)

	encounter.trigger_area.body_entered.emit(controlled)
	assert(_all_disabled(encounter.sealed_portals), "Controlled arrival did not seal entry portals in " + name)
	assert(not encounter.unlock_timer.is_stopped(), "Controlled arrival did not start unlock timer in " + name)


func _test_reward_portals(encounter: AmbushEncounter, first_enemy: AggressiveEntity, second_enemy: AggressiveEntity) -> void:
	first_enemy.health.current_health = 0
	assert(_all_disabled(encounter.reward_portals), "Reward portals opened with enemy alive in " + name)

	second_enemy.health.current_health = 0
	assert(_none_disabled(encounter.reward_portals), "Reward portals stayed closed after clear in " + name)
	assert(_all_disabled(encounter.sealed_portals), "Entry portals reopened after clear in " + name)

	second_enemy.health.reset()
	assert(_all_disabled(encounter.reward_portals), "Revived enemy did not close reward portals in " + name)

	# Generated enemies free themselves after death animation, later updates must skip them
	first_enemy.free()
	second_enemy.health.current_health = 0
	assert(_none_disabled(encounter.reward_portals), "Freed enemy blocked reward portals in " + name)


## Timeout emitted directly so test does not wait for real timer
func _test_unlock_timeout(encounter: AmbushEncounter, survivor: AggressiveEntity) -> void:
	survivor.health.reset()
	assert(_all_disabled(encounter.reward_portals), "Revived survivor did not close reward portals in " + name)

	encounter.unlock_timer.stop()
	encounter.unlock_timer.timeout.emit()
	assert(_none_disabled(encounter.reward_portals), "Unlock timeout did not open reward portals in " + name)
	assert(_all_disabled(encounter.sealed_portals), "Unlock timeout reopened entry portals in " + name)

	survivor.health.current_health = 1
	assert(_none_disabled(encounter.reward_portals), "Health change closed reward portals after timeout in " + name)


func _all_disabled(portals: Array[Portal]) -> bool:
	return portals.all(
		func(portal: Portal) -> bool:
			return portal.is_disabled,
	)


func _none_disabled(portals: Array[Portal]) -> bool:
	return not portals.any(
		func(portal: Portal) -> bool:
			return portal.is_disabled,
	)
