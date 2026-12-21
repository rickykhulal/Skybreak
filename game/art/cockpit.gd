extends Node3D
## Static single-seat interior. Its local origin is the pilot eye point, facing -Z.
## Attach this node independently of the external aircraft mesh and place its
## transform at player.position + player.basis * player.get_meta("cockpit").
## All coordinates below are metres relative to that eye point.

@export var eye_origin := Vector3.ZERO

var speed_needle: MeshInstance3D
var altitude_needle: MeshInstance3D
var heading_needle: MeshInstance3D
var power_bar: MeshInstance3D
var instruments: Node3D

var hull_material: StandardMaterial3D
var trim_material: StandardMaterial3D
var cyan_material: StandardMaterial3D
var gold_material: StandardMaterial3D
var screen_material: StandardMaterial3D
var glass_material: StandardMaterial3D

func _ready() -> void:
	_build_materials()
	_build_canopy_frame()
	_build_dashboard()
	_build_controls()
	_build_hud_glass()

func camera_origin() -> Vector3:
	return eye_origin

func update_instruments(speed_mps: float, altitude_m: float, heading_rad: float, power: float) -> void:
	if not is_instance_valid(speed_needle):
		return
	var speed_ratio := clampf(speed_mps / 500.0, 0.0, 1.0)
	var altitude_ratio := clampf(altitude_m / 10000.0, 0.0, 1.0)
	speed_needle.rotation.y = deg_to_rad(-135.0 + speed_ratio * 270.0)
	altitude_needle.rotation.y = deg_to_rad(-135.0 + altitude_ratio * 270.0)
	heading_needle.rotation.y = -wrapf(heading_rad, -PI, PI)
	var power_ratio := clampf(power, 0.0, 1.0)
	power_bar.scale.x = power_ratio
	power_bar.position.x = -0.245 + 0.125 * power_ratio

func _build_materials() -> void:
	hull_material = _material(Color("0b1825"), 0.65, 0.48)
	trim_material = _material(Color("26394b"), 0.72, 0.38)
	cyan_material = _material(Color("79eede"), 0.24, 0.3, Color("79eede"), 0.18)
	gold_material = _material(Color("ffb338"), 0.24, 0.38, Color("ffb338"), 0.11)
	screen_material = _material(Color("102b39"), 0.3, 0.28, Color("2b8e84"), 0.22)
	glass_material = _material(Color(0.13, 0.63, 0.67, 0.2), 0.0, 0.12, Color(0.13, 0.5, 0.54), 0.05)
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	glass_material.cull_mode = BaseMaterial3D.CULL_DISABLED

func _material(color: Color, metallic: float, roughness: float, emission := Color.BLACK, energy := 0.0) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = metallic
	result.roughness = roughness
	if energy > 0.0:
		result.emission_enabled = true
		result.emission = emission
		result.emission_energy_multiplier = energy
	return result

