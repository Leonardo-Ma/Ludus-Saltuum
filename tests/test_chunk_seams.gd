extends ProjectTest

## Checks each catalog chunk alone against ChunkSeam rules, then proves with real player that hardest allowed jump is possible

const CHUNK_CATALOG: ChunkCatalog = preload("uid://dwe2glcvgdfgs")
const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn

const REGION_REACH: float = 300.0
const SCAN_STEP: float = 0.05
const SCAN_REACH: float = 12.0
const RAY_TOP: float = 6.0
const RAY_BOTTOM: float = -14.0
## Rays pass ceilings and platforms stacked above ground
const MAX_RAY_HITS: int = 8
## Center line is sampled on both sides, tiles may meet exactly at X 0
const CENTER_OFFSETS: Array[float] = [-0.1, 0.1]
## Keeps player shape above slopes when testing free space
const GROUND_MARGIN: float = 0.3
const LANDING_STEP: float = 0.25
const MOVER_SAMPLES: Array[float] = [0.5, 1.0]
## Distance before edge where player already jumps
const EARLY_TAKEOFF: float = 1.0
const RUN_UP: float = 5.0
const MAX_JUMP_TICKS: int = 240

var _failures: PackedStringArray = []
var _space: PhysicsDirectSpaceState3D
var _player_shape: CylinderShape3D
var _player_shape_offset: Vector3
var _floor_alignment: float
var _overlap: PhysicsIntersectShapeResult3D = PhysicsIntersectShapeResult3D.new()
var _ray_hit: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	_space = get_viewport().find_world_3d().direct_space_state
	_overlap.max_intersections = 1
	_read_player_body()
	for scene: PackedScene in CHUNK_CATALOG.chunks:
		await _check_chunk(scene)
	assert(_failures.is_empty(), "Chunk seams break ChunkSeam rules in %s:\n%s" % [name, "\n".join(_failures)])
	await _test_hardest_jump(ChunkSeam.EXIT_EDGE_START, ChunkSeam.EXIT_LOWEST)
	await _test_hardest_jump(ChunkSeam.FAR_EXIT_EDGE_START, ChunkSeam.FAR_EXIT_LOWEST)
	MusicController.set_direction_enabled(true)
	print("Chunk seams test completed")


func _read_player_body() -> void:
	var player: PlayerEntity = PLAYER.instantiate()
	var collision: CollisionShape3D = player.get_node(^"%CollisionShape3D")
	_player_shape = collision.shape
	_player_shape_offset = collision.position
	_floor_alignment = cos(player.floor_max_angle)
	player.free()


#region Chunk checks
func _check_chunk(scene: PackedScene) -> void:
	var instance_id: StringName = AuthoredEntityId.generate()
	var chunk: LevelChunk = WorldInstance.instantiate(scene, instance_id)
	add_child(chunk)
	await _wait_ticks(2)
	var scene_name: String = scene.resource_path.get_file()
	var exit: Transform3D = chunk.exit_trigger.global_transform.orthonormalized()
	var entrance: Transform3D = chunk.entrance_trigger.global_transform.orthonormalized()

	_check_clearance(scene_name, exit, entrance)
	_check_landing(scene_name, entrance)
	# Ridden platforms stop at path end, so exit ground is checked with movers there
	var movers: Array[MovingComponent] = _take_movers(chunk)
	if not movers.is_empty():
		for progress: float in MOVER_SAMPLES:
			await _place_movers(movers, progress)
			_check_clearance(scene_name, exit, entrance)
	if not ChunkSeam.is_special_exit(scene):
		_check_takeoff(scene_name, exit, chunk)

	remove_child(chunk)
	chunk.queue_free()
	WorldSaveController.discard_instance_states(instance_id)


func _check_clearance(scene_name: String, exit: Transform3D, entrance: Transform3D) -> void:
	for deep: bool in [false, true]:
		var bottom: float = -REGION_REACH if deep else ChunkSeam.DEEP_HEIGHT
		var top: float = ChunkSeam.DEEP_HEIGHT if deep else REGION_REACH
		var exit_end: float = ChunkSeam.DEEP_SEAM if deep else ChunkSeam.EXIT_END
		var entrance_start: float = exit_end + ChunkSeam.ENTRANCE_START - ChunkSeam.EXIT_END
		var solid: String = _find_solid(exit, Vector3(-REGION_REACH, bottom, exit_end), Vector3(REGION_REACH, top, exit_end + REGION_REACH))
		_expect(solid.is_empty(), scene_name, "exit: %s goes past Z %.1f" % [solid, exit_end])
		solid = _find_solid(entrance, Vector3(-REGION_REACH, bottom, entrance_start - REGION_REACH), Vector3(REGION_REACH, top, entrance_start))
		_expect(solid.is_empty(), scene_name, "entrance: %s starts before Z %.1f" % [solid, entrance_start])


