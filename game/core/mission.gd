extends RefCounted
## One mission state per game. The game owns player death and profile rewards.
## Only live Vector3 coordinates cross from here into HUD and map rendering.

const DATA = [
	{"name":"Glass Harbor", "kind":"ESCORT", "time":600,
	"brief":"Escort Lark across three long legs. She waits at each waypoint until you clear the hunters threatening the route.",
	"objective":"Protect Lark and clear each hunter group at the route markers."},
	{"name":"Ashen Gate", "kind":"BOMBING RUN", "time":600,
	"brief":"Disable four hardened relay sites across the islands. Each needs two accurate payload hits, and its defenders must be cleared before the next site opens.",
	"objective":"Drop two payloads on each relay and clear its defenders."},
	{"name":"First Light", "kind":"INTERCEPT", "time":600,
	"brief":"Control identifies the first unknown group after its scan completes. Clear three hostile groups to reopen the corridor.",
	"objective":"Identify and clear all three intercept groups."},
	{"name":"Iron Veil", "kind":"BASE DEFENSE", "time":600,
	"brief":"Four attack waves are closing on Northstar. Protect the tower and clear each wave before its attackers overwhelm the base.",
	"objective":"Keep Northstar standing and clear all four waves."},
	{"name":"Low Current", "kind":"TERRAIN RUN", "time":600,
	"brief":"Fly three linked courses of six gates. Each leg crosses different terrain and changes altitude.",
	"objective":"Stay low and clear all eighteen gates in order."},
	{"name":"Skyfall", "kind":"BOSS FIGHT", "time":600,
	"brief":"Break two escort screens to expose Leviathan, then finish the carrier after its armor begins to fail.",
	"objective":"Clear both escort screens, then destroy Leviathan."},
	{"name":"Blue Horizon", "kind":"FREE FLIGHT", "time":0,
	"brief":"Explore the islands at your own pace. The runway is marked on your map. Try the cockpit view and practice landing.",
	"objective":"Explore the islands. Return to the runway whenever you like."},
	{"name":"Dogfight Arena", "kind":"SURVIVAL", "time":0,
	"brief":"Survive increasingly large formations. Each cleared wave earns a resupply and a score bonus. The best five runs stay on your pilot record.",
	"objective":"Clear each wave to resupply and build your score."},
	{"name":"Flight School", "kind":"TRAINING", "time":0,
	"brief":"Start with keyboard, then try a gamepad. Flight School includes a mouse-aim exercise. Enable Mouse aim in Controls and move the cursor. Gesture tips appear only with hand input enabled. Exercises are untimed.",
	"objective":"Keyboard: wait 3 seconds. Gamepad: release the stick."}
]
const LESSON_COUNT = 18
const ESCORT_LEGS = 3
const ESCORT_WAYPOINTS = [
	Vector3(6900, 345, -4300), Vector3(-6900, 380, -4800), Vector3(135, 345, 840)
]
const RELAY_POSITIONS = [Vector2(2200, -3500), Vector2(-6500, -4000), Vector2(4000, 6500), Vector2(-7000, 3500)]
const RELAY_HEALTH = 19500.0
const COURSE_POINTS = [
	Vector3(0, 215, -900), Vector3(1100, 245, -2500), Vector3(2300, 190, -4000),
	Vector3(7600, 270, -100), Vector3(7400, 210, 3500), Vector3(5200, 255, 7000),
	Vector3(800, 200, 7900), Vector3(-3200, 240, 7100), Vector3(-6800, 215, 4500),
	Vector3(-7800, 280, 500), Vector3(-6900, 205, -3500), Vector3(-4200, 250, -7300),
	Vector3(-500, 200, -7800), Vector3(3800, 240, -7300), Vector3(7200, 215, -6000),
	Vector3(7800, 285, -2500), Vector3(7000, 210, 1800), Vector3(1500, 200, 7800)
]
const INTERCEPT_GROUPS = [
	["Atlas", "Wasp", "Vector", "Talon"],
	["Talon", "Wasp", "Vector", "Manta"],
	["Atlas", "Talon", "Wasp", "Vector", "Manta"]
]
const INTERCEPT_ANCHORS = [Vector3(-4400, 360, -3600), Vector3(5000, 420, 3600), Vector3(-500, 340, 6500)]
const ESCORT_GROUPS = [
	["Wasp", "Vector", "Talon"],
	["Atlas", "Wasp", "Vector", "Talon"],
	["Manta", "Atlas", "Wasp", "Talon"]
]
const RELAY_GUARDS = [
	["Wasp", "Talon"],
	["Manta", "Wasp", "Talon"],
	["Atlas", "Vector", "Wasp"],
	["Manta", "Atlas", "Talon"]
]
const DEFENSE_GROUPS = [
	["Atlas", "Talon", "Wasp"],
	["Manta", "Talon", "Vector", "Wasp"],
	["Atlas", "Manta", "Wasp", "Vector"],
	["Manta", "Atlas", "Talon", "Vector", "Wasp"]
]
const BOSS_SCREEN_GROUPS = [
	["Talon", "Wasp", "Vector"],
	["Atlas", "Manta", "Talon", "Wasp"]
]
const BOSS_SCREEN_ANCHORS = [Vector3(-4200, 410, -3400), Vector3(5000, 470, 3600)]
const RADIO_OPENERS = [
	"Skybreak, Lark is moving. Keep her clear of the hunters.",
	"Skybreak, mark the relay. Release payloads when the zone lights up.",
	"Three unknown aircraft ahead. Hold fire until control confirms their identity.",
	"Northstar is under attack. Keep the tower standing through all four waves.",
	"Course control, eighteen gates across three legs. Stay low and follow each marker.",
	"Leviathan is closing on the islands. Clear its escorts, then the carrier."
]
var game
var id = 6
var time = 0.0
var stage = 0
var wave = 0
var objective = ""
var protected = {}
var markers = []
var result = ""
var score = 0
var won = false
var limit = 0.0
var elapsed_step = 0.0
var arena_clock = -1.0
var complete = false
var focus = {}
var previous = Vector3.ZERO
var roster = []
var cargo_departure = 0.0
var feedback_stage = 0
var relay_hits = 0
var relay_last_hp = 0.0
var escort_waypoint_index = 0
var relay_index = 0
var cargo_waiting = false
var relay_zone_announced = false

