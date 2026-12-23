extends ProjectTest

## Verifies reachability follows navigation layers of NPC agent instead of engine default layer

const FROG: PackedScene = preload("uid://0i5jvhp65sfl") # frog.tscn
const TARGET: Vector3 = Vector3(4.0, 0.0, 0.0)
const START: Vector3 = Vector3(-4.0, 0.0, 0.0)
const DEFAULT_LAYER: int = 1
const NPC_LAYER: int = 2
## Navigation map applies region changes asynchronously
const MAX_SYNC_STEPS: int = 60


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	var home: NavigationRegion3D = _add_region(-11.0, 0.0)
	var neighbor: NavigationRegion3D = _add_region(0.0, 11.0)
	var npc: MonsterEnemy = FROG.instantiate()
	npc.position = START
	add_child(npc)
	npc.set_physics_process(false)
	var agent: NavigationAgent3D = npc.get_node(^"%NavigationAgent3D")
	agent.navigation_layers = NPC_LAYER

	for run: int in 2:
		assert(await _settles_to(npc, true), "Navmesh on NPC layer was unreachable in " + name)
		neighbor.navigation_layers = DEFAULT_LAYER
		assert(await _settles_to(npc, false), "Navmesh outside NPC layer was reachable in " + name)
		neighbor.navigation_layers = NPC_LAYER

	npc.free()
	home.free()
	neighbor.free()
	get_tree().paused = was_paused
	print("NPC reach test completed")


func _add_region(from_x: float, to_x: float) -> NavigationRegion3D:
	var nav_mesh: NavigationMesh = NavigationMesh.new()
	nav_mesh.vertices = PackedVector3Array([Vector3(from_x, 0, -11), Vector3(to_x, 0, -11), Vector3(to_x, 0, 11), Vector3(from_x, 0, 11)])
	nav_mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region: NavigationRegion3D = NavigationRegion3D.new()
	region.navigation_mesh = nav_mesh
	region.navigation_layers = NPC_LAYER
	add_child(region)
	return region


func _settles_to(npc: MonsterEnemy, reachable: bool) -> bool:
	# Unsynchronized map reports every target as reachable
	var map: RID = npc.get_world_3d().navigation_map
	for step: int in MAX_SYNC_STEPS:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and npc.npc_movement_controller.can_reach(TARGET) == reachable:
			return true
	return false
