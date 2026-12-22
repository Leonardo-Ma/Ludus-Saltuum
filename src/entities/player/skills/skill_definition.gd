class_name SkillDefinition
extends Resource

## Base resource for all skills

enum Tag {
	MOVEMENT = 0,
	AIR = 1,
	GROUND = 2,
}

@export_category("Core")
## Persisted in saves. Must be unique. Never change after saves exist
@export var id: StringName
## The behaviour node attached to the player when this skill is unlocked
@export var skill_script: Script

## HUD icon
@export var icon: Texture2D

@export var max_charges: int = 1
## Tags for chunk selector filtering
@export var tags: Array[Tag] = []

@export_category("UI")
## Input action name in Project Settings
@export_custom(PROPERTY_HINT_INPUT_NAME, "Input action string") var input_action: StringName

## Optional [br]
## To be shown after the skill input action icon (double jump = spacebar 2x(suffix to show must press twice))
@export var key_hint_suffix: StringName