func _check_takeoff(scene_name: String, exit: Transform3D, chunk: LevelChunk) -> void:
	var edge: Vector2 = _find_edge(exit, ChunkSeam.EXIT_END, ChunkSeam.EXIT_EDGE_START, ChunkSeam.EXIT_LOWEST, ChunkSeam.EXIT_HIGHEST)
	if not edge.is_finite():
		edge = _find_edge(exit, ChunkSeam.EXIT_EDGE_START, ChunkSeam.FAR_EXIT_EDGE_START, ChunkSeam.FAR_EXIT_LOWEST, ChunkSeam.EXIT_HIGHEST)
	if not edge.is_finite():
		var nearest: Vector2 = _find_edge(exit, SCAN_REACH, -SCAN_REACH, RAY_BOTTOM, RAY_TOP)
		_expect(
			false,
			scene_name,
			"exit: takeoff edge at (Z, Y) %.2v, allowed Z %.1f to %.1f and Y %.1f to %.1f, or Z from %.1f when Y is over %.1f"
			% [
				nearest,
				ChunkSeam.EXIT_EDGE_START,
				ChunkSeam.EXIT_END,
				ChunkSeam.EXIT_LOWEST,
				ChunkSeam.EXIT_HIGHEST,
				ChunkSeam.FAR_EXIT_EDGE_START,
				ChunkSeam.FAR_EXIT_LOWEST,
			],
		)
		return
	_check_air(scene_name, "exit", exit, edge.y, edge.x + SCAN_STEP, ChunkSeam.ENTRANCE_START)
	var takeoff: Vector3 = exit * Vector3(0.0, edge.y, edge.x)
	for node: Node in chunk.find_children("*", "", true, false):
		if node is GravityField:
			_expect(not _is_heavy_at(node, takeoff), scene_name, "exit: %s makes takeoff jump lower" % node.name)


func _check_landing(scene_name: String, entrance: Transform3D) -> void:
	var edge: Vector2 = _find_edge(
		entrance,
		ChunkSeam.ENTRANCE_START,
		ChunkSeam.ENTRANCE_EDGE_END,
		ChunkSeam.ENTRANCE_LOWEST,
		ChunkSeam.ENTRANCE_HIGHEST,
	)
	if not edge.is_finite():
		var nearest: Vector2 = _find_edge(entrance, -SCAN_REACH, SCAN_REACH, RAY_BOTTOM, RAY_TOP)
		_expect(
			false,
			scene_name,
			"entrance: landing edge at (Z, Y) %.2v, allowed Z %.1f to %.1f and Y %.1f to %.1f"
			% [nearest, ChunkSeam.ENTRANCE_START, ChunkSeam.ENTRANCE_EDGE_END, ChunkSeam.ENTRANCE_LOWEST, ChunkSeam.ENTRANCE_HIGHEST],
		)
		return
	_check_air(scene_name, "entrance", entrance, edge.y, ChunkSeam.EXIT_END, edge.x)
	for step: int in range(roundi(ChunkSeam.LANDING_END / LANDING_STEP) + 1):
		var z: float = step * LANDING_STEP
		for x: float in [-ChunkSeam.LANDING_HALF_WIDTH, CENTER_OFFSETS[0], ChunkSeam.LANDING_HALF_WIDTH]:
			var heights: PackedFloat32Array = _find_ground(entrance, x, z, ChunkSeam.ENTRANCE_LOWEST, 0.0)
			_expect(not heights.is_empty(), scene_name, "entrance: no ground to land or respawn on at X %.1f Z %.2f" % [x, z])
	_expect(_fits_player(entrance.origin), scene_name, "entrance: respawn point is inside solid")


func _check_air(scene_name: String, side: String, seam: Transform3D, ground: float, from_z: float, to_z: float) -> void:
	var radius: float = _player_shape.radius
	var solid: String = _find_solid(seam, Vector3(-radius, ground + GROUND_MARGIN, from_z), Vector3(radius, ChunkSeam.AIR_HEIGHT, to_z))
	_expect(solid.is_empty(), scene_name, "%s: %s blocks jump" % [side, solid])


func _is_heavy_at(field: GravityField, point: Vector3) -> bool:
	var normal_gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	if field.gravity_override <= normal_gravity:
		return false
	var collision: CollisionShape3D = field.collision_shape_3d
	return collision.shape.get_debug_mesh().get_aabb().has_point(collision.global_transform.affine_inverse() * point)


func _expect(passed: bool, scene_name: String, problem: String) -> void:
	var failure: String = "%s %s" % [scene_name, problem]
	if not passed and not _failures.has(failure):
		_failures.append(failure)
#endregion


#region Moving platforms
func _take_movers(chunk: LevelChunk) -> Array[MovingComponent]:
	var movers: Array[MovingComponent] = []
	for node: Node in chunk.find_children("*", "", true, false):
		if node is MovingComponent:
			var mover: MovingComponent = node
			mover.set_physics_process(false)
			movers.append(mover)
	return movers


