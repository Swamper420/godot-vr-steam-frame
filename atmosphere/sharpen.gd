class_name AtmosphereSharpen
extends CompositorEffect
## gfx/upscaler "FSR 1.0" on the Mobile renderer: Godot only ships FSR for Forward+, so this runs FSR's
## sharpening stage (RCAS) on the low-resolution image before the engine's bilinear upscale.
## Attached to the environment only while it has something to do.

var sharpness := 0.8
var _rd: RenderingDevice
var _shader: Array[RID] = []
var _pipe := {}          # framebuffer format + pass -> RID
var _sampler: RID


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT


func _pipeline(i: int, fb: RID) -> RID:
	var k := Vector2i(i, _rd.framebuffer_get_format(fb))
	if not _pipe.has(k):
		var blend := RDPipelineColorBlendState.new()
		blend.attachments = [RDPipelineColorBlendStateAttachment.new()]
		_pipe[k] = _rd.render_pipeline_create(_shader[i], k.y, RenderingDevice.INVALID_FORMAT_ID, RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,
				RDPipelineRasterizationState.new(), RDPipelineMultisampleState.new(), RDPipelineDepthStencilState.new(), blend)
	return _pipe[k]


func _pass(i: int, from: RID, to: RID) -> void:
	var fb := FramebufferCacheRD.get_cache_multipass([to], [], 1)
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.add_id(_sampler)
	u.add_id(from)
	var pc := PackedFloat32Array([sharpness, 0, 0, 0]).to_byte_array()
	var dl := _rd.draw_list_begin(fb, RenderingDevice.DRAW_IGNORE_COLOR_ALL)
	_rd.draw_list_bind_render_pipeline(dl, _pipeline(i, fb))
	_rd.draw_list_bind_uniform_set(dl, UniformSetCacheRD.get_cache(_shader[i], 0, [u]), 0)
	_rd.draw_list_set_push_constant(dl, pc, pc.size())
	_rd.draw_list_draw(dl, false, 1, 3)
	_rd.draw_list_end()


func _render_callback(_type: int, data: RenderData) -> void:
	var b := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if b == null or b.get_view_count() > 1 or b.get_internal_size() == b.get_target_size() or sharpness <= 0.0:
		return
	if _rd == null:
		_rd = RenderingServer.get_rendering_device()
		var file: RDShaderFile = load("res://atmosphere/shaders/sharpen.glsl")
		_shader = [_rd.shader_create_from_spirv(file.get_spirv("copy")), _rd.shader_create_from_spirv(file.get_spirv("sharpen"))]
		_sampler = _rd.sampler_create(RDSamplerState.new())
	var color := b.get_color_layer(0)
	if not b.has_texture("atmosphere", "sharpen"):
		b.create_texture("atmosphere", "sharpen", _rd.texture_get_format(color).format,
				RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT,
				RenderingDevice.TEXTURE_SAMPLES_1, b.get_internal_size(), 1, 1, true, false)
	var tmp := b.get_texture("atmosphere", "sharpen")
	_pass(0, color, tmp)
	_pass(1, tmp, color)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		for s in _shader:
			_rd.free_rid(s)   # pipelines go with their shader
		_rd.free_rid(_sampler)
