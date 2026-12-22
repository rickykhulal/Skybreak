extends SceneTree

const Fleet = preload("res://art/fleet.gd")
const Damage = preload("res://art/airframe_damage.gd")
var checks = 0
var failures = 0

func _initialize(): run.call_deferred()

func check(value: bool, label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL ",label)

func run():
	var fleet = Fleet.new()
	for kind in Fleet.TYPES + ["Unknown"]:
		var damaged = fleet.make(kind,1)
		var pristine = fleet.make(kind,1)
		Damage.apply(pristine,1.0)
		for health in [1.0,0.7,0.25,0.0,2.0,-1.0,1.0]:
			Damage.apply(damaged,health)
			var expected = 1.0-clampf(health,0.0,1.0)
			check(is_equal_approx(damaged.get_meta("airframe_damage"),expected),kind+" damage clamps and resets")
			for part in damaged.get_children():
				if part.name.begins_with("Plume") or part.name.begins_with("HeatHaze"): continue
				check(is_equal_approx(float(part.get_instance_shader_parameter("damage_amount")),expected),kind+" part receives its own damage state")
				var peer = pristine.get_child(part.get_index()) as MeshInstance3D
				check(is_zero_approx(float(peer.get_instance_shader_parameter("damage_amount"))),kind+" sibling remains pristine")
				check(part.mesh==peer.mesh,kind+" damage retains shared meshes")
				check(part.material_override==null,kind+" damage avoids material duplication")
		pristine.free()
		damaged.free()
	var game = load("res://main.tscn").instantiate()
	game.testing = true
	game.settings.master = 0.0
	root.add_child(game)
	game.start(0)
	game.flight.hp = 28.0
	game._physics_process(1.0/60.0)
	check(is_equal_approx(game.player.get_meta("airframe_damage"),0.72),"Production flight updates player damage")
	var unit = game.squad.units[0]
	unit.hp = unit.max_hp*0.4
	game.squad.tick(1.0/60.0)
	check(is_equal_approx(unit.model.get_meta("airframe_damage"),0.6),"Production squad updates unit damage")
	game.start(0)
	game._physics_process(1.0/60.0)
	check(is_zero_approx(game.player.get_meta("airframe_damage")),"New sortie restores pristine player")
	game.queue_free()
	for i in 5: await process_frame
	print("Airframe damage checks complete, checks = ",checks,", failures = ",failures)
	quit(failures)
