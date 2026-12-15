extends Node

## Gameplay stimuli for AI perception, independent of audio playback

## Audible gameplay noise, heard by PerceptionSystem within hearing range scaled by loudness
## Instigator is entity responsible for noise, null for environment sources
## NPC listeners ignore instigators outside their target groups, so world-caused noise must pass null
signal noise_emitted(noise_position: Vector3, loudness: float, instigator: Node3D)


## Loudness multiplies listener hearing range: 1.0 full range, 0.0 inaudible
## Instigator never hears own noise, NPCs hear only null or target instigators
func emit_noise(noise_position: Vector3, loudness: float = 1.0, instigator: Node3D = null) -> void:
	assert(loudness >= 0.0, "Noise loudness must be non-negative in " + name)
	noise_emitted.emit(noise_position, loudness, instigator)
