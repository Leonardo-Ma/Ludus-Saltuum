class_name PlayerAppearance
extends Node

## Applies equipped cosmetics to player rig and both hands

@onready var _visual: CharacterVisual = %Visual
@onready var _weapons: WeaponController = %WeaponController
@onready var _cosmetics: CosmeticsController = %CosmeticsController
@onready var _off_hand_visual: OffHandVisual = %OffHandVisual
@onready var _guard: GuardController = %GuardController

var _selected_off_hand: OffHandEquipment
var _active_off_hand: OffHandEquipment


func initialize() -> void:
	assert(_visual and _weapons and _cosmetics, "Appearance dependencies missing in " + name)

	_cosmetics.equipped_changed.connect(_on_equipped_changed)
	_weapons.weapon_equipped.connect(_on_weapon_equipped)
	_on_equipped_changed(_cosmetics.get_equipped_asset(CosmeticAsset.Slot.CHARACTER))
	var weapon: CosmeticAsset = _cosmetics.get_equipped_asset(CosmeticAsset.Slot.WEAPON)
	if _weapons.equipped_weapon == null or not weapon.is_default:
		_on_equipped_changed(weapon)
	if _cosmetics.catalog.has_slot(CosmeticAsset.Slot.OFF_HAND):
		_on_equipped_changed(_cosmetics.get_equipped_asset(CosmeticAsset.Slot.OFF_HAND))


func _on_equipped_changed(asset: CosmeticAsset) -> void:
	if asset is CharacterCosmetic:
		_visual.replace_character_visual(asset.character.character_mesh)
	elif asset is WeaponCosmetic:
		_weapons.equip_weapon(asset.weapon)
	elif asset is OffHandCosmetic:
		_selected_off_hand = asset.equipment
		_refresh_off_hand(_weapons.equipped_weapon)


func _on_weapon_equipped(weapon: WeaponAsset) -> void:
	_guard.cancel()
	_refresh_off_hand(weapon)


func _refresh_off_hand(weapon: WeaponAsset) -> void:
	var equipment: OffHandEquipment = null if weapon and weapon.requires_both_hands else _selected_off_hand
	if equipment == _active_off_hand:
		return
	_active_off_hand = equipment
	_guard.equip(equipment.guard if equipment else null)
	_off_hand_visual.equip(equipment)
