class_name CreditAssetView
extends HBoxContainer

## Displays third-party attribution and external origin and license links

@onready var icon: TextureRect = %Icon
@onready var _asset_label_button: CreditLinkButton = %AssetLabelButton
@onready var _creator_label_button: CreditLinkButton = %CreatorLabelButton
@onready var description_label: Label = %DescriptionLabel
@onready var _license_button: CreditLinkButton = %LicenseLabelButton


func setup(asset: CreditAsset) -> void:
	icon.texture = asset.icon
	icon.visible = asset.icon != null

	_asset_label_button.text = asset.display_name
	_creator_label_button.text = asset.creator_name
	description_label.text = asset.description
	_license_button.text = asset.license_name

	_asset_label_button.url = asset.origin_url
	_creator_label_button.url = asset.creator_url
	_license_button.url = asset.license_url


## Exposes links that reveal this row when focused
func get_focus_controls() -> Array[Control]:
	return [_asset_label_button, _creator_label_button, _license_button]
