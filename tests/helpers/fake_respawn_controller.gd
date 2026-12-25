class_name FakeRespawnController
extends RespawnController

## Scriptable respawn contract for bodies outside scene tree, records requests instead of moving body

var player: PlayerEntity
var respawning: bool = false
var recoverable: bool = true
var respawn_transform: Transform3D = Transform3D.IDENTITY
var requested_transforms: Array[Transform3D] = []


## Adds fake as unique RespawnController of body
static func attach_to(body: Node3D, body_player: PlayerEntity) -> FakeRespawnController:
	var fake: FakeRespawnController = FakeRespawnController.new()
	fake.name = "RespawnController"
	fake.player = body_player
	body.add_child(fake)
	fake.owner = body
	fake.unique_name_in_owner = true
	return fake


func respawn(_delay: float, target_transform: Transform3D) -> void:
	requested_transforms.append(target_transform)


func can_recover() -> bool:
	return recoverable and not respawning


func is_respawning() -> bool:
	return respawning


func get_player() -> PlayerEntity:
	return player


func get_respawn_transform() -> Transform3D:
	return respawn_transform


func _on_started() -> void:
	pass


func _on_arrived(_target_transform: Transform3D) -> void:
	pass


func _on_finished() -> void:
	pass
