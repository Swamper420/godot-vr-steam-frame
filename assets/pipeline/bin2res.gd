extends SceneTree
## godot --headless --script assets/pipeline/bin2res.gd -- <prefix> : packs build_props.py output into assets/props.res
func _init() -> void:
	var pre: String = OS.get_cmdline_user_args()[0]
	var blob := FileAccess.get_file_as_bytes(pre + ".bin")
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pre + ".json"))
	var out := {}
	var f := func(r: Array) -> PackedByteArray: return blob.slice(int(r[0]), int(r[0]) + int(r[1]))
	for n: String in meta:
		var m: Dictionary = meta[n]
		var lods: Array[PackedInt32Array] = []
		for i: Array in m.i:
			lods.append((f.call(i) as PackedByteArray).to_int32_array())
		out[n] = {
			foliage = m.kind == "foliage", v = (f.call(m.v) as PackedByteArray).to_vector3_array(), n = (f.call(m.n) as PackedByteArray).to_vector3_array(),
			uv = (f.call(m.uv) as PackedByteArray).to_vector2_array(), c = (f.call(m.c) as PackedByteArray).to_color_array(),
			k = (f.call(m.k) as PackedByteArray).to_float32_array(), lods = lods,
			aabb = AABB(Vector3(m.min[0], m.min[1], m.min[2]), Vector3(m.max[0] - m.min[0], m.max[1] - m.min[1], m.max[2] - m.min[2]))}
	var res := Resource.new()
	res.set_meta("props", out)
	print("saved ", ResourceSaver.save(res, "res://assets/props.res", ResourceSaver.FLAG_COMPRESS))
	quit()
