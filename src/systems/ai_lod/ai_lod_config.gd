class_name AILODConfig
extends Resource

## Significance profile for AI simulation level of detail [br]
## Share one asset per entity class, larger bands or FULL lowest tier act as priority for bosses or quest NPCs

@export_category("Bands")
## Inside this distance to nearest controlled body AI runs every frame
@export_range(0.0, 500.0, 1.0, "suffix:m") var full_radius: float = 50.0
## Beyond this distance whole entity freezes
@export_range(0.0, 1000.0, 1.0, "suffix:m") var dormant_radius: float = 100.0
## Extra distance needed to leave tier, prevents flapping on band edges
@export_range(0.0, 50.0, 0.5, "suffix:m") var hysteresis: float = 5.0
## Least detailed tier allowed, FULL also exempts subject from FULL budget
@export var lowest_tier: AILODComponent.Tier = AILODComponent.Tier.DORMANT

@export_category("Reduced Tier")
## Seconds between GOAP ticks
@export_range(0.0, 2.0, 0.05, "suffix:s") var reduced_tick_interval: float = 0.2
## Multiplier on perception update interval
@export_range(1.0, 10.0, 0.5) var reduced_scan_interval_scale: float = 3.0

@export_category("Events")
## Seconds each wake (hit, target in sight...) keeps subject out of DORMANT and ahead in FULL budget
@export_range(0.0, 30.0, 0.5, "suffix:s") var wake_duration: float = 5.0
