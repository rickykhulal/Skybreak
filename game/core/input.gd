extends RefCounted

# The UDP channels are independent so a delayed video frame never blocks controls.
var peer = PacketPeerUDP.new()
var video = PacketPeerUDP.new()
var command = PacketPeerUDP.new()
var packet = {}
var previous = {}
var preview
var latency = -1.0
var last_good = -1
var last_video = -10000
var last_received = -10000
var status = "offline"
var bound = false
var video_bound = false
var settings
var cfg
var pad = -1
var use_missile = false
var bindings = {}

const DEFAULT_BINDINGS = {
	"keyboard_axes": {
		"pitch": [KEY_W, KEY_S],
		"roll": [KEY_A, KEY_D],
		"yaw": [KEY_Q, KEY_E],
		"throttle": [KEY_CTRL, KEY_SHIFT]
	},
	"keyboard_actions": {
		"gun": KEY_SPACE, "missile": KEY_F, "lock": KEY_R, "flare": KEY_C,
		"boost": KEY_B, "gear": KEY_G, "prev": KEY_BRACKETLEFT, "next": KEY_BRACKETRIGHT
	},
	"pad_axes": {
		"pitch": [JOY_AXIS_LEFT_Y, -1.0],
		"roll": [JOY_AXIS_LEFT_X, 1.0],
		"yaw": [JOY_AXIS_RIGHT_X, 1.0],
		"throttle": {"positive": JOY_AXIS_TRIGGER_RIGHT, "negative": JOY_AXIS_TRIGGER_LEFT}
	},
	"pad_actions": {
		"gun": JOY_BUTTON_A, "missile": JOY_BUTTON_B, "lock": JOY_BUTTON_X, "flare": JOY_BUTTON_Y,
		"boost": JOY_BUTTON_RIGHT_SHOULDER, "gear": JOY_BUTTON_LEFT_SHOULDER,
		"prev": JOY_BUTTON_DPAD_LEFT, "next": JOY_BUTTON_DPAD_RIGHT
	},
	"system_keys": {
		"pause": KEY_P, "camera": KEY_V, "map": KEY_M, "board": KEY_TAB,
		"calibrate": KEY_J, "preview": KEY_I, "fullscreen": KEY_F11, "bomb": KEY_H, "help": KEY_F1,
		"wing_attack": KEY_F5, "wing_cover": KEY_F6
	},
	"system_pad": {
		"pause": JOY_BUTTON_START, "camera": JOY_BUTTON_BACK,
		"map": JOY_BUTTON_DPAD_UP, "board": JOY_BUTTON_DPAD_DOWN,
		"calibrate": -1, "preview": -1, "fullscreen": -1, "bomb": -1, "help": -1,
		"wing_attack": JOY_BUTTON_LEFT_STICK, "wing_cover": JOY_BUTTON_RIGHT_STICK
	}
}

func setup(options, ports):
	settings = options
	cfg = ports
	setup_bindings()
	bound = peer.bind(int(ports.port),"127.0.0.1") == OK
	video_bound = video.bind(int(ports.preview),"127.0.0.1",1048576) == OK
	command.set_dest_address("127.0.0.1",int(ports.command))
	if not bound: print("Controls port in use. Keyboard active.")

func setup_bindings():
	bindings = DEFAULT_BINDINGS.duplicate(true)
	if typeof(settings.get("bindings")) == TYPE_DICTIONARY:
		merge_bindings(settings.bindings)
	# Older settings schemas do not include a bindings field, so read just this
	# optional section until the next settings save upgrades the file.
	var file = FileAccess.open("user://settings.json", FileAccess.READ)
	if file:
		var parsed = JSON.parse_string(file.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("bindings")) == TYPE_DICTIONARY:
			merge_bindings(parsed.bindings)
	settings["bindings"] = bindings

func merge_bindings(source):
	for group in DEFAULT_BINDINGS:
		var entries = source.get(group, {})
		if typeof(entries) != TYPE_DICTIONARY: continue
		for action in DEFAULT_BINDINGS[group]:
			if not entries.has(action): continue
			var value = entries[action]
			if group == "keyboard_axes":
				if typeof(value) == TYPE_ARRAY and value.size() == 2:
					var negative=integer_value(value[0],0,16777215)
					var positive=integer_value(value[1],0,16777215)
					if negative>=0 and positive>=0: bindings[group][action]=[negative,positive]
			elif group == "keyboard_actions" or group == "pad_actions" or group == "system_keys":
				var code=integer_value(value,0,16777215)
				if code>=0: bindings[group][action]=code
			elif group == "system_pad":
				var button_id=integer_value(value,-1,64)
				if button_id>=-1: bindings[group][action]=button_id
			elif group == "pad_axes":
				if typeof(value) == TYPE_ARRAY and value.size() == 2:
					var axis=integer_value(value[0],0,JOY_AXIS_MAX-1)
					var sign_value=finite_number(value[1])
					if axis>=0 and sign_value!=null: bindings[group][action]=[axis,1.0 if sign_value>=0 else -1.0]
				elif action == "throttle" and typeof(value) == TYPE_DICTIONARY:
					var positive=integer_value(value.get("positive",JOY_AXIS_TRIGGER_RIGHT),0,JOY_AXIS_MAX-1)
					var negative=integer_value(value.get("negative",JOY_AXIS_TRIGGER_LEFT),0,JOY_AXIS_MAX-1)
					if positive>=0 and negative>=0: bindings[group][action]={"positive":positive,"negative":negative}

func finite_number(value):
	if typeof(value) not in [TYPE_INT,TYPE_FLOAT]: return null
	var number=float(value)
	return number if is_finite(number) else null

