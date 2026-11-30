class_name VillageTheme3D
extends RefCounted
## Consistent original 3D palette. The original 2D screen styles remain usable.
static func panel(color: Color = Color(0.075, 0.12, 0.13, 0.97)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color(0.66, 0.54, 0.32)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style

static func build() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 21
	theme.set_color("font_color", "Label", Color(0.97, 0.94, 0.87))
	theme.set_color("font_color", "Button", Color(0.97, 0.94, 0.87))
	theme.set_stylebox("panel", "PanelContainer", panel())
	theme.set_stylebox("normal", "Button", panel(Color(0.15, 0.26, 0.25)))
	theme.set_stylebox("hover", "Button", panel(Color(0.23, 0.38, 0.33)))
	theme.set_stylebox("pressed", "Button", panel(Color(0.10, 0.19, 0.19)))
	theme.set_stylebox("disabled", "Button", panel(Color(0.18, 0.20, 0.20)))
	theme.set_stylebox("focus", "Button", panel(Color(0.23, 0.34, 0.25)))
	return theme
