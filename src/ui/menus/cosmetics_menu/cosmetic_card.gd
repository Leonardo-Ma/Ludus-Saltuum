@tool
class_name CosmeticCard
extends VBoxContainer

## Card for one cosmetic asset, assigned in inspector or by CosmeticSlotTab

signal asset_changed

@export var asset: CosmeticAsset:
	set(value):
		asset = value
		asset_changed.emit()
@export var locked_preview_tint: Color = Color(0.25, 0.25, 0.25)

## Purchase button whose focus reveals this card
@onready var _buy_button: BuyCosmeticButton = %BuyCosmetic
@onready var _preview: SubViewportContainer = %SubViewportContainer
@onready var _empty_icon: TextureRect = %EmptyIcon
@onready var _guard_stats: Control = %GuardStats
@onready var _perfect_window: Label = %PerfectWindow
@onready var _damage_reduction: Label = %DamageReduction
@onready var _weapon_stats: HBoxContainer = %WeaponStats
@onready var _damage_multiplier: Label = %DamageMultiplier
@onready var _attack_speed_multiplier: Label = %AttackSpeedMultiplier


func _ready() -> void:
	asset_changed.connect(_refresh)
	_refresh()


## Binds purchase control to selected player's features
func bind_player_features(economy: EconomyController, cosmetics: CosmeticsController) -> void:
	_buy_button.bind_player_features(economy, cosmetics)


## Exposes controls that reveal this card when focused
func get_focus_controls() -> Array[Control]:
	return [_buy_button]


## Darkens preview of cosmetic missing from demo
func set_locked(locked: bool) -> void:
	_preview.modulate = locked_preview_tint if locked else Color.WHITE


func _refresh() -> void:
	var off_hand: OffHandCosmetic = asset if asset is OffHandCosmetic else null
	var equipment: OffHandEquipment = off_hand.equipment if off_hand else null
	var show_empty: bool = off_hand != null and equipment == null
	_empty_icon.texture = asset.icon if show_empty else null
	_empty_icon.visible = show_empty
	_preview.visible = not show_empty

	var guard: ShieldGuardProfile = equipment.guard if equipment else null
	_guard_stats.visible = guard != null
	if guard:
		_perfect_window.text = "%.2f" % guard.perfect_window
		_damage_reduction.text = str(guard.damage_reduction_percent)

	var weapon_cosmetic: WeaponCosmetic = asset if asset is WeaponCosmetic else null
	var weapon: WeaponAsset = weapon_cosmetic.weapon if weapon_cosmetic else null
	_weapon_stats.visible = weapon != null
	if weapon:
		_damage_multiplier.text = "%.2f" % weapon.damage_multiplier
		_attack_speed_multiplier.text = "%.2f" % weapon.attack_speed_multiplier
