extends ProjectTest

## Verifies portals teleport only on front to back plane crossing and keep one cooldown per body

const PORTAL_SCENE: PackedScene = preload("uid://c32lde0fr367t") # portal.tscn
const ENTRANCE_POSITION: Vector3 = Vector3(0.0, 300.0, 0.0)
const DESTINATION_POSITION: Vector3 = Vector3(20.0, 300.0, 0.0)
const COOLDOWN: float = 0.25
const FRONT: Vector3 = Vector3(0.0, 0.0, 0.5)
const BACK: Vector3 = Vector3(0.0, 0.0, -0.5)

var _entrance: Portal
var _destination: Portal


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_add_portals()
	var first: CharacterBody3D = _create_body()
	var second: CharacterBody3D = _create_body()

	await _enter_entrance(first, FRONT)
	assert(not _is_at_destination(first), "Entering from front teleported without crossing in " + name)

	await _move_through_entrance(first, BACK)
	assert(_is_at_destination(first), "Front to back crossing did not teleport in " + name)
	assert(_entrance.is_on_cooldown(first) and _destination.is_on_cooldown(first), "Teleport did not cool down both portals in " + name)
	assert(not _entrance.is_on_cooldown(second), "Cooldown leaked to another body in " + name)

	await _enter_entrance(second, FRONT)
	await _move_through_entrance(second, BACK)
	assert(_is_at_destination(second), "Another body's cooldown blocked teleport in " + name)

	await _enter_entrance(first, FRONT)
	await _move_through_entrance(first, BACK)
	assert(not _is_at_destination(first), "Body on cooldown teleported again in " + name)

	await get_tree().create_timer(COOLDOWN + 0.1, false, true).timeout
	assert(not _entrance.is_on_cooldown(first) and not _destination.is_on_cooldown(first), "Cooldown did not expire in " + name)

	await _enter_entrance(first, BACK)
	await _move_through_entrance(first, FRONT)
	assert(not _is_at_destination(first), "Back to front crossing teleported in " + name)

	# Entering vehicle removes group while inside, exit must still stop tracking
	first.remove_from_group(Groups.CONTROLLED)
	_entrance.body_exited.emit(first)
	await _move_through_entrance(first, BACK)
	assert(not _is_at_destination(first), "Body kept tracked after exiting without Groups.CONTROLLED in " + name)

	_entrance.free()
	_destination.free()
	first.free()
	second.free()
	get_tree().paused = was_paused
	print("Portal test completed.")


func _add_portals() -> void:
	_entrance = PORTAL_SCENE.instantiate()
	_destination = PORTAL_SCENE.instantiate()
	_entrance.position = ENTRANCE_POSITION
	_destination.position = DESTINATION_POSITION
	_entrance.linked_portal = _destination
	_destination.linked_portal = _entrance
	_entrance.cooldown_duration_seconds = COOLDOWN
	_destination.cooldown_duration_seconds = COOLDOWN
	add_child(_entrance)
	add_child(_destination)


## Body layer does not match portal mask, so only emitted signals reach portals
func _create_body() -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()
	body.add_to_group(Groups.CONTROLLED)
	var controller: PortalController = PortalController.new()
	controller.name = "PortalController"
	body.add_child(controller)
	controller.owner = body
	controller.unique_name_in_owner = true
	add_child(body)
	return body


func _enter_entrance(body: CharacterBody3D, offset: Vector3) -> void:
	body.global_position = _entrance.global_position + offset
	_entrance.body_entered.emit(body)
	await _step_physics()


func _move_through_entrance(body: CharacterBody3D, offset: Vector3) -> void:
	body.global_position = _entrance.global_position + offset
	await _step_physics()


func _step_physics() -> void:
	for step: int in range(2):
		await get_tree().physics_frame


func _is_at_destination(body: CharacterBody3D) -> bool:
	return body.global_position.is_equal_approx(_destination.global_position)
