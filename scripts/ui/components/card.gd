class_name Card
extends PanelContainer
## Rounded, elevated surface. Content goes in `body` (a VBoxContainer).
##   var c := Card.new()          # elevation 1, radius lg
##   c.body.add_child(...)

var body: VBoxContainer


func _init(elevation := 1, radius := Tokens.R_LG, pad := Tokens.S5, separation := Tokens.S3) -> void:
	add_theme_stylebox_override("panel", Tokens.box(Pal.c("card"), radius, elevation, pad))
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", separation)
	add_child(body)
	resized.connect(func(): pivot_offset = size / 2.0)


## Accent outline, e.g. for the selected item in a list.
func set_highlight(on: bool, color := Color()) -> void:
	var sb := get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	sb.set_border_width_all(5 if on else 0)
	sb.border_color = Pal.c("accent") if color == Color() else color
	add_theme_stylebox_override("panel", sb)
