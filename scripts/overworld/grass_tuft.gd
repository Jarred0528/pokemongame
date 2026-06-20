class_name GrassTuft
extends Sprite3D

# ---------------------------------------------------------------------------
# GrassTuft -- a single decorative tuft of tall grass that sways in the wind.
#
# The texture is the 3-frame sway sheet (tools/_make_grass_sway.gd):
#   frame 0 = neutral, 1 = lean right, 2 = lean left.
# A sine wave drives the lean so the tuft eases through neutral at each
# crossing (neutral -> right -> neutral -> left -> ...). Each instance gets a
# random phase + speed so a field of tufts ripples instead of swaying as one.
# Purely visual -- no collision; the GrassSpawner still owns encounters.
# ---------------------------------------------------------------------------

const SWAY_SPEED: float = 2.0     # base angular speed (rad/s)
const NEUTRAL_BAND: float = 0.4   # |sin| under this shows the upright frame

var _phase: float = 0.0
var _speed: float = SWAY_SPEED


func _ready() -> void:
	hframes = 3
	vframes = 1
	_phase = randf() * TAU
	_speed = SWAY_SPEED * randf_range(0.75, 1.3)


func _process(delta: float) -> void:
	_phase += _speed * delta
	var s: float = sin(_phase)
	if absf(s) < NEUTRAL_BAND:
		frame = 0
	elif s > 0.0:
		frame = 1
	else:
		frame = 2