func setup(g):
	game = g

func full_name(): return DATA[id].name
func info(): return DATA[id]

func begin(which):
	id = clampi(int(which), 0, DATA.size() - 1)
	time = 0.0
	stage = 0
	wave = 0
	score = 0
	won = false
	complete = false
	result = ""
	objective = DATA[id].objective
	if id == 8: objective = lesson_text(0)
	feedback_stage = 0
	relay_hits = 0
	relay_last_hp = 0.0
	escort_waypoint_index = 0
	relay_index = 0
	cargo_waiting = false
	protected = {}
	focus = {}
	markers.clear()
	roster.clear()
	elapsed_step = 0.0
	arena_clock = -1.0
	previous = game.flight.pos
	limit = float(DATA[id].time)
	var cfg = game.tuning.mission
	if id in [0, 2, 3]:
		limit = maxf(limit, float(cfg[["escort_time", "", "intercept_time", "defense_time"][id]]))
	if id in [0, 2, 3, 5]:
		var wingman = game.squad.spawn("Kestrel", 1, previous + Vector3(-92, 18, 32))
		wingman.name = "KITE"
		wingman.skill = 1
	match id:
		0:
			protected = game.squad.spawn("Courier", 1, Vector3(135, 345, 840))
			protected.name = "LARK"
			protected.role = "cargo"
			protected.goal = ESCORT_WAYPOINTS[0]
			cargo_departure = protected.pos.z
			markers.assign([protected.pos, protected.goal])
			_spawn_escort_group(0)
		1:
			_start_relay(0)
		2:
			for i in 3:
				var u = game.squad.spawn(["Atlas", "Wasp", "Vector"][i], 2, Vector3([0, -410, 485][i], 420 + 65*i, -2050 + 75*i))
				u.role = "civilian"
				u.goal = Vector3(0, 420, 1200)
				u.vel = Vector3.BACK * 78.0
				roster.append(u)
			markers.append(roster[0].pos)
		3:
			protected = game.squad.spawn("Spire", 1, Vector3(150, game.world.height_at(150, 130) + 5, 130))
			protected.name = "NORTHSTAR"
			protected.role = "objective"
			markers.append(protected.pos)
			_defense_wave()
			stage = 0
		4:
			markers.assign(COURSE_POINTS)
			# Start above the first leg. The pilot still needs to descend and follow all markers.
			game.flight.pos.y = 317.0
			previous = game.flight.pos
		5:
			wave = 1
			_spawn_boss_screen(0)
		6:
			markers.append(Vector3(0, 20, 0))
		7:
			_arena_wave()
		8:
			game.flight.pos.y = 1670.0
			previous = game.flight.pos
	if id < RADIO_OPENERS.size(): _radio(RADIO_OPENERS[id])

