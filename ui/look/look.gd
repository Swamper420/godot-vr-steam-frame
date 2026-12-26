class_name UiLook
extends RefCounted
## The visual identity: a frosted window on a winter evening, cobalt enamel street signs, one warm lamp.
## All colours, type sizes, icons and the generated Theme live here.

const Icons := preload("res://ui/icons/icons.gd")
const ICON_TEX := preload("res://ui/icons/icons.png")
const DISPLAY := preload("res://ui/fonts/Federant-Regular.ttf")
const TEXT := preload("res://ui/fonts/AtkinsonHyperlegibleNext.ttf")
const TEX_BLUE := preload("res://ui/look/plate_blue.png")
const TEX_LAMP := preload("res://ui/look/plate_lamp.png")
const TEX_CARD := preload("res://ui/look/plate_card.png")
const TEX_CARD_ON := preload("res://ui/look/plate_card_on.png")
const TEX_PANE := preload("res://ui/look/plate_pane.png")
const TEX_FROST := preload("res://ui/look/frost.png")

# palette (night glass, enamel, snow, lamp). High contrast swaps the first block.
static var NIGHT := Color("0a1424")
static var GLASS := Color("0f1c32")
static var RAISED := Color("182b49")
static var RAISED_HI := Color("23406a")
static var LINE := Color("46628f")
static var MIST := Color("b9c8dc")
const ENAMEL := Color("1e4a8a")
const SNOW := Color("f3f7fc")
const LAMP := Color("ffb450")
const LAMP_DARK := Color("3a2206")
const EMBER := Color("ff8a6e")
const PINE := Color("93dcb4")
const ICE := Color("9ccbf5")

const TEAM_SETS := [ # access/colorblind -> [none, red, blue, snowmen]
	[Color(0.93, 0.95, 1.0), Color(0.95, 0.24, 0.20), Color(0.20, 0.50, 1.0), Color(0.62, 0.95, 1.0)],
	[Color(0.93, 0.95, 1.0), Color(1.0, 0.55, 0.05), Color(0.05, 0.42, 0.95), Color(0.62, 0.95, 1.0)],
	[Color(0.93, 0.95, 1.0), Color(0.98, 0.86, 0.12), Color(0.52, 0.22, 0.85), Color(0.62, 0.95, 1.0)],
	[Color(0.70, 0.78, 0.88), Color(0.97, 0.97, 0.97), Color(0.10, 0.10, 0.12), Color(0.62, 0.95, 1.0)],
]
const TEAM_NAMES := [["No team", "Red", "Blue", "Snowmen"], ["No team", "Orange", "Blue", "Snowmen"],
	["No team", "Yellow", "Purple", "Snowmen"], ["No team", "White", "Black", "Snowmen"]]
const TEAM_ICONS := ["team_none", "team_red", "team_blue", "snowman"]

static var text_scale := 1.0
static var high_contrast := false
static var reduce_motion := false
static var _text_fonts := {}
static var _display_font: Font
static var _icon_cache := {}
static var _theme: Theme


## Font size in UI units after the player's text size option.
static func fs(px: float) -> int:
	return maxi(8, roundi(px * text_scale))


static func font(weight := 450) -> Font:
	if not _text_fonts.has(weight):
		var f := FontVariation.new()
		f.base_font = TEXT
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_text_fonts[weight] = f
	return _text_fonts[weight]


static func display() -> Font:
	if _display_font == null:
		var f := FontVariation.new()
		f.base_font = DISPLAY
		f.variation_embolden = 0.35
		f.fallbacks = [font(650)]
		_display_font = f
	return _display_font


static func icon_region(n: String) -> Rect2:
	var i: int = Icons.INDEX.get(n, Icons.INDEX.info)
	return Rect2(i % Icons.COLS * Icons.CELL, floorf(float(i) / Icons.COLS) * Icons.CELL, Icons.CELL, Icons.CELL)


static func icon(n: String) -> AtlasTexture:
	if not _icon_cache.has(n):
		var a := AtlasTexture.new()
		a.atlas = ICON_TEX
		a.region = icon_region(n)
		_icon_cache[n] = a
	return _icon_cache[n]


static func draw_icon(c: CanvasItem, n: String, r: Rect2, col := Color.WHITE) -> void:
	c.draw_texture_rect_region(ICON_TEX, r, icon_region(n), col)


static func text_on(bg: Color) -> Color:
	return LAMP_DARK if bg.get_luminance() > 0.45 else SNOW


static func box(bg: Color, border := Color.TRANSPARENT, w := 0, pad := Vector4(16, 10, 16, 10), radius := 5) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	s.anti_aliasing_size = 0.75
	return s


