class_name StatusCue
extends Resource

## Presentation data of active status, read by view controllers only

## Particle trail emitted while status is active, transparent disables it
@export var trail_color: Color = Color(1.0, 1.0, 1.0, 0.0)
## Seconds each trail particle stays visible, also how long trail lingers after status ends unless hidden
@export_range(0.05, 2.0, 0.05, "suffix:s") var trail_lifetime: float = 0.5
## Hides remaining particles when last source of status ends
@export var trail_hide_on_end: bool = false
## Optional scene shown above head while active (stun stars...)
@export var overhead_scene: PackedScene
## Body overlay flash on application, transparent disables it
@export var flash_color: Color = Color(1.0, 1.0, 1.0, 0.0)
@export_range(0.05, 2.0, 0.05, "suffix:s") var flash_duration: float = 0.35