func restore_checkpoint(saved_stage: int) -> bool:
	## Rebuild a deterministic mission state from the last campaign milestone.
	## Actor damage, payload count and position are intentionally not serialized.
	if id < 0 or id > 5 or saved_stage <= 0:
		return false
	var max_stage = [ESCORT_LEGS - 1, RELAY_POSITIONS.size() - 1, INTERCEPT_GROUPS.size(), DEFENSE_GROUPS.size(), COURSE_POINTS.size() - 1, 3][id]
	if saved_stage > max_stage: return false
	_clear_hostiles(id == 2)
	match id:
		0:
			if saved_stage >= ESCORT_LEGS: return false
			escort_waypoint_index = saved_stage
			stage = saved_stage
			protected.pos = ESCORT_WAYPOINTS[saved_stage - 1]
			protected.goal = ESCORT_WAYPOINTS[saved_stage]
			protected.model.position = protected.pos
			protected.hp = protected.max_hp
			cargo_waiting = false
			_spawn_escort_group(saved_stage)
			objective = DATA[id].objective
			_radio("Lark is moving to leg %d. Clear the hunters ahead." % (saved_stage + 1))
		1:
			_start_relay(saved_stage)
			game.flight.pos = focus.pos + Vector3.UP * 180.0
			previous = game.flight.pos
			objective = DATA[id].objective
			_radio("Relay %d marked. Clear defenders and land two payloads." % (saved_stage + 1))
		2:
			stage = saved_stage
			wave = saved_stage
			_spawn_intercept_group(saved_stage - 1)
			objective = "Clear group %d of 3 before the timer runs out." % saved_stage
			_radio("Control confirms group %d hostile. Clear the corridor." % saved_stage)
		3:
			wave = saved_stage - 1
			_defense_wave()
			objective = DATA[id].objective
			_radio("Northstar, wave %d is inbound. Hold the tower." % wave)
		4:
			var cleared = clampi(saved_stage, 1, COURSE_POINTS.size() - 1)
			stage = cleared
			markers.assign(COURSE_POINTS.slice(cleared))
			game.flight.pos = COURSE_POINTS[cleared - 1] + (COURSE_POINTS[cleared - 1] - COURSE_POINTS[cleared]).normalized() * 350.0 + Vector3.UP * 100.0
			previous = game.flight.pos
			objective = DATA[id].objective
			_radio("Gate %d clear. Follow the next course marker." % cleared)
		5:
			if saved_stage <= 2:
				wave = saved_stage + 1
				stage = saved_stage
				if saved_stage == 1:
					_spawn_boss_screen(1)
				else:
					_start_boss()
			else:
				_start_boss()
				focus.hp = focus.max_hp * 0.45
				stage = 3
				feedback_stage = 1
				game.squad.reinforcements = true
			if saved_stage == 1:
				objective = "Clear Leviathan's second escort screen."
			elif saved_stage == 2:
				objective = DATA[id].objective
			else:
				objective = "Leviathan below half strength. Keep pressure on the carrier."
				_radio("Leviathan's armor is failing. Finish the carrier.")
	return true

func _radio(line: String) -> void:
	game.sound.say_radio(line)

