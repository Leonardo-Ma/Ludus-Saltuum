class_name CombatFixtures
extends RefCounted

## Shared combat setup for tests built on authored entities


## Open-ended invulnerability through entity's own hit recovery status, ended by HealthComponent.clear_invulnerability
static func grant_invulnerability(health: HealthComponent) -> void:
	var spec: StatusSpec = StatusSpec.new(health.hit_recovery_status)
	spec.make_infinite()
	health.status_manager.apply_status(spec)
