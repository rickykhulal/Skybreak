extends RefCounted
## Per-aircraft damage uniforms retain shared mesh and material resources.

static func apply(model: Node3D, health_fraction: float) -> void:
	var damage = 1.0 - clampf(health_fraction, 0.0, 1.0)
	if is_equal_approx(float(model.get_meta("airframe_damage", -1.0)), damage):
		return
	model.set_meta("airframe_damage", damage)
	for part in model.get_children():
		if part is MeshInstance3D and not part.name.begins_with("Plume") and not part.name.begins_with("HeatHaze"):
			part.set_instance_shader_parameter("damage_amount", damage)