func _spawn(kind, pos, role="fighter"):
	var unit = game.squad.spawn(kind, 0, pos)
	unit.role = role
	if kind != "Spire":
		var goal = protected.pos if role == "hunter" else game.flight.pos
		unit.vel = pos.direction_to(goal) * 130.0
	return unit

func _clear_hostiles(clear_civilians: bool = false) -> void:
	for u in game.squad.units.duplicate():
		if u.team == 0 or (clear_civilians and u.team == 2):
			game.squad.units.erase(u)
			if is_instance_valid(u.model): u.model.queue_free()
	game.squad.target = {}
	roster.clear()

func _spawn_group(kinds: Array, anchor: Vector3, role: String = "fighter") -> void:
	var offsets = [Vector3(-900, 320, -1600), Vector3(750, 470, -2100), Vector3(-300, 640, -2700), Vector3(1250, 280, -3250), Vector3(-1400, 520, -3500)]
	for i in kinds.size():
		var pos = anchor + offsets[i % offsets.size()]
		pos.y = maxf(pos.y, game.world.height_at(pos.x, pos.z) + 220.0)
		_spawn(kinds[i], pos, role)

func _spawn_escort_group(index: int) -> void:
	_spawn_group(ESCORT_GROUPS[index], protected.pos, "hunter")

func _start_relay(index: int) -> void:
	relay_index = index
	stage = index
	relay_hits = 0
	relay_zone_announced = false
	var p: Vector2 = RELAY_POSITIONS[index]
	var y = game.world.height_at(p.x, p.y)
	focus = _spawn("Spire", Vector3(p.x, y + 4, p.y))
	focus.name = "RELAY %d" % (index + 1)
	focus.hp = RELAY_HEALTH
	focus.max_hp = RELAY_HEALTH
	relay_last_hp = focus.hp
	markers.assign([focus.pos])
	_spawn_group(RELAY_GUARDS[index], focus.pos)
	game.combat.bombs = maxi(int(game.combat.bombs), 2)

func _spawn_intercept_group(index: int) -> void:
	roster.clear()
	var start = game.squad.units.size()
	_spawn_group(INTERCEPT_GROUPS[index], INTERCEPT_ANCHORS[index])
	for i in range(start, game.squad.units.size()): roster.append(game.squad.units[i])
	markers.clear()
	for u in roster: markers.append(u.pos)

func _spawn_boss_screen(index: int) -> void:
	wave = index + 1
	_spawn_group(BOSS_SCREEN_GROUPS[index], BOSS_SCREEN_ANCHORS[index])

func _start_boss() -> void:
	wave = 3
	focus = _spawn("Leviathan", Vector3(100, 530, -1840))
	focus.name = "LEVIATHAN"
	focus.hp = focus.max_hp
	markers.assign([focus.pos])

func _defense_wave() -> void:
	wave += 1
	stage = wave
	if wave > DEFENSE_GROUPS.size(): return
	_spawn_group(DEFENSE_GROUPS[wave - 1], protected.pos, "hunter")
	if wave > 1:
		game.notify("Northstar attack wave %d / %d" % [wave, DEFENSE_GROUPS.size()])

func _arena_wave():
	wave += 1
	arena_clock = -1.0
	game.squad.reinforcements = false
	var size = mini(wave + 1, 8)
	for i in size:
		var offset = Vector3((i - (size - 1)*0.5) * 365, 80 + (i % 3)*115, -1500 - (i % 2)*375)
		var pos = game.flight.pos + Basis(Vector3.UP, -game.flight.heading) * offset
		pos.y = maxf(pos.y, game.world.height_at(pos.x, pos.z) + 230)
		var u = _spawn(["Wasp", "Vector", "Talon", "Atlas"][i % 4], pos)
		u.skill = clampi(int(game.settings.difficulty) - 1 + int((wave + i) / 3), 0, 2)
		u.cool = 2.0 + 0.6*i
	game.notify("Wave %02d inbound" % wave)

func hostile_count():
	var n = 0
	for u in game.squad.units:
		if u.team == 0 and u.hp > 0: n += 1
	return n

