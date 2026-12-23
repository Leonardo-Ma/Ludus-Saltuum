extends ProjectTest

## Verifies ghost trails outlive their entity only until faded and pickups respawn on gameplay time

const FROG: PackedScene = preload("uid://0i5jvhp65sfl") # frog.tscn
const SPEED_UP: PackedScene = preload("uid://cvcxve456vw1e") # speed_up.tscn
const EFFECT_SECONDS: float = 0.1
const WAIT_SECONDS: float = 0.4


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	await _test_ghost_after_entity()
	await _test_pickup_respawn()
	get_tree().paused = was_paused
	print("Transient effects test completed")


func _test_ghost_after_entity() -> void:
	var host: Node3D = Node3D.new()
	add_child(host)
	var entity: MonsterEnemy = FROG.instantiate()
	host.add_child(entity)
	var effects: VFXController = entity.get_node(^"%VFXController")
	for trail: int in 2:
		effects.spawn_ghost_trail(EFFECT_SECONDS)
	entity.free()
	assert(host.get_child_count() == 2, "Ghosts did not outlive entity in " + name)
	await get_tree().create_timer(WAIT_SECONDS).timeout
	assert(host.get_child_count() == 0, "Ghost never faded after its entity was freed in " + name)
	host.free()


func _test_pickup_respawn() -> void:
	var pickup: Collectible = SPEED_UP.instantiate()
	pickup.respawn_delay = EFFECT_SECONDS
	add_child(pickup)
	for run: int in 2:
		pickup._respawn_collectible()
		get_tree().paused = true
		await get_tree().create_timer(WAIT_SECONDS).timeout
		assert(not pickup.visible, "Pickup respawned while paused in " + name)
		get_tree().paused = false
		await get_tree().create_timer(WAIT_SECONDS).timeout
		assert(pickup.visible, "Pickup did not respawn after pause in " + name)
	pickup.free()
