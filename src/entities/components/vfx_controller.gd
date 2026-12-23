# TODO Consider configure vfxs in the editor, maybe as an exported scene?
class_name VFXController
extends Node

## Manages entity afterimages and particle effects

## Source of status trails and overhead cues
@export var status_manager: StatusManager
## Optional parent of overhead status cues
@export var overhead_anchor: Marker3D

var _feather_particles: GPUParticles3D
var _trails: Dictionary[StringName, GPUParticles3D] = { }
## Keyed by scene, so different statuses sharing scene show one instance
var _overhead_cues: Dictionary[PackedScene, Node3D] = { }

@onready var entity: CharacterBody3D = owner


func _ready() -> void:
	# Trails are children of entity, which cannot take children while setting up its own
	if entity.is_node_ready():
		_bind_status_cues()
	else:
		entity.ready.connect(_bind_status_cues, CONNECT_ONE_SHOT)


#region Ghost Trails
func spawn_ghost_trail(duration: float = 0.5, color: Color = Color(0.8, 1.0, 1.5, 0.4)) -> void:
	if not is_instance_valid(entity) or not entity.is_inside_tree():
		return

	var entity_model: Node = entity
	# TODO BUG Remove hardcoded references
	if entity.has_node("Visual/Rig_Medium"):
		entity_model = entity.get_node("Visual/Rig_Medium")
	elif entity.has_node("Visual"):
		entity_model = entity.get_node("Visual")

	var ghost: Node = entity_model.duplicate()
	entity.get_parent().add_child(ghost)

	if ghost is Node3D and entity_model is Node3D:
		ghost.global_transform = entity_model.global_transform
	elif ghost is Node3D:
		ghost.global_transform = entity.global_transform

	var override_mat: StandardMaterial3D = StandardMaterial3D.new()
	override_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	override_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	override_mat.albedo_color = color

	var all_meshes: Array[MeshInstance3D] = []
	_collect_sub_meshes(ghost, all_meshes)

	for m: MeshInstance3D in all_meshes:
		m.material_override = override_mat

	# Bound to ghost, which outlives entity freed mid-fade
	var tween: Tween = ghost.create_tween()
	tween.tween_property(override_mat, "albedo_color:a", 0.0, duration).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_callback(ghost.queue_free)


func _collect_sub_meshes(node: Node, arr: Array[MeshInstance3D]) -> void:
	for child: Node in node.get_children():
		if child is MeshInstance3D:
			arr.append(child)
		if child.get_script() != null:
			child.set_script(null)
		_collect_sub_meshes(child, arr)
#endregion


#region Particle Effects
func toggle_feather_fall(active: bool, target: Node3D = null) -> void:
	if active and not _feather_particles and target:
		_feather_particles = GPUParticles3D.new()
		var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
		mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		mat.emission_box_extents = Vector3(1.0, 0.1, 1.0)
		mat.gravity = Vector3(0.0, -1.0, 0.0)
		mat.particle_flag_inherit_emitter_scale = true
		_feather_particles.process_material = mat

		var draw_mesh: BoxMesh = BoxMesh.new()
		draw_mesh.size = Vector3(0.05, 0.2, 0.05)
		var d_mat: StandardMaterial3D = StandardMaterial3D.new()
		d_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		draw_mesh.material = d_mat
		_feather_particles.draw_pass_1 = draw_mesh

		target.add_child(_feather_particles)

	if _feather_particles:
		_feather_particles.emitting = active


## Cue color and lifetime only apply when trail is created
func set_trail(id: StringName, active: bool, cue: StatusCue, rise_acceleration: float = 0.0) -> void:
	if active and not _trails.has(id):
		var trail: GPUParticles3D = _create_trail(cue.trail_color, cue.trail_lifetime, rise_acceleration)
		entity.add_child(trail)
		_trails[id] = trail

	if _trails.has(id):
		var trail: GPUParticles3D = _trails[id]
		if active and not trail.visible:
			trail.restart()
		trail.visible = active or not cue.trail_hide_on_end
		trail.emitting = active


func _create_trail(color: Color, lifetime: float, rise_acceleration: float) -> GPUParticles3D:
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.amount = 32
	particles.lifetime = lifetime
	particles.local_coords = false
	particles.position = Vector3(0.0, 0.1, 0.0)
	particles.visibility_aabb = AABB(Vector3(-8.0, -3.0, -8.0), Vector3(16.0, 6.0, 16.0))

	var fade: Gradient = Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color, 0.0))
	var ramp: GradientTexture1D = GradientTexture1D.new()
	ramp.gradient = fade

	var process_material: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process_material.emission_sphere_radius = 0.15
	process_material.gravity = Vector3(0.0, rise_acceleration, 0.0)
	# Relative size range before applying world-space emitter scale
	process_material.scale_min = 0.8
	process_material.scale_max = 1.2
	# Inherit scale tweens in world space while emitted particles keep their positions
	process_material.particle_flag_inherit_emitter_scale = true
	process_material.color_ramp = ramp
	particles.process_material = process_material

	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.25, 0.25)
	var quad_material: StandardMaterial3D = StandardMaterial3D.new()
	quad_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	# Camera-facing billboards discard particle scale by default
	quad_material.billboard_keep_scale = true
	quad_material.vertex_color_use_as_albedo = true
	quad.material = quad_material
	particles.draw_pass_1 = quad

	return particles
#endregion


#region Status Cues
## Snapshot first, so statuses applied before binding still show their trail
func _bind_status_cues() -> void:
	for active: ActiveStatusEffect in status_manager.get_active_statuses():
		_on_status_added(active)
	status_manager.status_added.connect(_on_status_added)
	status_manager.status_removed.connect(_on_status_removed)


func _on_status_added(active: ActiveStatusEffect) -> void:
	var cue: StatusCue = active.effect.cue
	if cue == null:
		return
	if cue.trail_color.a > 0.0:
		set_trail(active.effect.id, true, cue)
	if cue.overhead_scene != null and overhead_anchor != null and not _overhead_cues.has(cue.overhead_scene):
		var overhead: Node3D = cue.overhead_scene.instantiate()
		overhead_anchor.add_child(overhead)
		_overhead_cues[cue.overhead_scene] = overhead


## Another source may still keep same status active
func _on_status_removed(active: ActiveStatusEffect, _reason: StatusEffect.RemovalReason) -> void:
	var cue: StatusCue = active.effect.cue
	if cue == null:
		return
	if cue.trail_color.a > 0.0:
		set_trail(active.effect.id, status_manager.has_active_effect(active.effect.id), cue)
	if cue.overhead_scene != null and _overhead_cues.has(cue.overhead_scene) and not _is_overhead_scene_in_use(cue.overhead_scene):
		var overhead: Node3D = _overhead_cues[cue.overhead_scene]
		_overhead_cues.erase(cue.overhead_scene)
		# Teardown may have freed anchor children first
		if is_instance_valid(overhead):
			overhead.queue_free()


func _is_overhead_scene_in_use(scene: PackedScene) -> bool:
	return status_manager.get_active_statuses().any(
		func(other: ActiveStatusEffect) -> bool:
			return other.effect.cue != null and other.effect.cue.overhead_scene == scene,
	)
#endregion
