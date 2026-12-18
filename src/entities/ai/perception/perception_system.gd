class_name PerceptionSystem
extends Node

## Main system node that processes sensory modules to build known entity memory

signal perception_updated(detections: Array)

enum AllyAlert {
	SIGHTING = 0,
	COMBAT = 1,
	SHARED_INVESTIGATION = 2,
}

const UPDATE_JITTER: float = 0.25
## Seconds a target stays tracked after last detection
const VISUAL_TRACK_DURATION: float = 0.5

var debug_mode: bool = false
## Horizontal sight offset from body facing during investigation
var sight_yaw_offset: float = 0.0

var config: PerceptionConfig
var known_entities: Dictionary = { } # Node3D -> KnownEntityData
var _combat_reports: Dictionary[int, KnownEntityData]
## Place to search, meaningful only while has_investigation_point() is true
var investigation_position: Vector3 = Vector3.ZERO
var _visual_processor: VisualProcessor
var _scan_timer: Timer
var _scan_interval_scale: float = 1.0
var _investigation_expires_at: float = 0.0
var _last_stimulus_time: float = -INF
var _can_share_investigation: bool = false
var _owner_node: Node3D
var _debug_node: PerceptionDebug


func _enter_tree() -> void:
	PerceptionEvents.noise_emitted.connect(_on_noise_emitted)


func _exit_tree() -> void:
	PerceptionEvents.noise_emitted.disconnect(_on_noise_emitted)


func _ready() -> void:
	_owner_node = self.owner as Node3D
	assert(_owner_node != null, "PerceptionSystem must be a child of a Node3D in " + self.name)

	var entity: NPCEntity = _owner_node
	if entity:
		entity.magic_casted.connect(report_attack)
		if entity.perception_config:
			config = entity.perception_config
		if entity.get("debug_perception"):
			debug_mode = true

	if config == null:
		config = PerceptionConfig.new()

	_visual_processor = VisualProcessor.new(config.visual)
	_scan_timer = Timer.new()
	_scan_timer.one_shot = true
	_scan_timer.process_callback = Timer.TIMER_PROCESS_PHYSICS
	_scan_timer.timeout.connect(_on_scan_timeout)
	add_child(_scan_timer)
	_schedule_scan(randf_range(0.0, config.update_interval))

	if debug_mode:
		_debug_node = PerceptionDebug.new()
		_debug_node.name = "PerceptionDebug"
		add_child(_debug_node)


#region Visual Scanning
## Suspends visual scans while NPC AI is disabled
func set_scanning_enabled(enabled: bool) -> void:
	_scan_timer.paused = not enabled


## Multiplies update interval, 1 keeps configured rate [br]
## Faster rate reschedules pending scan, so leaving reduced rate reacts at once
func set_scan_interval_scale(interval_scale: float) -> void:
	assert(interval_scale > 0.0 and is_finite(interval_scale), "PerceptionSystem: invalid scan interval scale in " + name)
	_scan_interval_scale = interval_scale
	var longest_delay: float = config.update_interval * interval_scale * (1.0 + UPDATE_JITTER)
	if _scan_timer.time_left > longest_delay:
		_schedule_scan(randf_range(0.0, config.update_interval * interval_scale))


func get_visual_range() -> float:
	return config.visual.visual_range


func _schedule_scan(delay: float) -> void:
	_scan_timer.start(maxf(delay, 1.0 / Engine.physics_ticks_per_second))


func _on_scan_timeout() -> void:
	_schedule_scan(config.update_interval * _scan_interval_scale * randf_range(1.0 - UPDATE_JITTER, 1.0 + UPDATE_JITTER))
	_process_perception()


func _process_perception() -> void:
	var current_detections: Array[DetectionResult] = []
	for group: String in owner.target_groups:
		for target: Node in get_tree().get_nodes_in_group(group):
			if target == _owner_node or not is_instance_valid(target) or not target is Node3D:
				continue
			if _purge_if_dead(target):
				continue

			var detection: DetectionResult = _visual_processor.detect(_owner_node, target as Node3D, sight_yaw_offset)
			if detection.is_detected:
				current_detections.append(detection)
				_register_target(target as Node3D, detection.detected_position, detection.confidence)

	# If anyone cares about instant updates
	if not current_detections.is_empty():
		perception_updated.emit(current_detections)
#endregion


#region Target Memory
## Erases target from known_entities if its health reached zero, returns true if purged
func _purge_if_dead(target: Node) -> bool:
	if not (target.has_method("get_health") or "health" in target):
		return false
	var target_health: HealthComponent = target.get_health() if target.has_method("get_health") else target.get("health")
	if target_health and target_health.current_health <= 0:
		known_entities.erase(target)
		return true
	return false


## Select closest recently detected target, falling back to closest remembered position
func get_best_target_data() -> KnownEntityData:
	var current_time: float = GameplayClock.now()
	var closest_tracked: KnownEntityData
	var closest_remembered: KnownEntityData
	var tracked_distance: float = INF
	var remembered_distance: float = INF

	for target: Variant in known_entities.keys():
		var known: KnownEntityData = known_entities[target]
		if not is_instance_valid(target) or not known.is_valid(current_time, config.memory_duration):
			# Memory expired
			known_entities.erase(target)
			continue

		var distance_squared: float = _owner_node.global_position.distance_squared_to(known.last_known_position)
		if current_time - known.last_detection_time < VISUAL_TRACK_DURATION:
			if distance_squared < tracked_distance:
				closest_tracked = known
				tracked_distance = distance_squared
		elif distance_squared < remembered_distance:
			closest_remembered = known
			remembered_distance = distance_squared

	return closest_tracked if closest_tracked != null else closest_remembered


func has_valid_target() -> bool:
	return get_best_target_data() != null


