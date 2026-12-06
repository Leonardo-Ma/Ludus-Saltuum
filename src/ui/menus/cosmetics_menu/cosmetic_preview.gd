@tool
extends Node3D

## Card viewport content, rigged character on idle pose or rotating held equipment

const WEAPON_PREVIEW_SIZE: float = 0.6
const WEAPON_SPIN_DURATION: float = 4.0

var _card: CosmeticCard
var _preview_instance: Node3D
var _spin: Tween

@onready var visual: Node3D = %Visual
@onready var weapon_pivot: Node3D = %WeaponPivot


func _ready() -> void:
	_card = owner if owner is CosmeticCard else null
	if _card == null:
		return

	_card.asset_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	if _spin != null:
		_spin.kill()
	if is_instance_valid(_preview_instance):
		_preview_instance.hide()
		_preview_instance.queue_free()
	_preview_instance = null
	visual.hide()
	weapon_pivot.hide()

	var asset: CosmeticAsset = _card.asset
	if asset is CharacterCosmetic:
		_show_character(asset.character)
	elif asset is WeaponCosmetic and asset.weapon:
		_show_held_item(asset.weapon.weapon_scene)
	elif asset is OffHandCosmetic and asset.equipment:
		_show_held_item(asset.equipment.held_scene)


## Editor hides, runtime frees
func _discard(node: Node3D) -> void:
	if not is_instance_valid(node):
		return
	if Engine.is_editor_hint():
		node.visible = false
	else:
		node.queue_free()


func _show_character(character: CharacterEntityAsset) -> void:
	if character == null or character.character_mesh == null:
		return

	visual.visible = true
	for child: Node in visual.get_children():
		if child is Node3D:
			_discard(child)

	_preview_instance = _instantiate_preview(character.character_mesh)
	if _preview_instance != null:
		visual.add_child(_preview_instance)


func _show_held_item(scene: PackedScene) -> void:
	_preview_instance = _instantiate_preview(scene)
	if _preview_instance == null:
		return

	weapon_pivot.visible = true
	weapon_pivot.rotation = Vector3.ZERO

	weapon_pivot.add_child(_preview_instance)

	var bounds: AABB = _get_bounds(_preview_instance)
	var extent: float = bounds.get_longest_axis_size()
	if extent > 0.0:
		var fit: float = WEAPON_PREVIEW_SIZE / extent
		_preview_instance.scale = Vector3.ONE * fit
		_preview_instance.position = -bounds.get_center() * fit

	_spin = create_tween().set_loops()
	_spin.tween_property(weapon_pivot, "rotation:y", TAU, WEAPON_SPIN_DURATION).as_relative()


func _instantiate_preview(scene: PackedScene) -> Node3D:
	if scene == null:
		return null
	var instance: Node = scene.instantiate()
	if instance is Node3D:
		return instance
	if instance != null:
		instance.free()
	return null


## Union of mesh bounds in root local space
func _get_bounds(root: Node3D) -> AABB:
	var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.push_front(root)
	var to_root: Transform3D = root.global_transform.affine_inverse()
	var bounds: AABB
	for index: int in meshes.size():
		var mesh_instance: MeshInstance3D = meshes[index]
		var local_bounds: AABB = to_root * mesh_instance.global_transform * mesh_instance.get_aabb()
		bounds = local_bounds if index == 0 else bounds.merge(local_bounds)
	return bounds
