class_name MeshSplit
extends RefCounted
## Cuts faces small enough to cast an `AreaLight3D`'s shadow (issue #24). Godot 4.7 draws that shadow
## map as a paraboloid and projects only the vertices, so a wide flat face lands bent or not at all:
## a 20 m wall 4 m off a lamp cast no shadow, cut in four a right one. Omni (cube) and spot shadows
## project faces exactly and need none of this.
## A cut surface keeps position, normal, tangent, UVs and colour; bones, weights and custom arrays are
## dropped, so a skinned mesh must not come here.

## The widest an edge may look from an area lamp, as length over distance. The bend left is a chord's
## under its arc, WIDEST^2 / 8 of the distance: under 1 %.
const WIDEST := 0.25
## Nearer than this a face counts as this near (m): one that touches a lamp must not be cut forever.
const NEAREST := 2.0


const _INTERPOLATED: Array[int] = [
	Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2,
	Mesh.ARRAY_COLOR,
]


## One triangle surface's arrays, cut at edge midpoints until no edge looks wider than WIDEST from any
## of `lamps` (world positions); `arrays` itself when none does. `place` is the mesh's world
## transform. An edge is cut on its own length alone, so faces that share it cut it alike and no
## crack opens.
static func split(arrays: Array, place: Transform3D, lamps: Array[Vector3]) -> Array:
	var local: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var world := place * local
	var index := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] == null:
		index = PackedInt32Array(range(local.size()))
	else:
		index = arrays[Mesh.ARRAY_INDEX]
	var out := PackedInt32Array()
	var ends := PackedInt32Array()  # each new vertex's two parents, in order
	var midpoints := {}  # edge (low vertex, high vertex) -> the vertex at its middle
	for i in range(0, index.size(), 3):
		var stack: Array[Vector3i] = [Vector3i(index[i], index[i + 1], index[i + 2])]
		while not stack.is_empty():
			var face: Vector3i = stack.pop_back()
			var k := _widest_edge(world, face, lamps)
			if k < 0:
				out.append_array([face.x, face.y, face.z])
				continue
			var a := face[k]
			var b := face[(k + 1) % 3]
			var c := face[(k + 2) % 3]
			var edge := Vector2i(mini(a, b), maxi(a, b))
			if not midpoints.has(edge):
				midpoints[edge] = world.size()
				world.append((world[a] + world[b]) / 2.0)
				ends.append_array([edge.x, edge.y])
			var middle: int = midpoints[edge]
			stack.append(Vector3i(a, middle, c))
			stack.append(Vector3i(middle, b, c))
	if ends.is_empty():
		return arrays
	var cut := []
	cut.resize(Mesh.ARRAY_MAX)
	for kind in _INTERPOLATED:
		if arrays[kind] != null:
			cut[kind] = _with_midpoints(arrays[kind], ends, kind)
	cut[Mesh.ARRAY_INDEX] = out
	return cut


## How many cuts a box needs along each axis so that no edge of a cell, its diagonal included, looks
## wider than WIDEST from the nearest of `lamps`.
static func box_cuts(box: AABB, lamps: Array[Vector3]) -> Vector3i:
	var cuts := Vector3i.ZERO
	for lamp in lamps:
		var near := maxf(lamp.distance_to(lamp.clamp(box.position, box.end)), NEAREST)
		for k in 3:
			cuts[k] = maxi(cuts[k], ceili(box.size[k] * sqrt(2.0) / (WIDEST * near)) - 1)
	return cuts


## The longest of the face's edges that look too wide, as its first corner's place in the face; -1
## when none does.
static func _widest_edge(
	world: PackedVector3Array, face: Vector3i, lamps: Array[Vector3]
) -> int:
	var found := -1
	var longest := 0.0
	for k in 3:
		var a := world[face[k]]
		var b := world[face[(k + 1) % 3]]
		var length := a.distance_to(b)
		if length <= longest or length <= WIDEST * NEAREST:
			continue
		for lamp in lamps:
			var near := Geometry3D.get_closest_point_to_segment(lamp, a, b).distance_to(lamp)
			if length > WIDEST * maxf(near, NEAREST):
				found = k
				longest = length
				break
	return found


## `values` (one array of a surface) with each new vertex's value, halfway between its parents'.
static func _with_midpoints(values: Variant, ends: PackedInt32Array, kind: int) -> Variant:
	if kind == Mesh.ARRAY_TANGENT:  # four floats a vertex; the fourth is a sign
		for i in range(0, ends.size(), 2):
			var a := ends[i] * 4
			var b := ends[i + 1] * 4
			var along := Vector3(
				values[a] + values[b], values[a + 1] + values[b + 1], values[a + 2] + values[b + 2]
			).normalized()
			values.append_array([along.x, along.y, along.z, values[a + 3]])
		return values
	for i in range(0, ends.size(), 2):
		var middle: Variant = (values[ends[i]] + values[ends[i + 1]]) / 2.0
		values.append(middle.normalized() if kind == Mesh.ARRAY_NORMAL else middle)
	return values