## Refreshes enemy and combat positions by instance ID, retaining last sightings supplied by caller
func refresh_threat_positions(positions: Dictionary[int, Vector3]) -> void:
	for source_id: int in positions.keys():
		var source: Node3D = instance_from_id(source_id)
		if source == null or _purge_if_dead(source):
			positions.erase(source_id)

	var now: float = GameplayClock.now()
	_prune_combat_reports(now)
	for source_id: int in _combat_reports:
		positions[source_id] = _combat_reports[source_id].last_known_position

	for target: Variant in known_entities.keys():
		if not is_instance_valid(target) or _purge_if_dead(target):
			continue
		var known: KnownEntityData = known_entities[target]
		if known.is_valid(now, config.memory_duration):
			positions[target.get_instance_id()] = known.last_known_position
#endregion


#region Awareness
## Noise or ally call, ignored while directly tracking a target
func report_stimulus(stimulus_position: Vector3, shared_search: bool = false) -> void:
	if shared_search and has_investigation_point():
		return
	var target: KnownEntityData = get_best_target_data()
	var now: float = GameplayClock.now()
	if target and now - target.last_detection_time < VISUAL_TRACK_DURATION:
		return
	_last_stimulus_time = now
	set_investigation_point(stimulus_position)
	_can_share_investigation = not shared_search


## Prefer fresh sounds and ally calls over older visual evidence
func report_last_sighting(target: KnownEntityData) -> void:
	if target.last_detection_time > _last_stimulus_time:
		set_investigation_point(target.last_known_position)


## Hit grants full awareness of attacker, even outside field of view
func report_hit(attacker: Node3D) -> void:
	if _is_target(attacker):
		_register_target(attacker, attacker.global_position, 1.0, true)


func _is_target(candidate: Node3D) -> bool:
	for group: String in owner.target_groups:
		if candidate.is_in_group(group):
			return true
	return false


func set_investigation_point(point: Vector3) -> void:
	_can_share_investigation = true
	investigation_position = point
	_investigation_expires_at = GameplayClock.now() + config.investigation_duration


func clear_investigation_point() -> void:
	_investigation_expires_at = 0.0


func has_investigation_point() -> bool:
	return GameplayClock.now() < _investigation_expires_at


## Recruit nearby allies once for local evidence, keeping shared alerts within sender's radius
func share_investigation() -> void:
	if _can_share_investigation:
		_can_share_investigation = false
		_alert_allies(investigation_position, config.investigation_alert_radius, AllyAlert.SHARED_INVESTIGATION)


## First sighting or incoming hit calls allies, later sightings only refresh memory
func _register_target(target: Node3D, target_position: Vector3, confidence: float, hit: bool = false) -> void:
	var known: KnownEntityData = known_entities.get(target)
	if known and known.is_valid(GameplayClock.now(), config.memory_duration):
		known.update(target_position, confidence)
		if not hit:
			return
	else:
		known_entities[target] = KnownEntityData.new(target, target_position, confidence)
	_alert_allies(target_position, config.ally_alert_radius, AllyAlert.COMBAT if hit else AllyAlert.SIGHTING)


## Alerts nearby allies when this NPC starts an attack
func report_attack() -> void:
	var position: Vector3 = _owner_node.global_position
	_remember_combat(_owner_node, position)
	_alert_allies(position, config.ally_alert_radius, AllyAlert.COMBAT)


func _remember_combat(source: Node3D, position: Vector3) -> void:
	var source_id: int = source.get_instance_id()
	var report: KnownEntityData = _combat_reports.get(source_id)
	if report:
		report.update(position, 1.0)
	else:
		_prune_combat_reports(GameplayClock.now())
		_combat_reports[source_id] = KnownEntityData.new(source, position, 1.0)


func _prune_combat_reports(now: float) -> void:
	for source_id: int in _combat_reports.keys():
		var source: Node3D = instance_from_id(source_id)
		if source == null or _purge_if_dead(source) or not _combat_reports[source_id].is_valid(now, config.memory_duration):
			_combat_reports.erase(source_id)


func _alert_allies(alert_position: Vector3, radius: float, kind: AllyAlert) -> void:
	if owner.health.current_health <= 0:
		return

	var radius_squared: float = radius * radius
	for node: Node in get_tree().get_nodes_in_group(Groups.ENEMIES):
		var ally: NPCEntity = node as NPCEntity
		assert(ally != null, "Non NPCEntity in enemies group, found by " + self.name)
		if ally == _owner_node or ally.get_world_3d() != _owner_node.get_world_3d() or ally.health.current_health <= 0:
			continue
		if _owner_node.global_position.distance_squared_to(ally.global_position) <= radius_squared:
			if kind == AllyAlert.COMBAT:
				ally.perception_system._remember_combat(_owner_node, alert_position)
			ally.perception_system.report_stimulus(alert_position, kind == AllyAlert.SHARED_INVESTIGATION)


## Louder noise reaches farther, zero loudness is never heard
## Noise from non-target instigators (allies dashing or swinging nearby) keeps NPC on its current task
func _on_noise_emitted(noise_position: Vector3, loudness: float, instigator: Node3D) -> void:
	if not is_instance_valid(_owner_node) or not _owner_node.is_inside_tree() or instigator == _owner_node:
		return
	if _owner_node is NPCEntity:
		var enemy: NPCEntity = _owner_node
		if enemy.health.current_health <= 0 or (instigator != null and not _is_target(instigator)):
			return
	# TODO Attenuate range when level geometry blocks noise, querying outside physics callbacks and lifting ground-level noise positions off floor
	var audible_range: float = config.hearing_range * loudness
	if audible_range > 0.0 and _owner_node.global_position.distance_squared_to(noise_position) <= audible_range * audible_range:
		report_stimulus(noise_position)
#endregion
