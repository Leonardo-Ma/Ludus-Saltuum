class_name ChunkSeam
extends RefCounted

## Rules both sides of chunk seam follow, so any exit fits any entrance [br]
## Seam space has its origin at trigger and +Z along travel, next EntranceTrigger is snapped onto previous ExitTrigger

## World and World Object layers
const SOLID_LAYERS: int = 1 | 8

#region Clearance
## Solids of previous chunk end before this Z, solids of next chunk start after ENTRANCE_START
const EXIT_END: float = -2.5
const ENTRANCE_START: float = -2.4
## Side routes this far below trigger may reach under seam up to DEEP_SEAM
const DEEP_HEIGHT: float = -15.0
const DEEP_SEAM: float = 6.0
## Highest exit plus jump height and player height
const AIR_HEIGHT: float = 3.5
#endregion

#region Walkable edges
const EXIT_EDGE_START: float = -5.0
const EXIT_LOWEST: float = -5.0
const EXIT_HIGHEST: float = -0.5
## Exit edge above FAR_EXIT_LOWEST may be farther, landing is level or lower from there
const FAR_EXIT_EDGE_START: float = -7.5
const FAR_EXIT_LOWEST: float = -2.5
const ENTRANCE_EDGE_END: float = -0.5
const ENTRANCE_LOWEST: float = -7.0
const ENTRANCE_HIGHEST: float = -3.0
## Ground every entrance offers from Z 0, to each side of center line and up to this Z
const LANDING_HALF_WIDTH: float = 1.5
const LANDING_END: float = 3.0
#endregion

const PLATFORM_THICKNESS: float = 1.0


## Platform whose top spans given seam space rectangle, X and Z edges as in [Rect2]
static func create_platform(top: Rect2, height: float) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(top.size.x, PLATFORM_THICKNESS, top.size.y)
	collision.shape = shape
	body.add_child(collision)
	var center: Vector2 = top.get_center()
	body.position = Vector3(center.x, height - PLATFORM_THICKNESS / 2.0, center.y)
	return body


## Highest and farthest landing any entrance may have
static func create_far_landing() -> StaticBody3D:
	return _create_landing(ENTRANCE_EDGE_END, ENTRANCE_HIGHEST)


## Lowest and nearest landing any entrance may have
static func create_near_landing() -> StaticBody3D:
	return _create_landing(ENTRANCE_START, ENTRANCE_LOWEST)


static func _create_landing(edge: float, height: float) -> StaticBody3D:
	return create_platform(Rect2(-LANDING_HALF_WIDTH, edge, LANDING_HALF_WIDTH * 2.0, LANDING_END - edge), height)


#region Special exits
## Exit that needs level mechanic, so test_chunk_special_exits.gd plays it instead of checking takeoff edge
class SpecialExit extends RefCounted:
	var scene: PackedScene
	## Player position before mechanic, in seam space
	var start: Vector3
	## Player only rises until this height, in seam space
	var steer_height: float


	func _init(p_scene: PackedScene, p_start: Vector3, p_steer_height: float = -INF) -> void:
		scene = p_scene
		start = p_start
		steer_height = p_steer_height


## Only list of special exits, chunk missing here must pass normal takeoff rules
static func create_special_exits() -> Array[SpecialExit]:
	return [
		SpecialExit.new(preload("uid://c6bmfoen5hhbk"), Vector3(2.0, -1.5, -22.7)), # 29_low_gravity_space.tscn, long jump from last planet
		SpecialExit.new(preload("uid://c4lq8w2orbt1x"), Vector3(10.5, -3.3, -16.9)), # 51_launch_orbit.tscn, launch pad
		SpecialExit.new(preload("uid://dfe7hupdr4ft2"), Vector3(-2.0, -10.0, -24.9), 1.0), # 52_feather_updraft.tscn, wind column
	]


static func is_special_exit(scene: PackedScene) -> bool:
	return create_special_exits().any(
		func(exit: SpecialExit) -> bool:
			return exit.scene == scene,
	)
#endregion
