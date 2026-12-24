@abstract class_name ProjectTest
extends Node


@abstract func run_tests() -> void


## Creates a live shape-less contact probe for tests that emit area_entered directly
func create_contact_probe(source: Node3D) -> Hitbox:
	var host: Node3D = Node3D.new()
	var probe: Hitbox = Hitbox.new()
	probe.collision_layer = 32768
	probe.collision_mask = 0
	probe.monitoring = false
	probe.monitorable = false
	probe.source_override = source
	host.add_child(probe)
	probe.owner = host
	add_child(host)
	host.global_position = source.global_position
	return probe


## Creates a live shape-less threat probe announcing strikes of [param hitbox] for tests that emit ThreatSensor area_entered directly
func create_threat_probe(hitbox: Hitbox) -> ThreatZone:
	var host: Node3D = Node3D.new()
	var threat: ThreatZone = ThreatZone.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.disabled = true
	threat.collision_layer = 65536
	threat.collision_mask = 0
	threat.monitoring = false
	threat.monitorable = false
	threat.shape = shape
	threat.hitbox = hitbox
	threat.add_child(shape)
	host.add_child(threat)
	threat.owner = host
	add_child(host)
	return threat


## Restores boot pause state after suite returns to main menu [br]
## Boot MAIN_MENU holds no pause while re-entered MAIN_MENU holds ApplicationStateManager's GAMEPLAY pause,
## so this is only place tests release pause they do not own
func release_main_menu_pause() -> void:
	PauseManager.release_pause(PauseManager.Source.GAMEPLAY, ApplicationStateManager)
