extends SceneTree
## Converts gen/*.bin into compressed ArrayMeshes: godot --headless -s <abs path> -- <bin_dir>

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".bin"):
			_file(dir + "/" + f)
	var info := {}
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".json"):
			info[f.get_basename()] = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + f))
	var o := FileAccess.open("res://snowmen/models/kinds.json", FileAccess.WRITE)
	o.store_string(JSON.stringify(info, "\t"))
	o.close()
	quit()

func _file(path: String) -> void:
	var b := FileAccess.get_file_as_bytes(path)
	var hl := b.decode_u32(0)
	var hdr: Dictionary = JSON.parse_string(b.slice(4, 4 + hl).get_string_from_utf8())
	var off := 4 + hl
	for name: String in hdr:
		for lod in hdr[name].size():
			var h: Dictionary = hdr[name][lod]
			var n := int(h.vn)
			var v := b.slice(off + int(h.vo), off + int(h.vo) + n * 88).to_float32_array()
			var idx := b.slice(off + int(h.io), off + int(h.io) + int(h.inn) * 4).to_int32_array()
			var P := PackedVector3Array(); var N := PackedVector3Array(); var T := PackedFloat32Array(); var C := PackedColorArray()
			var U := PackedVector2Array(); var U2 := PackedVector2Array(); var X := PackedFloat32Array()
			P.resize(n); N.resize(n); C.resize(n); U.resize(n); U2.resize(n)
			for i in n:
				var o := i * 22
				P[i] = Vector3(v[o], v[o + 1], v[o + 2]); N[i] = Vector3(v[o + 3], v[o + 4], v[o + 5])
				T.append_array(v.slice(o + 6, o + 10))
				C[i] = Color(v[o + 10] * 0.5, v[o + 11] * 0.5, v[o + 12] * 0.5, v[o + 13]) # shader doubles it
				U[i] = Vector2(v[o + 14], v[o + 15]); U2[i] = Vector2(v[o + 16], v[o + 17])
				X.append_array(v.slice(o + 18, o + 22))
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = P; a[Mesh.ARRAY_NORMAL] = N; a[Mesh.ARRAY_TANGENT] = T; a[Mesh.ARRAY_COLOR] = C
			a[Mesh.ARRAY_TEX_UV] = U; a[Mesh.ARRAY_TEX_UV2] = U2; a[Mesh.ARRAY_INDEX] = idx
			a[Mesh.ARRAY_CUSTOM0] = X
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			m.resource_name = name
			var err := ResourceSaver.save(m, "res://snowmen/models/%s_%d.res" % [name, lod], ResourceSaver.FLAG_COMPRESS)
			print(name, " ", lod, " v=", n, " t=", idx.size() / 3, " ", error_string(err))
