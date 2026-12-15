class_name StaticSpikeHazard
extends StaticBody3D

## Arms one contact hitbox for all exposed spike faces

@export var attack: Attack

@onready var hitbox: Hitbox = %Hitbox


func _ready() -> void:
	assert(attack and (attack.hitkill or attack.damage > 0), "Invalid spike attack in " + name)
	hitbox.attack = attack
