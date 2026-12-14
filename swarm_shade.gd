class_name SwarmShade
extends RefCounted

## The Dyson swarm's shade, for every material lit by the star (swarm_shade.gdshaderinc).
##
## The swarm's rings are pushed here (init_planets._push_swarm_shade) and from here onto each
## material that has asked to be kept in step (track): the planets' and moons' surfaces, the blur
## rings, the gas giants' rings, the belts' rocks.  transmission() works out what the shader does,
## for tests and for anything the CPU wants to know about.
##
## What is NOT in it: the structures drawn one by one round a body.  They are StandardMaterial3Ds,
## with their own maps and relief, which have no way in for it; a lane of them is in it once it has
## smeared into its ring, which is at the speeds a swarm is built at.

## In step with SWARM_MAX_RINGS in the shader.
const MAX_RINGS: int = 32

static var _center: Vector3 = Vector3.ZERO
static var _rings := PackedVector4Array()   # (plane normal, coverage), world space
static var _bands := PackedVector2Array()   # (band sine, radius)
static var _mats: Array = []                # WeakRefs to the materials kept in step

## Keep `mat` in step with the swarm, from now on.  Given what there is now at once.
static func track(mat: ShaderMaterial) -> void:
	if mat == null:
		return
	for w: WeakRef in _mats:
		if w.get_ref() == mat:
			_apply(mat)
			return
	_mats.append(weakref(mat))
	_apply(mat)

## The swarm's rings now: `rings` each (the normal of its plane in world space, how much of its
## band it covers), `bands` each (the sine of the band's half-width seen from the star, its radius
## in world units), about `center`, the star's centre in world space.  A ring that covers nothing
## is left out.
static func set_rings(center: Vector3, rings: PackedVector4Array, bands: PackedVector2Array) -> void:
	_center = center
	_rings = PackedVector4Array()
	_bands = PackedVector2Array()
	for k in range(mini(rings.size(), bands.size())):
		if rings[k].w > 0.0 and _rings.size() < MAX_RINGS:
			_rings.append(rings[k])
			_bands.append(bands[k])
	var kept: Array = []
	for w: WeakRef in _mats:
		var m: ShaderMaterial = w.get_ref()
		if m != null:
			_apply(m)
			kept.append(w)
	_mats = kept

## No swarm: what a new run starts from.
static func clear() -> void:
	set_rings(Vector3.ZERO, PackedVector4Array(), PackedVector2Array())

## How many rings cast any shade.
static func ring_count() -> int:
	return _rings.size()

## What the shader is given: the rings, padded to MAX_RINGS as its arrays are.
static func uniforms() -> Dictionary:
	var r := PackedVector4Array(_rings)
	var b := PackedVector2Array(_bands)
	r.resize(MAX_RINGS)
	b.resize(MAX_RINGS)
	return {"swarm_ring_count": _rings.size(), "swarm_center": _center,
		"swarm_ring": r, "swarm_band": b}

static func _apply(mat: ShaderMaterial) -> void:
	var u: Dictionary = uniforms()
	for key: String in u:
		mat.set_shader_parameter(key, u[key])

## How much of the star's light reaches `world_pos`, as the shader works it out, with a hard edge.
static func transmission(world_pos: Vector3) -> float:
	var rel: Vector3 = world_pos - _center
	var dist: float = rel.length()
	if dist < 1.0e-6:
		return 1.0
	var d: Vector3 = rel / dist
	var t: float = 1.0
	for k in range(_rings.size()):
		var ring: Vector4 = _rings[k]
		var band: Vector2 = _bands[k]
		if dist >= band.y and absf(d.dot(Vector3(ring.x, ring.y, ring.z))) < band.x:
			t *= 1.0 - ring.w
	return t