func integer_value(value,minimum,maximum):
	var number=finite_number(value)
	if number==null or absf(number-roundf(number))>0.00001: return -2147483648
	var result=int(roundf(number))
	return result if result>=minimum and result<=maximum else -2147483648

func calibrate():
	command.put_packet("CALIBRATE".to_utf8_buffer())
	last_good = -1

func accept(p, epoch, now):
	if typeof(p) != TYPE_DICTIONARY or p.get("v",0) != 1: return
	for k in ["seq","t_ms","roll","pitch","yaw","throttle","cal","confidence"]:
		if typeof(p.get(k)) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(p[k]): return
	if typeof(p.get("actions")) != TYPE_ARRAY or typeof(p.get("gesture")) != TYPE_STRING: return
	if p.get("status") not in ["tracking","calibrating","missing","lost","no_camera","error"]: return
	if epoch-p.t_ms > cfg.stale_ms or p.t_ms-epoch > 80: return
	if now-last_received < cfg.stale_ms and not packet.is_empty():
		if p.t_ms < packet.t_ms or (p.t_ms == packet.t_ms and p.seq <= packet.seq): return
	packet = p
	last_received = now
	latency = maxf(0, epoch - p.t_ms)
	if p.status == "tracking" and settings.gestures: last_good = now

func pump():
	var now = Time.get_ticks_msec()
	var epoch = Time.get_unix_time_from_system()*1000.0
	if bound:
		while peer.get_available_packet_count():
			var data = peer.get_packet()
			if data.size() < 4096: accept(JSON.parse_string(data.get_string_from_utf8()),epoch,now)
	status = packet.get("status","offline") if now-last_received <= cfg.stale_ms and epoch-packet.get("t_ms",0) <= cfg.stale_ms else "offline"
	if not bound: status = "port busy"
	if not settings.gestures:
		status = "disabled"
		last_good = -1
	var jpg
	if video_bound:
		while video.get_available_packet_count(): jpg = video.get_packet()
	if jpg != null and settings.preview and settings.gestures:
		var img = Image.new()
		if img.load_jpg_from_buffer(jpg) == OK:
			if preview == null or preview.get_size() != Vector2(img.get_size()): preview = ImageTexture.create_from_image(img)
			else: preview.update(img)
			last_video = now

func button(n):
	return pad >= 0 and Input.is_joy_button_pressed(pad,n)

func shape_axis(value):
	var dead_zone = clampf(float(settings.get("dead_zone",0.16)),0.0,0.4)
	var magnitude = maxf(0.0,absf(value)-dead_zone)/(1.0-dead_zone)
	return signf(value)*pow(magnitude,clampf(float(settings.get("response_curve",1.0)),0.5,2.0))

func stick(axis):
	var x = Input.get_joy_axis(pad,axis) if pad >= 0 else 0.0
	return shape_axis(x)

func pad_axis_value(action):
	var binding = bindings.pad_axes[action]
	if typeof(binding) == TYPE_DICTIONARY:
		return stick(int(binding.positive))-stick(int(binding.negative))
	return stick(int(binding[0]))*float(binding[1])

func matches_system_action(action, event):
	if not DEFAULT_BINDINGS.system_keys.has(action): return false
	if event is InputEventKey and event.pressed and not event.echo:
		var code = int(event.physical_keycode if event.physical_keycode else event.keycode)
		if code > 0 and code == int(bindings.system_keys.get(action,0)): return true
	if event is InputEventJoypadButton and event.pressed:
		var button_id = int(bindings.system_pad.get(action,-1))
		return button_id >= 0 and event.button_index == button_id
	return false

func system_action_down(action):
	if not DEFAULT_BINDINGS.system_keys.has(action): return false
	var key = int(bindings.system_keys.get(action,0))
	var button_id = int(bindings.system_pad.get(action,-1))
	return (key > 0 and down(key)) or (button_id >= 0 and button(button_id))

func down(k):
	return Input.is_physical_key_pressed(k) or (k in [KEY_SHIFT,KEY_CTRL] and Input.is_key_pressed(k))

func poll():
	pump()
	var pads = Input.get_connected_joypads()
	pad = -1 if pads.is_empty() else pads[0]
	var live = status == "tracking"
	var c = {}
	var manual = false
	for action in ["pitch","roll","yaw","throttle"]:
		var keys = bindings.keyboard_axes[action]
		var v = float(down(keys[1]))-float(down(keys[0]))
		if v == 0: v = pad_axis_value(action)
		if v != 0: manual = true
		elif live: v = packet[action]
		if action == "pitch" and settings.get("pitch_invert",false): v = -v
		c[action] = clampf(v*float(settings.get(action,1.0)),-1,1)
	var actions = packet.actions if live else []
	for k in bindings.keyboard_actions:
		var active = down(int(bindings.keyboard_actions[k])) or button(int(bindings.pad_actions[k])) or k in actions
		c[k] = active and (k in ["gun","boost"] or not previous.get(k,false))
		previous[k] = active
	c.bomb = system_action_down("bomb")
	if c.prev or c.next: use_missile = not use_missile
	var manual_gun=down(int(bindings.keyboard_actions["gun"])) or button(int(bindings.pad_actions["gun"]))
	if use_missile and "gun" in actions and not manual_gun:
		c.gun = false
		c.missile = c.missile or not previous.get("pinched",false)
	previous.pinched = "gun" in actions
	c.assist = not manual and not live and last_good >= 0 and (Time.get_ticks_msec()-last_good >= cfg.lost_ms or status == "lost")
	return c