func tick(dt):
	if complete or game.state != "playing": return
	time += dt
	elapsed_step += dt
	score = game.combat.score
	var remaining = hostile_count()
	match id:
		0:
			if markers.is_empty(): markers.assign([protected.pos, protected.goal])
			else: markers[0] = protected.pos
			if protected.hp <= 0:
				end(false, "Lark was lost before reaching the beacon.")
			elif protected.pos.distance_to(protected.goal) <= 180.0:
				if remaining > 0:
					protected.pos = protected.goal
					protected.model.position = protected.pos
					protected.vel = Vector3.ZERO
					cargo_waiting = true
				else:
					if stage + 1 >= ESCORT_LEGS:
						if protected.hp >= protected.max_hp * 0.5:
							end(true, "Lark reached the beacon with her crew safe.")
						else:
							end(false, "Lark reached the beacon below half strength.")
					else:
						_clear_hostiles()
						stage += 1
						escort_waypoint_index = stage
						protected.goal = ESCORT_WAYPOINTS[stage]
						cargo_waiting = false
						_spawn_escort_group(stage)
						markers.assign([protected.pos, protected.goal])
						game.notify("Lark cleared leg %d. Next route is open." % stage)
						_radio("Leg %d clear. Lark is moving to the next waypoint." % stage)
			elif time > limit + 18:
				end(false, "Lark missed its pickup window.")
		1:
			var delta = focus.pos - game.flight.pos
			var radius = float(game.tuning.combat.get("drop_radius", 135))
			if Vector2(delta.x, delta.z).length() <= radius:
				objective = "Relay %d/4. Drop %d more payloads." % [relay_index + 1, maxi(0, 2 - relay_hits)]
				if not relay_zone_announced:
					relay_zone_announced = true
					_radio("Relay %d marked. Drop two payloads and clear defenders." % (relay_index + 1))
			else: objective = "Relay %d/4. Clear defenders and drop payloads." % (relay_index + 1)
			var payload_damage = relay_last_hp - focus.hp
			if payload_damage >= 7000.0: relay_hits += 1
			relay_last_hp = focus.hp
			if focus.hp <= 0.0 and relay_hits < 2:
				var relay_pos = focus.pos
				focus = _spawn("Spire", relay_pos)
				focus.name = "RELAY %d" % (relay_index + 1)
				focus.max_hp = RELAY_HEALTH
				focus.hp = RELAY_HEALTH if relay_hits == 0 else 9999.0
				relay_last_hp = focus.hp
			var relay_guards = 0
			for u in game.squad.units:
				if u.team == 0 and u.hp > 0 and u != focus: relay_guards += 1
			if focus.hp <= 0 and relay_hits >= 2 and relay_guards == 0:
				if relay_index + 1 >= RELAY_POSITIONS.size(): end(true, "All four relays are offline. Island communications are restored.")
				else:
					_clear_hostiles()
					_start_relay(relay_index + 1)
					game.notify("Relay %d offline. Payload stock checked for the next site." % relay_index)
					_radio("Relay %d is offline. New coordinates are marked." % relay_index)
			elif time >= limit: end(false, "The relay is still online. The flight window has closed.")
		2:
			if stage == 0:
				if not roster.is_empty(): markers[0] = roster[0].pos
				if time >= 3.5:
					stage = 1
					wave = 1
					_clear_hostiles(true)
					_spawn_intercept_group(0)
					game.notify("Contacts identified. Corridor closed to civilian traffic.")
					_radio("Control confirms group one hostile. Clear the corridor.")
					objective = "Clear group 1 of 3 before the timer runs out."
			else:
				markers.clear()
				for u in roster:
					if u.hp > 0: markers.append(u.pos)
				if remaining == 0:
					if wave >= INTERCEPT_GROUPS.size(): end(true, "All hostile groups are down. The corridor is open.")
					else:
						_clear_hostiles()
						wave += 1
						stage = wave
						_spawn_intercept_group(wave - 1)
						objective = "Clear group %d of 3 before the timer runs out." % wave
						game.notify("Intercept group %d identified." % wave)
						_radio("New hostile group %d. Clear the corridor." % wave)
				elif time >= limit: end(false, "The formation crossed the patrol boundary.")
		3:
			if protected.hp <= 0: end(false, "The Northstar tower fell before relief arrived.")
			elif wave == DEFENSE_GROUPS.size() and remaining == 0:
				end(true, "Northstar is secure. Relief has taken over.")
			elif time >= limit:
				end(false, "Northstar fell below the relief window.")
			elif remaining == 0 and wave < DEFENSE_GROUPS.size():
				_clear_hostiles()
				_defense_wave()
				_radio("Northstar, attack wave %d inbound. Keep the tower standing." % wave)
		4:
			var gate = markers[0]
			var nearest = previous
			if previous.distance_squared_to(game.flight.pos) > 0.0001:
				nearest = Geometry3D.get_closest_point_to_segment(gate, previous, game.flight.pos)
			if nearest.distance_to(gate) <= game.tuning.mission.course_radius and absf(nearest.y - gate.y) <= 140.0:
				stage += 1
				markers.pop_front()
				game.combat.score += 100
				if markers.is_empty(): end(true, "All eighteen gates cleared in order.")
				else:
					game.notify("Gate %d / %d cleared" % [stage, COURSE_POINTS.size()])
					if stage in [6, 12]: _radio("Course leg %d clear. Follow the next terrain line." % (stage / 6 + 1))
			elif time >= limit: end(false, "Time expired at gate %d of 18." % (stage + 1))
		5:
			if stage < 2:
				if time >= limit: end(false, "Leviathan's escorts left the airspace.")
				elif remaining == 0:
					_clear_hostiles()
					if stage == 0:
						_spawn_boss_screen(1)
						stage = 1
						objective = "Clear Leviathan's second escort screen."
						game.notify("Second escort screen inbound.")
						_radio("Second screen inbound. Break it to expose Leviathan.")
					else:
						_start_boss()
						stage = 2
						objective = DATA[id].objective
						game.notify("Leviathan exposed. Weapons free.")
						_radio("Leviathan exposed. Bring down the carrier.")
			elif focus.hp <= 0: end(true, "Leviathan is down. The sky is clear.")
			elif time >= limit: end(false, "Leviathan left the airspace.")
			elif focus.hp <= focus.max_hp * 0.5 and feedback_stage == 0:
				feedback_stage = 1
				stage = 3
				objective = "Leviathan below half strength. Keep pressure on the carrier."
				game.notify("Leviathan is breaking apart. Stay on the carrier.")
				_radio("Leviathan's armor is failing. Finish the carrier.")
		7:
			if remaining == 0:
				if arena_clock < 0:
					arena_clock = float(game.tuning.mission.arena_break)
					game.combat.score += wave * 100
					game.combat.ammo = int(game.tuning.combat.ammo)
					game.combat.missiles = int(game.tuning.combat.missiles) + game.pilot.level_of("missiles")
					game.combat.flares = int(game.tuning.combat.flares) + game.pilot.level_of("flares")
					game.flight.fuel = 1.0
					game.notify("Wave %02d cleared. Resupply complete." % wave)
				arena_clock -= dt
				if arena_clock <= 0: _arena_wave()
		8: _training()
	previous = game.flight.pos
	score = game.combat.score

