extends ProjectTest

## Verifies hazard stays active until last tracked body leaves, including bodies that left Groups.CONTROLLED

const ANIMATED_SPIKES: PackedScene = preload("uid://c6on7cp5w028m") # spikes.tscn
const CLEAR_POSITION: Vector3 = Vector3(0.0, 500.0, 0.0)


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false

	var hazard: SpikeHazard = ANIMATED_SPIKES.instantiate()
	hazard.position = CLEAR_POSITION
	add_child(hazard)
	var transitions: Dictionary[StringName, int] = { &"activate": 0, &"deactivate": 0 }
	hazard.activate.connect(
		func() -> void:
			transitions[&"activate"] += 1,
	)
	hazard.deactivate.connect(
		func() -> void:
			transitions[&"deactivate"] += 1,
	)

	# Bodies stay outside tree so only emitted signals reach hazard
	var controlled: CharacterBody3D = CharacterBody3D.new()
	controlled.add_to_group(Groups.CONTROLLED)
	var enemy: CharacterBody3D = CharacterBody3D.new()
	enemy.add_to_group(Groups.ENEMIES)
	var bystander: CharacterBody3D = CharacterBody3D.new()

	hazard.body_entered.emit(bystander)
	await get_tree().process_frame
	assert(transitions[&"activate"] == 0 and hazard.hitbox_shape.disabled, "Ungrouped body activated hazard in " + name)

	hazard.body_entered.emit(controlled)
	hazard.body_entered.emit(enemy)
	hazard.body_entered.emit(controlled)
	await get_tree().process_frame
	assert(transitions[&"activate"] == 1 and not hazard.hitbox_shape.disabled, "Hazard did not activate once for two bodies in " + name)

	# Entering vehicle removes group while still inside
	controlled.remove_from_group(Groups.CONTROLLED)
	hazard.body_exited.emit(controlled)
	await get_tree().process_frame
	assert(transitions[&"deactivate"] == 0 and not hazard.hitbox_shape.disabled, "Hazard turned off while a body was still inside in " + name)

	hazard.body_exited.emit(bystander)
	await get_tree().process_frame
	assert(transitions[&"deactivate"] == 0 and not hazard.hitbox_shape.disabled, "Untracked exit turned hazard off in " + name)

	hazard.body_exited.emit(enemy)
	await get_tree().process_frame
	assert(transitions[&"deactivate"] == 1 and hazard.hitbox_shape.disabled, "Hazard stayed on after last body left in " + name)

	controlled.add_to_group(Groups.CONTROLLED)
	hazard.body_entered.emit(controlled)
	await get_tree().process_frame
	assert(transitions[&"activate"] == 2 and not hazard.hitbox_shape.disabled, "Hazard did not reactivate on later entry in " + name)

	hazard.free()
	controlled.free()
	enemy.free()
	bystander.free()
	get_tree().paused = was_paused
	print("Hazard test completed.")
