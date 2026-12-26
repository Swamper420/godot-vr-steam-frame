extends CompositorEffect
## Saves both eye layers of a multiview render as one side-by-side PNG (tone mapping not applied).
var path := ""
func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = false
func _render_callback(_t: int, data: RenderData) -> void:
	if path == "": return
	var f := path
	path = ""
	var sb := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var rd := RenderingServer.get_rendering_device()
	var out: Image
	for v in sb.get_view_count():
		var tex := sb.get_color_layer(v)
		var fm := rd.texture_get_format(tex)
		var b := rd.texture_get_data(tex, 0)
		var img := Image.create_empty(fm.width, fm.height, false, Image.FORMAT_RGBA8)
		if fm.format == RenderingDevice.DATA_FORMAT_A2B10G10R10_UNORM_PACK32:
			var px := PackedByteArray()
			px.resize(fm.width * fm.height * 4)
			for i in fm.width * fm.height:
				var p := b.decode_u32(i * 4)
				for c in 3: px[i * 4 + c] = int(255.0 * pow(minf(((p >> (c * 10)) & 1023) / 1023.0 * 2.0, 1.0), 0.45))
				px[i * 4 + 3] = 255
			img = Image.create_from_data(fm.width, fm.height, false, Image.FORMAT_RGBA8, px)
		else:
			img = Image.create_from_data(fm.width, fm.height, false, Image.FORMAT_RGBAH, b)
			img.convert(Image.FORMAT_RGBAF)
			img.linear_to_srgb() if img.get_format() == Image.FORMAT_RGBA8 else img.convert(Image.FORMAT_RGBA8)
		if out == null: out = Image.create_empty(fm.width * sb.get_view_count(), fm.height, false, Image.FORMAT_RGBA8)
		out.blit_rect(img, Rect2i(0, 0, fm.width, fm.height), Vector2i(v * fm.width, 0))
	print("eyes ", f, " views ", sb.get_view_count(), " ", out.save_png(f))
