class_name OrbitCamera
extends Camera3D
## Right-drag (or left-drag) to orbit, wheel to zoom, middle-drag to pan.
## While `follow` is on, the camera glides after `target_provider.call()`.

var target := Vector3.ZERO
var distance := 14.0
var yaw := 0.6
var pitch := -0.45
var follow := true
var target_provider: Callable


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	far = 500.0
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_LEFT):
			yaw -= event.relative.x * 0.006
			pitch = clampf(pitch - event.relative.y * 0.006, -1.5, 1.2)
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			follow = false
			var right := global_basis.x
			var fwd := Vector3(global_basis.z.x, 0, global_basis.z.z).normalized()
			target += (-right * event.relative.x + fwd * -event.relative.y) * distance * 0.0015
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(1.5, distance * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(150.0, distance * 1.1)


func _process(delta: float) -> void:
	if follow and target_provider.is_valid():
		var p: Vector3 = target_provider.call()
		if p.is_finite():
			target = target.lerp(p, clampf(delta * 2.5, 0.0, 1.0))
	_apply()


func _apply() -> void:
	var off := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw)) * distance
	look_at_from_position(target + off, target, Vector3.UP)
