class_name CharacterSurfaces3D
extends RefCounted
## Original smooth, profile-authored meshes, reusable across both rigs.
## Ring format: height, lateral radius, front/back radius, depth offset.
static var cache: Dictionary = {}

static func profile(key: String, rings: Array[Vector4], segments: int = 24) -> ArrayMesh:
	if cache.has(key):
		return cache[key]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in range(rings.size()):
		var ring := rings[i]
		var before := rings[maxi(i - 1, 0)]
		var after := rings[mini(i + 1, rings.size() - 1)]
		var dy := maxf(after.x - before.x, 0.0001)
		for j in range(segments + 1):
			var angle := TAU * float(j) / float(segments)
			var c := cos(angle)
			var sn := sin(angle)
			vertices.append(Vector3(ring.y * c, ring.x, ring.z * sn + ring.w))
			var vertical := Vector3((after.y - before.y) * c, dy, (after.z - before.z) * sn + after.w - before.w)
			var radial := Vector3(-ring.y * sn, 0, ring.z * c)
			normals.append(vertical.cross(radial).normalized())
			uvs.append(Vector2(float(j) / float(segments), float(i) / float(rings.size() - 1)))
	for i in range(rings.size() - 1):
		for j in range(segments):
			var a := i * (segments + 1) + j
			var b := a + 1
			var c := a + segments + 1
			var d := c + 1
			indices.append_array(PackedInt32Array([a, b, c, b, d, c]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	cache[key] = mesh
	return mesh

static func human_shirt() -> ArrayMesh:
	return profile("shirt", [Vector4(-0.25,0.01,0.01,0), Vector4(-0.21,0.18,0.12,0.015), Vector4(-0.10,0.19,0.13,0.02), Vector4(0.06,0.205,0.14,0), Vector4(0.19,0.245,0.145,0), Vector4(0.29,0.235,0.12,0), Vector4(0.36,0.13,0.09,0), Vector4(0.40,0.01,0.01,0)])

static func human_head() -> ArrayMesh:
	return profile("head", [Vector4(-0.18,0.02,0.03,-0.025), Vector4(-0.15,0.077,0.09,-0.035), Vector4(-0.09,0.123,0.125,-0.015), Vector4(-0.01,0.147,0.145,0), Vector4(0.07,0.149,0.149,0.005), Vector4(0.13,0.122,0.125,0.01), Vector4(0.17,0.065,0.068,0.015), Vector4(0.185,0.002,0.002,0.015)], 32)

static func human_hair() -> ArrayMesh:
	return profile("hair", [Vector4(-0.08,0.142,0.136,0.048), Vector4(-0.02,0.157,0.151,0.025), Vector4(0.05,0.143,0.141,0.018), Vector4(0.09,0.105,0.10,0.018), Vector4(0.115,0.002,0.002,0.012)], 32)

static func trouser_leg() -> ArrayMesh:
	return profile("trouser", [Vector4(-0.155,0.07,0.072,0), Vector4(-0.10,0.081,0.085,0), Vector4(0.03,0.105,0.103,0), Vector4(0.12,0.109,0.105,0), Vector4(0.16,0.02,0.02,0)])
