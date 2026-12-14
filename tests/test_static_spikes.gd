extends ProjectTest

## Verifies contact damage and harmless faces on authored spike scenes

const ANIMATED_SPIKES: PackedScene = preload("uid://c6on7cp5w028m") # spikes.tscn
const BLOCK_UP: PackedScene = preload("uid://clrekg0fr42po") # spikeblock_up.tscn
const BLOCK_HORIZONTAL: PackedScene = preload("uid://id8asac3rerf") # spikeblock_double_horizontal.tscn
const BLOCK_VERTICAL: PackedScene = preload("uid://cuv1lyikchfj3") # spikeblock_double_vertical.tscn
const BLOCK_QUAD: PackedScene = preload("uid://c1eo2x6x37oa0") # spikeblock_quad.tscn
const BLOCK_OMNI: PackedScene = preload("uid://qlprpge3uugp") # spikeblock_omni.tscn
const FLOOR_SMALL: PackedScene = preload("uid://dd33nachh5lnr") # floor_spikes_2x2.tscn
const FLOOR_LARGE: PackedScene = preload("uid://c84gu3er5ft07") # floor_spikes_4x4.tscn
const BLOCK_FACES: Array[Vector3] = [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]
const CLEAR_POSITION: Vector3 = Vector3(10, 10, 10)


func run_tests() -> void:
	var exposed_faces: Dictionary[PackedScene, PackedVector3Array] = {
		BLOCK_UP: PackedVector3Array([Vector3.UP]),
		BLOCK_HORIZONTAL: PackedVector3Array([Vector3.LEFT, Vector3.RIGHT]),
		BLOCK_VERTICAL: PackedVector3Array([Vector3.UP, Vector3.DOWN]),
		BLOCK_QUAD: PackedVector3Array([Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT]),
		BLOCK_OMNI: PackedVector3Array(BLOCK_FACES),
	}
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	var animated: SpikeHazard = ANIMATED_SPIKES.instantiate()
	var spike_damage: int = animated.attack.damage
	assert(spike_damage == 20 and animated.hitbox_shape.disabled, "Animated spike defaults changed in " + name)
	animated.free()
	var target: Hurtbox = _create_target()

	for scene: PackedScene in exposed_faces:
		var hazard: StaticSpikeHazard = _add_hazard(scene)
		for face: Vector3 in BLOCK_FACES:
			var expected_damage: int = spike_damage if face in exposed_faces[scene] else 0
			await _check_contact(target, face * 1.5, expected_damage, hazard)
		hazard.free()

	var floor_small: StaticSpikeHazard = _add_hazard(FLOOR_SMALL)
	await _check_contact(target, Vector3(0, 0.75, 0), spike_damage, floor_small)
	await _check_contact(target, Vector3(0, 0.75, 0), spike_damage, floor_small)
	await _check_contact(target, Vector3(0, 0.25, 0), 0, floor_small)
	floor_small.free()

	var floor_large: StaticSpikeHazard = _add_hazard(FLOOR_LARGE)
	await _check_contact(target, Vector3(1.75, 0.75, 0), spike_damage, floor_large)
	await _check_contact(target, Vector3(1.75, 0.25, 0), 0, floor_large)
	floor_large.free()
	target.owner.free()
	get_tree().paused = was_paused


func _add_hazard(scene: PackedScene) -> StaticSpikeHazard:
	var hazard: StaticSpikeHazard = scene.instantiate()
	add_child(hazard)
	var hitbox: Hitbox = hazard.get_node(^"%Hitbox")
	assert(hitbox.get_attributed_actor() == hazard, "Hit source is incorrect for " + hazard.name + " in " + name)
	return hazard


func _create_target() -> Hurtbox:
	var target: Node3D = Node3D.new()
	var health: HealthComponent = HealthComponent.new()
	health.health = Health.new()
	health.health.max_health = 1000
	health.health.health_regen = 0.0
	health.health.invulnerability_duration = 0.0
	target.add_child(health)
	var hurtbox: Hurtbox = Hurtbox.new()
	hurtbox.health = health
	hurtbox.collision_layer = 0
	hurtbox.collision_mask = 32768
	hurtbox.position = CLEAR_POSITION
	target.add_child(hurtbox)
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = 0.05
	collision.shape = shape
	hurtbox.add_child(collision)
	hurtbox.owner = target
	add_child(target)
	return hurtbox


func _check_contact(target: Hurtbox, contact_position: Vector3, damage: int, hazard: StaticSpikeHazard) -> void:
	var health_before: int = target.health.current_health
	target.position = contact_position
	for frame: int in 3:
		await get_tree().physics_frame
	assert(target.health.current_health == health_before - damage, "Unexpected damage at %s from %s in %s" % [contact_position, hazard.name, name])
	target.position = CLEAR_POSITION
	for frame: int in 3:
		await get_tree().physics_frame
