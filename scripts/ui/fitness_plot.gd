class_name FitnessPlot
extends Control
## Best (gold) and mean (teal) fitness per generation.

var history: Array = []


func _ready() -> void:
	custom_minimum_size = Vector2(320, 150)


func set_history(h: Array) -> void:
	history = h
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0, 0, 0, 0.35))
	var font := get_theme_default_font()
	if history.is_empty():
		draw_string(font, Vector2(8, 20), "fitness plot (after first generation)", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.6))
		return
	var max_f := 0.01
	for s in history:
		max_f = maxf(max_f, s.best)
	var pad := Vector2(34, 10)
	var w := size.x - pad.x - 8
	var h := size.y - pad.y * 2
	var n := history.size()
	var best_pts := PackedVector2Array()
	var mean_pts := PackedVector2Array()
	for i in n:
		var x := pad.x + (w * i / maxf(1.0, n - 1.0))
		best_pts.append(Vector2(x, pad.y + h * (1.0 - history[i].best / max_f)))
		mean_pts.append(Vector2(x, pad.y + h * (1.0 - history[i].mean / max_f)))
	draw_line(Vector2(pad.x, pad.y + h), Vector2(pad.x + w, pad.y + h), Color(1, 1, 1, 0.3))
	draw_string(font, Vector2(2, pad.y + 10), "%.1f" % max_f, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.7))
	draw_string(font, Vector2(2, pad.y + h), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.7))
	if n > 1:
		draw_polyline(mean_pts, Color(0.3, 0.8, 0.75), 2.0, true)
		draw_polyline(best_pts, Color(1.0, 0.8, 0.3), 2.0, true)
	else:
		draw_circle(best_pts[0], 3, Color(1.0, 0.8, 0.3))
		draw_circle(mean_pts[0], 3, Color(0.3, 0.8, 0.75))
	draw_string(font, Vector2(pad.x + 6, size.y - 4), "best", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.8, 0.3))
	draw_string(font, Vector2(pad.x + 46, size.y - 4), "mean", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.3, 0.8, 0.75))