func _place_movers(movers: Array[MovingComponent], progress: float) -> void:
	for mover: MovingComponent in movers:
		mover._current_progress = mover.path.curve.get_baked_length() * progress
		mover._apply_path_position()
	await _wait_ticks(2)
#endregion


#region Space queries in seam space
## Returns name of one solid inside box, empty when box is free
func _find_solid(seam: Transform3D, from: Vector3, to: Vector3) -> String:
	if to.z <= from.z or to.y <= from.y:
		return ""
	var box: BoxShape3D = BoxShape3D.new()
	box.size = to - from
	return _find_overlap(box, seam.translated_local((from + to) / 2.0))


func _fits_player(feet: Vector3) -> bool:
	return _find_overlap(_player_shape, Transform3D(Basis.IDENTITY, feet + _player_shape_offset)).is_empty()


func _find_overlap(shape: Shape3D, at: Transform3D) -> String:
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = at
	query.collision_mask = ChunkSeam.SOLID_LAYERS
	if not _space.intersect_shape_into(query, _overlap):
		return ""
	var solid: Node = _overlap.get_collider(0)
	return solid.name


## Returns (Z, Y) of first walkable ground on center line going from one Z to other, not finite when there is none
func _find_edge(seam: Transform3D, from_z: float, to_z: float, lowest: float, highest: float) -> Vector2:
	var steps: int = roundi(absf(to_z - from_z) / SCAN_STEP)
	for step: int in range(steps + 1):
		var z: float = move_toward(from_z, to_z, step * SCAN_STEP)
		var left: PackedFloat32Array = _find_ground(seam, CENTER_OFFSETS[0], z, lowest, highest)
		var right: PackedFloat32Array = _find_ground(seam, CENTER_OFFSETS[1], z, lowest, highest)
		if not left.is_empty() and not right.is_empty():
			return Vector2(z, maxf(left[0], right[0]))
	return Vector2.INF


## Returns heights where player can stand, highest first
func _find_ground(seam: Transform3D, x: float, z: float, lowest: float, highest: float) -> PackedFloat32Array:
	var heights: PackedFloat32Array = []
	var from_y: float = RAY_TOP
	for hit: int in MAX_RAY_HITS:
		var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			seam * Vector3(x, from_y, z),
			seam * Vector3(x, RAY_BOTTOM, z),
			ChunkSeam.SOLID_LAYERS,
		)
		ray.hit_back_faces = false
		if not _space.intersect_ray_into(ray, _ray_hit):
			break
		var ground: Vector3 = _ray_hit.position
		var height: float = (seam.affine_inverse() * ground).y
		if (_ray_hit.normal.y >= _floor_alignment and height >= lowest and height <= highest and _fits_player(ground + Vector3.UP * GROUND_MARGIN)):
			heights.append(height)
		from_y = height - SCAN_STEP
	return heights
#endregion


#region Hardest jump
## Fails once speed, jump or gravity change enough to make ChunkSeam limits impossible
func _test_hardest_jump(edge: float, height: float) -> void:
	var was_paused: bool = get_tree().paused
	var start_z: float = edge - RUN_UP
	var takeoff: StaticBody3D = ChunkSeam.create_platform(Rect2(-1.0, start_z - 1.0, 2.0, RUN_UP + 1.0), height)
	var landing: StaticBody3D = ChunkSeam.create_far_landing()
	add_child(takeoff)
	add_child(landing)
	var player: PlayerEntity = PLAYER.instantiate()
	# Input is camera relative and camera follows player, which faces +Z without rotation
	player.position = Vector3(0.0, height, start_z)
	add_child(player)
	ApplicationStateManager.request_play_from_save()
	await _wait_ticks(10)

	var movement: PlayerMovementComponent = player.get_node(^"%MovementComponent")
	Input.action_press(InputActions.MOVE_FORWARD)
	for tick: int in MAX_JUMP_TICKS:
		if player.position.z >= edge - EARLY_TAKEOFF:
			break
		await get_tree().physics_frame
	movement.jump(movement.get_jump_velocity())
	await _wait_ticks(2)
	for tick: int in MAX_JUMP_TICKS:
		if player.is_on_floor() or player.position.y < ChunkSeam.EXIT_LOWEST:
			break
		await get_tree().physics_frame
	Input.action_release(InputActions.MOVE_FORWARD)
	var landing_position: Vector3 = player.position
	var landed: bool = player.is_on_floor() and landing_position.z > ChunkSeam.ENTRANCE_START

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	player.queue_free()
	takeoff.queue_free()
	landing.queue_free()
	assert(landed, "Hardest jump allowed by ChunkSeam is impossible, player ended at %.2v in %s" % [landing_position, name])
#endregion


func _wait_ticks(count: int) -> void:
	for tick: int in range(count):
		await get_tree().physics_frame