func _box(parent: Node3D, label: String, size: Vector3, at: Vector3, material: Material, euler := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.rotation = euler
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

func _beam(parent: Node3D, label: String, start: Vector3, finish: Vector3, width: float, depth: float, material: Material) -> void:
	var direction := finish - start
	if direction.length_squared() < 0.0001:
		return
	var angle := atan2(direction.z, direction.y)
	_box(parent, label, Vector3(width, direction.length(), depth), (start + finish) * 0.5, material, Vector3(angle, 0.0, 0.0))

func _build_canopy_frame() -> void:
	var frame := Node3D.new()
	frame.name = "CanopyFrame"
	add_child(frame)
	for side in [-1.0, 1.0]:
		var lower := Vector3(side * 0.68, -0.50, -0.16)
		var upper := Vector3(side * 0.51, 0.31, -1.56)
		_beam(frame, "CanopySide", lower, upper, 0.060, 0.060, hull_material)
		_beam(frame, "CanopyInnerTrim", lower + Vector3(-side * 0.034, 0.0, 0.0), upper + Vector3(-side * 0.026, 0.0, 0.0), 0.018, 0.024, gold_material)
		_box(frame, "SideSill", Vector3(0.17, 0.105, 0.82), Vector3(side * 0.62, -0.51, -0.27), trim_material, Vector3(0.12, 0.0, side * -0.08))
		_box(frame, "CanopyLatch", Vector3(0.055, 0.08, 0.06), Vector3(side * 0.59, -0.40, -0.33), gold_material)
	_box(frame, "UpperBrow", Vector3(1.10, 0.058, 0.074), Vector3(0.0, 0.34, -1.58), hull_material)
	_box(frame, "BrowHighlight", Vector3(0.86, 0.014, 0.018), Vector3(0.0, 0.306, -1.535), trim_material)
	_box(frame, "LowerCrossmember", Vector3(1.22, 0.105, 0.12), Vector3(0.0, -0.91, -0.18), hull_material)

func _build_dashboard() -> void:
	instruments = Node3D.new()
	instruments.name = "FlightInstruments"
	instruments.position = Vector3(0.0, -0.42, -1.02)
	instruments.rotation.x = 0.34
	add_child(instruments)
	_box(instruments, "InstrumentPanel", Vector3(1.46, 0.18, 0.62), Vector3.ZERO, hull_material)
	_box(instruments, "PanelFrontLip", Vector3(1.35, 0.035, 0.06), Vector3(0.0, 0.095, -0.28), trim_material)
	_box(instruments, "PanelGoldEdge", Vector3(1.16, 0.013, 0.014), Vector3(0.0, 0.108, -0.245), gold_material)

	# Two physical dials provide moving speed and altitude needles.
	var dial_x := [-0.49, 0.49]
	for index in 2:
		var center_x: float = dial_x[index]
		var face := MeshInstance3D.new()
		face.name = "SpeedDial" if index == 0 else "AltitudeDial"
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.091
		cylinder.bottom_radius = 0.091
		cylinder.height = 0.018
		cylinder.radial_segments = 20
		face.mesh = cylinder
		face.material_override = trim_material
		face.position = Vector3(center_x, 0.107, 0.105)
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instruments.add_child(face)
		for tick in 9:
			var angle := lerpf(-2.35, 2.35, float(tick) / 8.0)
			var marker := Vector3(sin(angle) * 0.073, 0.124, 0.105 + cos(angle) * 0.073)
			_box(instruments, "DialTick", Vector3(0.012, 0.009, 0.024), Vector3(center_x + marker.x, marker.y, marker.z), cyan_material if tick % 2 == 0 else gold_material, Vector3(0.0, angle, 0.0))
		var needle := _box(instruments, "SpeedNeedle" if index == 0 else "AltitudeNeedle", Vector3(0.012, 0.012, 0.126), Vector3(center_x, 0.139, 0.105), gold_material if index == 0 else cyan_material)
		if index == 0:
			speed_needle = needle
		else:
			altitude_needle = needle

	# Heading and power readouts use compact illuminated plates below the dials.
	_box(instruments, "HeadingPlate", Vector3(0.37, 0.022, 0.105), Vector3(0.0, 0.112, -0.142), screen_material)
	var heading_mark := _box(instruments, "HeadingMarker", Vector3(0.018, 0.012, 0.065), Vector3(0.0, 0.132, -0.142), cyan_material)
	heading_needle = heading_mark
	_box(instruments, "PowerPlate", Vector3(0.29, 0.022, 0.065), Vector3(0.0, 0.112, 0.235), trim_material)
	power_bar = _box(instruments, "PowerBar", Vector3(0.25, 0.012, 0.025), Vector3(-0.12, 0.132, 0.235), gold_material)

	for side in [-1.0, 1.0]:
		var console := _box(instruments, "SideConsole", Vector3(0.19, 0.065, 0.29), Vector3(side * 0.68, 0.075, 0.02), trim_material)
		console.rotation.z = side * -0.13
		for key in 3:
			_box(instruments, "ConsoleSwitch", Vector3(0.025, 0.026, 0.045), Vector3(side * (0.62 + 0.055 * key), 0.123, 0.02), gold_material if key == 0 else cyan_material)

func _build_controls() -> void:
	var controls := Node3D.new()
	controls.name = "PilotControls"
	add_child(controls)
	# Short centre stick and side throttle stay below the forward sightline.
	_box(controls, "StickBoot", Vector3(0.16, 0.045, 0.18), Vector3(0.29, -1.07, 0.13), trim_material)
	_box(controls, "ControlStick", Vector3(0.038, 0.28, 0.040), Vector3(0.29, -0.90, 0.13), hull_material, Vector3(0.12, 0.0, -0.08))
	_box(controls, "StickGrip", Vector3(0.105, 0.068, 0.078), Vector3(0.28, -0.75, 0.11), trim_material)
	_box(controls, "StickButton", Vector3(0.028, 0.02, 0.025), Vector3(0.28, -0.712, 0.092), gold_material)
	_box(controls, "ThrottleBase", Vector3(0.12, 0.08, 0.30), Vector3(-0.56, -0.91, 0.08), hull_material)
	_box(controls, "ThrottleLever", Vector3(0.065, 0.22, 0.075), Vector3(-0.56, -0.77, 0.08), trim_material, Vector3(-0.16, 0.0, 0.0))
	_box(controls, "ThrottleGrip", Vector3(0.14, 0.072, 0.09), Vector3(-0.56, -0.65, 0.07), gold_material)
	for side in [-1.0, 1.0]:
		_box(controls, "Footwell", Vector3(0.31, 0.11, 0.30), Vector3(side * 0.43, -1.21, -0.12), hull_material)
		_box(controls, "RudderPedal", Vector3(0.22, 0.055, 0.08), Vector3(side * 0.43, -1.25, -0.22), trim_material)

func _build_hud_glass() -> void:
	# The combiner is small and low in the view so it never masks the horizon.
	_box(self, "HudCombiner", Vector3(0.37, 0.32, 0.012), Vector3(0.0, -0.24, -1.15), glass_material, Vector3(0.18, 0.0, 0.0))
	_box(self, "HudHorizon", Vector3(0.24, 0.009, 0.008), Vector3(0.0, -0.24, -1.158), cyan_material, Vector3(0.18, 0.0, 0.0))
	_box(self, "HudCenterMark", Vector3(0.025, 0.009, 0.008), Vector3(0.0, -0.28, -1.158), gold_material, Vector3(0.18, 0.0, 0.0))
	for side in [-1.0, 1.0]:
		_box(self, "HudWingMark", Vector3(0.055, 0.009, 0.008), Vector3(side * 0.13, -0.22, -1.158), cyan_material, Vector3(0.18, 0.0, 0.0))
