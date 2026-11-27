class_name CreditSection
extends Resource

## Credits category containing first-party contributors or third-party assets

@export var display_name: String
@export var icon: Texture2D
@export var people: Array[CreditPerson] = []
@export var assets: Array[CreditAsset] = []
