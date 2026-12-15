class_name PortalController
extends Node

## TODO Consider moving this to be instantiated by portal logic instead of being a player controller
## Repeat teleports are blocked by per body cooldown on both portals, see Portal.start_cooldown


func begin_portal_transition(destination: Portal, actor: Node3D) -> void:
	actor.global_position = destination.global_position
	actor.global_rotation_degrees.y = destination.global_rotation_degrees.y

	if actor is RigidBody3D:
		actor.linear_velocity = Vector3.ZERO
