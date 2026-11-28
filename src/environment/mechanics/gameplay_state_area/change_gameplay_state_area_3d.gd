class_name ChangeGameplayStateArea3D
extends Area3D

## Requests gameplay mode for each body overlapping this zone

@export var target_gameplay_mode: GameplayStateManager.GameplayMode
## Higher priority wins between zones, with lower gameplay mode enum value breaking ties
@export var mode_priority: int = 0

@export var collision_shape_3d: CollisionShape3D


func _ready() -> void:
	assert(collision_shape_3d and collision_shape_3d.shape, "Add a collision shape as child of " + name)
	assert(collision_shape_3d.owner != self, "Collision shape must be added as child of an instance of " + name + ". Not in the parent class")
	assert(collision_shape_3d in get_children(), "Add a collision shape as child of " + name)

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _exit_tree() -> void:
	GameplayStateManager.release_area(self)


func _on_body_entered(body: Node3D) -> void:
	GameplayStateManager.request_area_mode(self, body, target_gameplay_mode, mode_priority)


func _on_body_exited(body: Node3D) -> void:
	GameplayStateManager.release_area_mode(self, body)
