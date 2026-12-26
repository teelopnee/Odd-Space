class_name ViewLod
## Cheap "can the camera possibly see this?" test for crowd LOD. The camera has a fixed yaw looking down
## -Z at the player from behind (+Z), so what it sees of the ground is a trapezoid: on a wide phone screen
## (22:10) about +-10 m sideways beside the player, +-22 m at the far edge 22 m ahead, and 6 m behind.
## The test adds 4-6 m for look-ahead, the combat zoom and tall sprites.
## Off-screen people think 4x less often and skip their animation work (see NPC, Enemy, BillboardSprite).

const SIDE := 15.0        ## metres either side at the player's own depth
const SIDE_GROWTH := 0.6  ## and this much more per metre ahead (less per metre behind)
const AHEAD := 27.0
const BEHIND := 11.0
const WIDE := 28.0        ## crane shots: a plain box, they show far more than the play camera

## Where the camera is looking (the player), set every frame by CameraRig; INF = unknown.
static var focus := Vector3.INF
## The camera is higher or further back than in play (landing crane shot).
static var wide := false


static func off_screen(pos: Vector3, center: Vector3 = focus) -> bool:
	if not center.is_finite():
		return false
	var ahead := center.z - pos.z
	var side := absf(pos.x - center.x)
	if wide:
		return side > WIDE or absf(ahead) > WIDE
	return ahead > AHEAD or ahead < -BEHIND or side > SIDE + SIDE_GROWTH * ahead
