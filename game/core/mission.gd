extends RefCounted
## One mission state per game. The game owns player death and profile rewards.
## Only live Vector3 coordinates cross from here into HUD and map rendering.

const DATA = [
	{"name":"Glass Harbor", "kind":"ESCORT", "time":46,
	"brief":"Courier Lark carries the island crews home. Fly with Kite and protect Lark until the aircraft leaves the patrol sector.",
	"objective":"Keep Lark above half strength until she reaches the beacon."},
	{"name":"Ashen Gate", "kind":"BOMBING RUN", "time":180,
	"brief":"A relay at the eastern outpost is blocking island traffic. Follow the gold marker and press H when the drop zone lights up.",
	"objective":"Fly over the marked relay and press H to drop a payload."},
	{"name":"First Light", "kind":"INTERCEPT", "time":105,
	"brief":"Three unknown aircraft have entered the patrol corridor. Wait for identification, then clear the formation before the clock expires.",
	"objective":"Track the three unknown contacts until they are identified."},
	{"name":"Iron Veil", "kind":"BASE DEFENSE", "time":75,
	"brief":"Two waves are closing on Northstar airfield. Keep the tower above half strength until relief arrives, or clear both waves early.",
	"objective":"Keep tower above half strength or clear both waves early."},
	{"name":"Low Current", "kind":"TERRAIN RUN", "time":118,
	"brief":"Follow six gates over the runway and across the channel. Descend toward the first gate and keep the next marker in sight.",
	"objective":"Fly through the six low-altitude gates in order."},
	{"name":"Skyfall", "kind":"BOSS FIGHT", "time":215,
	"brief":"The carrier Leviathan has entered island airspace. Your wingman Kite will engage its escorts. Bring the carrier down before it leaves.",
	"objective":"Defeat Leviathan before it leaves the archipelago."},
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
const GATE_X = [0, 85, 155, 30, -140, -70]
const RADIO_OPENERS = [
	"Skybreak, Lark is moving. Keep her clear of the hunters.",
	"Skybreak, mark the relay. Release payloads when the zone lights up.",
	"Three unknown aircraft ahead. Hold fire until control confirms their identity.",
	"Northstar is under attack. Keep the tower standing through both waves.",
	"Course control, six gates ahead. Stay low and follow each marker.",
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
	protected = {}
	focus = {}
	markers.clear()
	roster.clear()
	elapsed_step = 0.0
	arena_clock = -1.0
	previous = game.flight.pos
	var cfg = game.tuning.mission
	limit = float(DATA[id].time)
	if id in [0, 2, 3]:
		limit = float(cfg[["escort_time", "", "intercept_time", "defense_time"][id]])
	if id in [0, 2, 3, 5]:
		var wingman = game.squad.spawn("Kestrel", 1, previous + Vector3(-92, 18, 32))
		wingman.name = "KITE"
		wingman.skill = 1
	match id:
		0:
			protected = game.squad.spawn("Courier", 1, Vector3(135, 345, 840))
			protected.name = "LARK"
			protected.role = "cargo"
			protected.goal = protected.pos + Vector3.FORWARD * 115.0 * limit
			cargo_departure = protected.pos.z
			markers.assign([protected.pos, protected.goal])
			_spawn("Wasp", Vector3(345, 395, -940), "hunter")
			_spawn("Vector", Vector3(-590, 525, -1640), "hunter")
		1:
			var y = game.world.height_at(2200, -3500)
			focus = _spawn("Spire", Vector3(2200, y + 4, -3500))
			focus.name = "RELAY"
			focus.hp = 3200.0
			focus.max_hp = focus.hp
			markers.append(focus.pos)
			_spawn("Wasp", Vector3(1660, 535, -2300))
			_spawn("Manta", Vector3(2650, 390, -3140))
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
		4:
			for i in GATE_X.size(): markers.append(Vector3(GATE_X[i], 215, 0 - 630*i))
			# Start the course on the approach. The pilot still needs to descend.
			game.flight.pos.y = 317.0
			previous = game.flight.pos
		5:
			focus = _spawn("Leviathan", Vector3(100, 530, -1840))
			focus.name = "LEVIATHAN"
			markers.append(focus.pos)
			_spawn("Talon", Vector3(-520, 510, -1170))
			_spawn("Wasp", Vector3(600, 390, -1240))
		6:
			markers.append(Vector3(0, 20, 0))
		7:
			_arena_wave()
		8:
			game.flight.pos.y = 1670.0
			previous = game.flight.pos
	if id < RADIO_OPENERS.size(): _radio(RADIO_OPENERS[id])

func _radio(line: String) -> void:
	game.sound.say_radio(line)

func _spawn(kind, pos, role="fighter"):
	var unit = game.squad.spawn(kind, 0, pos)
	unit.role = role
	if kind != "Spire":
		var goal = protected.pos if role == "hunter" else game.flight.pos
		unit.vel = pos.direction_to(goal) * 130.0
	return unit

func _defense_wave():
	wave += 1
	var sign_x = 1 if wave == 1 else -1
	_spawn("Atlas" if wave == 1 else "Manta", Vector3(sign_x * 480, 370, -1280), "hunter")
	_spawn("Talon", Vector3(-sign_x * 385, 535, -1450), "hunter")
	if wave == 2: _spawn("Vector", Vector3(-520, 415, 1730), "hunter")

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
			markers[0] = protected.pos
			if protected.hp <= 0:
				end(false, "Lark was lost before reaching the beacon.")
			elif protected.pos.distance_to(protected.goal) <= 180.0:
				if protected.hp >= protected.max_hp * 0.5:
					end(true, "Lark reached the beacon with her crew safe.")
				else:
					end(false, "Lark reached the beacon below half strength.")
			elif time > limit + 18:
				end(false, "Lark missed its pickup window.")
			elif stage == 0 and time >= limit*0.48:
				stage = 1
				_spawn("Talon", protected.pos + Vector3(-290, 135, -1560), "hunter")
				game.notify("Lark is halfway home. Another contact approaching.")
				_radio("Another hunter is closing on Lark. Kite is moving to intercept.")
		1:
			var delta = focus.pos - game.flight.pos
			var radius = float(game.tuning.combat.get("drop_radius", 135))
			if Vector2(delta.x, delta.z).length() <= radius:
				objective = "In the drop zone. Press H now."
				if stage == 0:
					stage = 1
					_radio("Drop zone confirmed. Press H to release the payload.")
			else: objective = DATA[id].objective
			if focus.hp <= 0: end(true, "Relay offline. The island crews can transmit again.")
			elif time >= limit: end(false, "The relay is still online. The flight window has closed.")
		2:
			if stage == 0:
				markers[0] = roster[0].pos
				if time >= 3.5:
					stage = 1
					for u in roster:
						u.team = 0
						u.role = "fighter"
					game.notify("Contacts identified. Corridor closed to civilian traffic.")
					_radio("Control confirms hostiles. Clear the three aircraft from the corridor.")
					objective = "Clear all three contacts before the timer runs out."
			else:
				markers.clear()
				for u in roster:
					if u.hp > 0: markers.append(u.pos)
				if remaining == 0: end(true, "The air corridor has reopened.")
				elif time >= limit: end(false, "The formation crossed the patrol boundary.")
		3:
			if protected.hp <= 0: end(false, "The Northstar tower fell before relief arrived.")
			elif wave == 2 and remaining == 0:
				end(true, "Northstar is secure. Relief has taken over.")
			elif time >= limit:
				if protected.hp >= protected.max_hp * 0.5:
					end(true, "Northstar held until relief arrived.")
				else:
					end(false, "Northstar fell below half strength before relief.")
			elif wave == 1 and (remaining == 0 or time >= limit * 0.46):
				_defense_wave()
				game.notify("Second wave approaching Northstar")
				_radio("Northstar, second wave inbound. Kite is covering the approach.")
		4:
			var gate = markers[0]
			var nearest = previous
			if previous.distance_squared_to(game.flight.pos) > 0.0001:
				nearest = Geometry3D.get_closest_point_to_segment(gate, previous, game.flight.pos)
			if nearest.distance_to(gate) <= game.tuning.mission.course_radius:
				stage += 1
				markers.pop_front()
				game.combat.score += 100
				if markers.is_empty(): end(true, "All six gates cleared in order.")
				else:
					game.notify("Gate %d / 6 cleared" % stage)
					if stage == 1: _radio("First gate clear. Hold this altitude for the next marker.")
			elif time >= limit: end(false, "Time expired at gate %d of 6." % (stage + 1))
		5:
			markers[0] = focus.pos
			if focus.hp <= 0: end(true, "Leviathan is down. The sky is clear.")
			elif time >= limit: end(false, "Leviathan left the airspace.")
			elif focus.hp <= focus.max_hp * 0.5 and feedback_stage == 0:
				feedback_stage = 1
				objective = "Leviathan is below half strength. Keep pressure on the carrier."
				game.notify("Leviathan is breaking apart. Stay on the carrier.")
				_radio("Leviathan's armor is failing. Stay on target and finish the carrier.")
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
			var route = maxf(1, cargo_departure - protected.goal.z)
			var progress = clampi(roundi((cargo_departure - protected.pos.z) * 100 / route), 0, 100)
			return "LARK %d%%   •   ROUTE %d%%" % [ceili(100 * protected.hp / protected.max_hp), progress]
		1: return "PAYLOAD %d   •   %s" % [game.combat.bombs, timer]
		2: return "CONTACTS %d   •   %s" % [3 if stage == 0 else hostile_count(), timer]
		3: return "TOWER %d%%  •  WAVE %d/2  •  %s" % [ceili(100 * protected.hp / protected.max_hp), wave, timer]
		4: return "GATES %d/6   •   %s" % [stage, timer]
		5: return "CARRIER %d%%   •   %s" % [ceili(100 * focus.hp / focus.max_hp), timer]
		7:
			if arena_clock > 0: return "NEXT WAVE IN %ds" % ceili(arena_clock)
			return "WAVE %02d   •   CONTACTS %d" % [wave, hostile_count()]
		8: return "EXERCISE %02d / %02d" % [mini(stage + 1, LESSON_COUNT), LESSON_COUNT]
	return "FLIGHT TIME %02d:%02d" % [int(time / 60), int(time) % 60]
