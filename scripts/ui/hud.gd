class_name Hud
extends CanvasLayer
## On-screen controls and statistics.

signal start_requested(kind: int, population: int, seed_value: int, trial_time: float)
signal pause_toggled
signal speed_changed(v: float)
signal replay_requested
signal save_requested
signal load_requested(path: String)

var env_option: OptionButton
var pop_spin: SpinBox
var sym_check: CheckBox
var seed_spin: SpinBox
var trial_spin: SpinBox
var pause_btn: Button
var replay_btn: Button
var speed_label: Label
var speed_slider: HSlider
var status_label: Label
var stats_label: Label
var plot: FitnessPlot
var genome_text: RichTextLabel
var file_dialog: FileDialog


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.82)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var title := Label.new()
	title.text = "Evolving Virtual Creatures"
	title.add_theme_font_size_override("font_size", 18)
	v.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 2
	v.add_child(grid)
	env_option = OptionButton.new()
	env_option.add_item("Land (walking)", SimEnvironment.Kind.LAND)
	env_option.add_item("Water (swimming)", SimEnvironment.Kind.WATER)
	_row(grid, "Environment", env_option)
	sym_check = CheckBox.new()
	sym_check.text = "symmetric gene (mirrored twins)"
	sym_check.tooltip_text = "Off = Sims (1994). On = connections may grow a mirrored twin limb that moves in sync."
	_row(grid, "Genome", sym_check)
	pop_spin = _spin(10, 300, 100, 10)
	_row(grid, "Population", pop_spin)
	trial_spin = _spin(3, 30, 10, 1)
	_row(grid, "Trial (sim s)", trial_spin)
	seed_spin = _spin(-1, 99999, -1, 1)
	_row(grid, "Seed (-1=random)", seed_spin)

	var start_btn := Button.new()
	start_btn.text = "Start new evolution"
	start_btn.pressed.connect(func(): start_requested.emit(env_option.get_selected_id(), int(pop_spin.value), int(seed_spin.value), trial_spin.value))
	v.add_child(start_btn)

	var h := HBoxContainer.new()
	v.add_child(h)
	pause_btn = Button.new()
	pause_btn.text = "Pause"
	pause_btn.pressed.connect(func(): pause_toggled.emit())
	h.add_child(pause_btn)
	replay_btn = Button.new()
	replay_btn.text = "Watch best"
	replay_btn.pressed.connect(func(): replay_requested.emit())
	h.add_child(replay_btn)
	var save_btn := Button.new()
	save_btn.text = "Save best"
	save_btn.pressed.connect(func(): save_requested.emit())
	h.add_child(save_btn)
	var load_btn := Button.new()
	load_btn.text = "Load…"
	load_btn.pressed.connect(func(): file_dialog.popup_centered(Vector2i(800, 500)))
	h.add_child(load_btn)

	var sh := HBoxContainer.new()
	v.add_child(sh)
	speed_label = Label.new()
	speed_label.custom_minimum_size.x = 90
	sh.add_child(speed_label)
	var slider := HSlider.new()
	speed_slider = slider
	slider.min_value = 1
	slider.max_value = 40
	slider.step = 1
	slider.value = 4
	slider.custom_minimum_size.x = 220
	slider.value_changed.connect(func(x): _set_speed_label(x); speed_changed.emit(x))
	sh.add_child(slider)
	_set_speed_label(4)

	status_label = Label.new()
	v.add_child(status_label)
	stats_label = Label.new()
	v.add_child(stats_label)
	plot = FitnessPlot.new()
	v.add_child(plot)

	var show_genome := CheckButton.new()
	show_genome.text = "Show best genotype graph"
	v.add_child(show_genome)
	genome_text = RichTextLabel.new()
	genome_text.custom_minimum_size = Vector2(380, 260)
	genome_text.visible = false
	genome_text.add_theme_font_size_override("normal_font_size", 11)
	show_genome.toggled.connect(func(on): genome_text.visible = on)
	v.add_child(genome_text)

	var help := Label.new()
	help.text = "Drag: orbit · Wheel: zoom · Middle-drag: pan · F: follow leader · Space: pause"
	help.add_theme_font_size_override("font_size", 11)
	help.modulate = Color(1, 1, 1, 0.6)
	v.add_child(help)

	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.filters = PackedStringArray(["*.json ; Genome JSON"])
	file_dialog.current_dir = ProjectSettings.globalize_path("user://")
	file_dialog.file_selected.connect(func(p): load_requested.emit(p))
	add_child(file_dialog)


func _row(grid: GridContainer, label: String, ctrl: Control) -> void:
	var l := Label.new()
	l.text = label
	grid.add_child(l)
	grid.add_child(ctrl)


func _spin(lo: float, hi: float, val: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	return s


func _set_speed_label(x: float) -> void:
	speed_label.text = "Speed %dx" % int(x)
