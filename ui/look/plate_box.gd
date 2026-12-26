class_name UiPlateBox
extends StyleBox
## Enamel street-sign plate: a nine-patch drawn at 1/3 scale so corners stay crisp at 2x density.

const M := 36.0          # corner size in UI units
const S := 3.0           # texture px per UI unit
@export var texture: Texture2D
@export var modulate := Color.WHITE
@export var bleed := 0.0
@export var k := 1.0             # corner scale, for small HUDs


func _init(tex: Texture2D = null, pad := Vector4(24, 14, 24, 14), tint := Color.WHITE, grow := 0.0, scale := 1.0) -> void:
	texture = tex
	modulate = tint
	bleed = grow
	k = scale
	content_margin_left = pad.x
	content_margin_top = pad.y
	content_margin_right = pad.z
	content_margin_bottom = pad.w


func _draw(ci: RID, r: Rect2) -> void:
	if texture == null:
		return
	r = r.grow(bleed)
	var m := minf(M * k, minf(r.size.x, r.size.y) * 0.5)
	var px := S / k
	var t := texture.get_size().x
	var tm := m * px
	var xs := [r.position.x, r.position.x + m, r.end.x - m, r.end.x]
	var ys := [r.position.y, r.position.y + m, r.end.y - m, r.end.y]
	var us := [0.0, tm, t - tm, t]
	for i in 3:
		for j in 3:
			var d := Rect2(xs[i], ys[j], xs[i + 1] - xs[i], ys[j + 1] - ys[j])
			if d.size.x > 0.01 and d.size.y > 0.01:
				# the middle is uniform along its length: sample at native scale so the line stays sharp
				var src := Rect2(us[i], us[j], us[i + 1] - us[i], us[j + 1] - us[j])
				if i == 1:
					src = src.grow_individual(-maxf(0.0, (src.size.x - d.size.x * px) * 0.5), 0, -maxf(0.0, (src.size.x - d.size.x * px) * 0.5), 0)
				if j == 1:
					src = src.grow_individual(0, -maxf(0.0, (src.size.y - d.size.y * px) * 0.5), 0, -maxf(0.0, (src.size.y - d.size.y * px) * 0.5))
				texture.draw_rect_region(ci, d, src, modulate)