static func focus_box(radius := 7, grow := 4.0) -> StyleBoxFlat:
	var s := box(Color.TRANSPARENT, LAMP, 3, Vector4.ZERO, radius)
	s.draw_center = false
	s.set_expand_margin_all(grow)
	return s


## Re-reads accessibility settings. Returns true if the theme object must be reassigned.
static func configure(scale: float, contrast: bool, motion: bool) -> void:
	text_scale = scale
	high_contrast = contrast
	reduce_motion = motion
	NIGHT = Color.BLACK if contrast else Color("0a1424")
	GLASS = Color("02060d") if contrast else Color("0f1c32")
	RAISED = Color("0c1a30") if contrast else Color("182b49")
	RAISED_HI = Color("1f4680") if contrast else Color("23406a")
	LINE = Color("a8bedd") if contrast else Color("46628f")
	MIST = Color("eaf1fb") if contrast else Color("b9c8dc")
	_theme = null


static func theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = font(450)
	t.default_font_size = fs(26)
	# labels
	t.set_color("font_color", "Label", SNOW)
	t.set_constant("line_spacing", "Label", 2)
	for v in [["Small", 24, 450, MIST], ["Body", 26, 450, SNOW], ["Dim", 26, 450, MIST], ["Strong", 28, 650, SNOW],
			["Group", 26, 650, ICE], ["Num", 28, 650, SNOW], ["Error", 26, 550, EMBER], ["Ok", 26, 600, PINE]]:
		var n: String = v[0] + "Label"
		t.set_type_variation(n, "Label")
		t.set_font_size("font_size", n, fs(v[1]))
		t.set_font("font", n, font(v[2]))
		t.set_color("font_color", n, v[3])
	for v in [["Title", 44, SNOW], ["Head", 36, SNOW], ["Huge", 128, SNOW], ["Big", 64, SNOW], ["Lamp", 36, LAMP]]:
		var n: String = v[0] + "Label"
		t.set_type_variation(n, "Label")
		t.set_font_size("font_size", n, fs(v[1]) if v[1] < 100 else int(v[1]))
		t.set_font("font", n, display())
		t.set_color("font_color", n, v[2])
	# buttons
	_button(t, "Button", box(RAISED, LINE, 2), box(RAISED_HI, ICE, 2), box(ENAMEL, SNOW, 2), box(Color(RAISED, 0.35), Color(LINE, 0.4), 2), SNOW, font(600), 27)
	_button(t, "GhostButton", box(Color.TRANSPARENT), box(RAISED_HI), box(ENAMEL), box(Color.TRANSPARENT), SNOW, font(600), 27)
	_button(t, "RailButton", box(Color.TRANSPARENT, Color.TRANSPARENT, 0, Vector4(16, 8, 12, 8)), box(RAISED_HI, Color.TRANSPARENT, 0, Vector4(16, 8, 12, 8)),
		box(ENAMEL, Color.TRANSPARENT, 0, Vector4(16, 8, 12, 8)), box(Color.TRANSPARENT), SNOW, font(550), 26)
	var pad := Vector4(34, 16, 34, 16)
	_button(t, "PlateButton", UiPlateBox.new(TEX_BLUE, pad), UiPlateBox.new(TEX_BLUE, pad, Color(1.22, 1.22, 1.22)), UiPlateBox.new(TEX_BLUE, pad, Color(0.8, 0.8, 0.8)),
		UiPlateBox.new(TEX_CARD, pad, Color(1, 1, 1, 0.45)), SNOW, display(), 34)
	_button(t, "LampButton", UiPlateBox.new(TEX_LAMP, pad), UiPlateBox.new(TEX_LAMP, pad, Color(1.0, 1.08, 1.2)), UiPlateBox.new(TEX_LAMP, pad, Color(0.85, 0.82, 0.8)),
		UiPlateBox.new(TEX_CARD, pad, Color(1, 1, 1, 0.45)), LAMP_DARK, display(), 34)
	var cp := Vector4(24, 20, 24, 20)
	_button(t, "CardButton", UiPlateBox.new(TEX_CARD, cp), UiPlateBox.new(TEX_CARD, cp, Color(1.3, 1.3, 1.3)), UiPlateBox.new(TEX_CARD_ON, cp),
		UiPlateBox.new(TEX_CARD, cp, Color(1, 1, 1, 0.45)), SNOW, display(), 32)
	var np := Vector4(26, 5, 30, 5)
	var nh := box(Color(ENAMEL, 0.45), Color.TRANSPARENT, 0, np, 4)
	_button(t, "NavButton", box(Color.TRANSPARENT, Color.TRANSPARENT, 0, np), nh, box(Color(ENAMEL, 0.8), Color.TRANSPARENT, 0, np, 4), box(Color.TRANSPARENT, Color.TRANSPARENT, 0, np), SNOW, display(), 36)
	var nf := box(Color(ENAMEL, 0.6), LAMP, 0, np, 4)
	nf.border_width_left = 7
	t.set_stylebox("focus", "NavButton", nf)
	t.set_constant("icon_max_width", "NavButton", fs(40))
	t.set_constant("h_separation", "NavButton", 20)
	for n in ["PlateButton", "LampButton", "CardButton"]:
		t.set_stylebox("focus", n, focus_box(8, 5))
	# panels
	t.set_stylebox("panel", "PanelContainer", box(Color(GLASS, 1.0 if high_contrast else 0.72), LINE, 1, Vector4(22, 18, 22, 18), 6))
	t.set_type_variation("RowPanel", "PanelContainer")
	t.set_stylebox("panel", "RowPanel", box(Color(RAISED, 0.55), Color.TRANSPARENT, 0, Vector4(18, 6, 12, 6), 5))
	t.set_type_variation("PlatePanel", "PanelContainer")
	t.set_stylebox("panel", "PlatePanel", UiPlateBox.new(TEX_BLUE, Vector4(36, 12, 36, 14)))
	t.set_type_variation("PanePanel", "PanelContainer")
	t.set_stylebox("panel", "PanePanel", UiPlateBox.new(TEX_PANE, Vector4(32, 28, 32, 28)))
	t.set_type_variation("DialogPanel", "PanelContainer")
	var dlg := UiPlateBox.new(TEX_PANE, Vector4(48, 42, 48, 42), Color(1.25, 1.25, 1.25))
	t.set_stylebox("panel", "DialogPanel", dlg)
	# text entry
	t.set_stylebox("normal", "LineEdit", box(NIGHT, LINE, 2, Vector4(16, 10, 16, 10)))
	t.set_stylebox("read_only", "LineEdit", box(Color(NIGHT, 0.5), Color(LINE, 0.4), 2, Vector4(16, 10, 16, 10)))
	t.set_stylebox("focus", "LineEdit", focus_box())
	t.set_color("font_color", "LineEdit", SNOW)
	t.set_color("font_uneditable_color", "LineEdit", MIST)
	t.set_color("font_placeholder_color", "LineEdit", Color(MIST, 0.8))
	t.set_color("caret_color", "LineEdit", LAMP)
	t.set_color("selection_color", "LineEdit", ENAMEL)
	t.set_constant("caret_width", "LineEdit", 3)
	t.set_font_size("font_size", "LineEdit", fs(27))
	# scroll bars: wide enough to grab with a laser
	for bar in ["VScrollBar", "HScrollBar"]:
		var pv := Vector4(9, 9, 9, 9)
		t.set_stylebox("scroll", bar, box(Color(NIGHT, 0.6), Color.TRANSPARENT, 0, pv, 9))
		t.set_stylebox("scroll_focus", bar, box(Color(NIGHT, 0.6), LAMP, 2, pv, 9))
		t.set_stylebox("grabber", bar, box(LINE, Color.TRANSPARENT, 0, pv, 9))
		t.set_stylebox("grabber_highlight", bar, box(ICE, Color.TRANSPARENT, 0, pv, 9))
		t.set_stylebox("grabber_pressed", bar, box(SNOW, Color.TRANSPARENT, 0, pv, 9))
		for ic in ["increment", "decrement", "increment_highlight", "decrement_highlight", "increment_pressed", "decrement_pressed"]:
			t.set_icon(ic, bar, PlaceholderTexture2D.new())
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("focus", "ScrollContainer", focus_box(6, 2))
	for c in ["VBoxContainer", "HBoxContainer"]:
		t.set_constant("separation", c, 12)
	for c in ["HFlowContainer", "GridContainer"]:
		t.set_constant("h_separation", c, 14)
		t.set_constant("v_separation", c, 14)
	return t


static func _button(t: Theme, type: String, n: StyleBox, h: StyleBox, p: StyleBox, d: StyleBox, col: Color, f: Font, size: int) -> void:
	if type != "Button":
		t.set_type_variation(type, "Button")
	t.set_stylebox("normal", type, n)
	t.set_stylebox("hover", type, h)
	t.set_stylebox("pressed", type, p)
	t.set_stylebox("hover_pressed", type, p)
	t.set_stylebox("disabled", type, d)
	t.set_stylebox("focus", type, focus_box())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color",
			"icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		t.set_color(c, type, col)
	t.set_color("font_disabled_color", type, Color(MIST, 0.65))
	t.set_color("icon_disabled_color", type, Color(MIST, 0.5))
	t.set_font("font", type, f)
	t.set_font_size("font_size", type, fs(size))
	t.set_constant("icon_max_width", type, fs(34))
	t.set_constant("h_separation", type, 12)
	t.set_constant("align_to_largest_stylebox", type, 0)