func _training():
	var c = game.controls
	var ok = false
	match stage:
		0: ok = elapsed_step >= 3.0 and (game.input.status != "calibrating" or elapsed_step >= 6.0)
		1: ok = c.get("roll", 0.0) > 0.22
		2: ok = c.get("roll", 0.0) < -0.22
		3: ok = c.get("pitch", 0.0) > 0.15
		4: ok = c.get("pitch", 0.0) < -0.15
		5: ok = c.get("yaw", 0.0) > 0.18
		6: ok = c.get("yaw", 0.0) < -0.18
		7: ok = c.get("throttle", 0.0) > 0.15
		8: ok = c.get("throttle", 0.0) < -0.15
		9: ok = c.get("boost", false)
		10: ok = c.get("gear", false)
		11: ok = c.get("gun", false)
		12: ok = c.get("lock", false)
		13: ok = c.get("missile", false)
		14: ok = c.get("flare", false)
		15: ok = c.get("next", false) or c.get("prev", false)
		16: ok = bool(game.settings.get("mouse_aim", false)) and (absf(float(c.get("roll", 0.0))) > 0.18 or absf(float(c.get("pitch", 0.0))) > 0.18)
		17: ok = c.get("assist", false) or (elapsed_step >= 2 and game.input.status != "tracking")
	if not ok: return
	stage += 1
	elapsed_step = 0.0
	game.combat.score += 25
	if stage >= LESSON_COUNT:
		end(true, "All flight-school exercises completed.")
		return
	if stage == 12:
		var drone = _spawn("Wasp", game.flight.pos - game.flight.basis.z * 1400, "drone")
		drone.name = "TRAINER"
	game.sound.play_event("click")
	objective = lesson_text(stage)

