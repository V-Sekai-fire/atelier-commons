@tool
extends RefCounted

# A capsule with a radius at each end: the convex hull of two spheres, which is every sphere whose centre is on
# the line between the two centres and whose radius is the straight-line blend of the two radii. The shape is the
# capsule of the glTF 2.1 draft (height, radiusBottom, radiusTop). Everything here is a function of numbers only.
#
# The glTF extension VSEKAI_springBone_tapered_collider puts it on a collider of VRMC_springBone whose ordinary
# shape is a capsule: the capsule's offset is the centre of the bottom sphere and its tail the centre of the top
# one, and the extension adds the two radii. A reader that does not know the extension reads the ordinary capsule,
# whose radius is the larger of the two. Provisional: the larger radius as the fallback, the height carried beside
# offset and tail, and the name, which is revisited when the draft's capsule is final.

const EXTENSION_NAME := "VSEKAI_springBone_tapered_collider"
const SPEC_VERSION := "1.0-draft"
# A height that differs from the distance between offset and tail by more than this, in metres, is refused.
const HEIGHT_TOLERANCE := 0.00001


# The sphere of the shape nearest p_point: [its centre, its radius].
static func nearest_sphere(p_bottom: Vector3, p_top: Vector3, p_radius_bottom: float, p_radius_top: float, p_point: Vector3) -> Array:
	var axis: Vector3 = p_top - p_bottom
	var length: float = axis.length()
	# One sphere holds the other: the shape is the larger.
	if length <= absf(p_radius_bottom - p_radius_top):
		return [p_bottom, p_radius_bottom] if p_radius_bottom >= p_radius_top else [p_top, p_radius_top]
	var along: Vector3 = axis / length
	var slope: float = (p_radius_bottom - p_radius_top) / length
	var from_bottom: Vector3 = p_point - p_bottom
	var x: float = from_bottom.dot(along)
	var y: float = (from_bottom - along * x).length()
	var place: float = clampf(x - y * slope / sqrt(1.0 - slope * slope), 0.0, length)
	return [p_bottom + along * place, lerpf(p_radius_bottom, p_radius_top, place / length)]


# p_point, moved out of the shape when a sphere of p_point_radius about it touches the shape.
static func push_out(p_bottom: Vector3, p_top: Vector3, p_radius_bottom: float, p_radius_top: float, p_point: Vector3, p_point_radius: float) -> Vector3:
	var sphere: Array = nearest_sphere(p_bottom, p_top, p_radius_bottom, p_radius_top, p_point)
	var centre: Vector3 = sphere[0]
	var reach: float = sphere[1] + p_point_radius
	var from_centre: Vector3 = p_point - centre
	if reach <= 0.0 or from_centre.length_squared() > reach * reach:
		return p_point
	if from_centre.is_zero_approx():
		# On the axis itself: out along a fixed direction across it.
		var axis: Vector3 = p_top - p_bottom
		var across: Vector3 = axis.cross(Vector3.RIGHT) if absf(axis.normalized().dot(Vector3.RIGHT)) < 0.9 else axis.cross(Vector3.UP)
		from_centre = across if not across.is_zero_approx() else Vector3.RIGHT
	return centre + from_centre.normalized() * reach


# A collider of VRMC_springBone for the shape, as JSON: the ordinary capsule, and the extension when the two radii
# differ. p_offset and p_tail are in the node's space, as glTF has them.
static func to_collider_shape(p_offset: Vector3, p_tail: Vector3, p_radius_bottom: float, p_radius_top: float) -> Dictionary:
	var collider: Dictionary = {
		"shape": {
			"capsule": {
				"offset": [p_offset.x, p_offset.y, p_offset.z],
				"radius": maxf(p_radius_bottom, p_radius_top),
				"tail": [p_tail.x, p_tail.y, p_tail.z],
			}
		}
	}
	if not is_equal_approx(p_radius_bottom, p_radius_top):
		collider["extensions"] = {
			EXTENSION_NAME: {
				"specVersion": SPEC_VERSION,
				"capsule": {"height": p_offset.distance_to(p_tail), "radiusBottom": p_radius_bottom, "radiusTop": p_radius_top},
			}
		}
	return collider


# The two radii of a collider of VRMC_springBone that carries the extension: [bottom, top]. Empty when it does not
# carry it, when its ordinary shape is not a capsule, or when the extension's height disagrees with the capsule's
# offset and tail, which is warned of: the ordinary capsule is then the shape.
static func radii_from_collider(p_collider_gltf: Dictionary) -> Array:
	var extension: Variant = p_collider_gltf.get("extensions", {}).get(EXTENSION_NAME)
	var shape: Dictionary = p_collider_gltf.get("shape", {})
	if not extension is Dictionary or not shape.has("capsule") or not extension.get("capsule") is Dictionary:
		return []
	var capsule: Dictionary = extension["capsule"]
	if not capsule.has("height") or not capsule.has("radiusBottom") or not capsule.has("radiusTop"):
		return []
	var offset: Array = shape["capsule"]["offset"]
	var tail: Array = shape["capsule"]["tail"]
	var between: float = Vector3(offset[0], offset[1], offset[2]).distance_to(Vector3(tail[0], tail[1], tail[2]))
	if absf(float(capsule["height"]) - between) > HEIGHT_TOLERANCE or float(capsule["radiusBottom"]) < 0.0 or float(capsule["radiusTop"]) < 0.0:
		push_warning("%s: a height of %f against %f between offset and tail, or a radius below zero; the ordinary capsule is used" % [
				EXTENSION_NAME, float(capsule["height"]), between])
		return []
	return [float(capsule["radiusBottom"]), float(capsule["radiusTop"])]
