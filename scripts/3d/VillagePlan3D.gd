class_name VillagePlan3D
extends RefCounted
## Competitive village plan in metres: one east-west market street, two
## residential compounds in each half, cross-lanes, roof approaches and
## service yards. Both halves share the same route topology and scale.
## These are public navigation landmarks, never private chalk positions.
const HALF_CENTERS := [-27.0, 27.0]
const MAIN_STREET_HALF_WIDTH := 3.0
const CROSS_LANE_HALF_WIDTH := 2.6
const ROOF_HOUSE_OFFSETS := [Vector2(-11,-10), Vector2(9,9)]
const STOREHOUSE_OFFSETS := [Vector2(12,-14), Vector2(-12,13)]
const PUBLIC_WAYPOINTS := [Vector2(0,0), Vector2(0,-10), Vector2(0,10), Vector2(-20,0), Vector2(20,0), Vector2(-20,-17), Vector2(20,17)]

static func landmarks(center_x: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for offset in PUBLIC_WAYPOINTS:
		points.append(Vector3(center_x + offset.x, 0.85, offset.y))
	return points

static func patrol_points(zone: int) -> PackedVector3Array:
	var cx := -27.0 if zone == Territory3D.Zone.PLAYER else 27.0
	var points := landmarks(cx)
	# Search public rooms and lanes in a purposeful order after the roof.
	return PackedVector3Array([points[1], points[3], points[5], points[2], points[4], points[6], points[0]])