func lesson_text(index: int) -> String:
	var base := [
		"Wait 3 sec: keyboard / release stick.",
		"Bank right: D / left stick right.",
		"Bank left: A / left stick left.",
		"Nose up: S / left stick up.",
		"Nose down: W / left stick down.",
		"Yaw right: E / right stick right.",
		"Yaw left: Q / right stick left.",
		"Throttle up: Shift / RT.",
		"Throttle down: Ctrl / LT.",
		"Boost: B / RB.",
		"Gear: G / LB.",
		"Guns: Space / A.",
		"Lock: R / X.",
		"Missile: F / B.",
		"Flares: C / Y.",
		"Weapon: [ ] / D-pad.",
		"Mouse aim: enable and move the cursor.",
		"Assist: wait 2 sec / release stick."
	]
	var text: String = base[clampi(index, 0, base.size() - 1)]
	if bool(game.settings.get("gestures", false)) and index != 16:
		var gesture := [
			" Gesture: steady hand.", " Gesture: tilt wrist right.", " Gesture: tilt wrist left.",
			" Gesture: lift hand.", " Gesture: lower hand.", " Gesture: move hand right.",
			" Gesture: move hand left.", " Gesture: open hand.", " Gesture: make a fist.",
			" Gesture: push hand forward.", " Gesture: thumbs-up.", " Gesture: pinch.",
			" Gesture: second-hand fist.", " Gesture: V sign.", " Gesture: open second hand.",
			" Gesture: swipe second hand.", " Gesture: move off center.",
			" Gesture: rest both hands."
		]
		text += gesture[clampi(index, 0, gesture.size() - 1)]
	return text

func end(success, why):
	if complete: return
	complete = true
	won = success
	result = why
	score = game.combat.score
	game.finish(success, why)

func annotate():
	var left = ceili(maxf(0.0, limit - time))
	var timer = "%02d:%02d" % [int(left / 60), left % 60]
	match id:
		0:
			return "LARK %d%%  •  LEG %d/%d" % [ceili(100 * protected.hp / protected.max_hp), stage + 1, ESCORT_LEGS]
		1: return "RELAY %d/4  •  PAYLOAD %d/2  •  %s" % [relay_index + 1, relay_hits, timer]
		2: return "GROUP %d/3  •  CONTACTS %d  •  %s" % [maxi(1, wave), hostile_count(), timer]
		3: return "TOWER %d%%  •  WAVE %d/4  •  %s" % [ceili(100 * protected.hp / protected.max_hp), wave, timer]
		4: return "GATES %d/18   •   %s" % [stage, timer]
		5:
			if stage < 2: return "SCREEN %d/2  •  CONTACTS %d  •  %s" % [wave, hostile_count(), timer]
			return "CARRIER %d%%   •   %s" % [ceili(100 * focus.hp / focus.max_hp), timer]
		7:
			if arena_clock > 0: return "NEXT WAVE IN %ds" % ceili(arena_clock)
			return "WAVE %02d   •   CONTACTS %d" % [wave, hostile_count()]
		8: return "EXERCISE %02d / %02d" % [mini(stage + 1, LESSON_COUNT), LESSON_COUNT]
	return "FLIGHT TIME %02d:%02d" % [int(time / 60), int(time) % 60]
