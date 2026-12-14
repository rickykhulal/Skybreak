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

func setup(options, ports):
	settings = options
	cfg = ports
	bound = peer.bind(int(ports.port),"127.0.0.1") == OK
	video_bound = video.bind(int(ports.preview),"127.0.0.1",1048576) == OK
	command.set_dest_address("127.0.0.1",int(ports.command))
	if not bound: print("Controls port in use. Keyboard active.")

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

func stick(axis):
	var x = Input.get_joy_axis(pad,axis) if pad >= 0 else 0.0
	return signf(x)*maxf(0,absf(x)-0.16)/0.84

func down(k):
	return Input.is_physical_key_pressed(k) or (k in [KEY_SHIFT,KEY_CTRL] and Input.is_key_pressed(k))

func poll():
	pump()
	var pads = Input.get_connected_joypads()
	pad = -1 if pads.is_empty() else pads[0]
	var live = status == "tracking"
	var c = {}
	var manual = false
	for row in [["pitch",KEY_S,KEY_W,stick(JOY_AXIS_LEFT_Y)],["roll",KEY_D,KEY_A,stick(JOY_AXIS_LEFT_X)],["yaw",KEY_E,KEY_Q,stick(JOY_AXIS_RIGHT_X)],["throttle",KEY_SHIFT,KEY_CTRL,stick(JOY_AXIS_TRIGGER_RIGHT)-stick(JOY_AXIS_TRIGGER_LEFT)]]:
		var k = row[0]
		var v = float(down(row[1]))-float(down(row[2]))
		if v == 0: v = row[3]
		if v != 0: manual = true
		elif live: v = packet[k]*settings.get(k,1.0)
		c[k] = clampf(v,-1,1)
	var actions = packet.actions if live else []
	for row in [["gun",KEY_SPACE,JOY_BUTTON_A],["missile",KEY_F,JOY_BUTTON_B],["lock",KEY_R,JOY_BUTTON_X],["flare",KEY_C,JOY_BUTTON_Y],["boost",KEY_B,JOY_BUTTON_RIGHT_SHOULDER],["gear",KEY_G,JOY_BUTTON_LEFT_SHOULDER],["prev",KEY_BRACKETLEFT,JOY_BUTTON_DPAD_LEFT],["next",KEY_BRACKETRIGHT,JOY_BUTTON_DPAD_RIGHT]]:
		var k = row[0]
		var active = down(row[1]) or button(row[2]) or k in actions
		c[k] = active and (k in ["gun","boost"] or not previous.get(k,false))
		previous[k] = active
	if c.prev or c.next: use_missile = not use_missile
	if use_missile and "gun" in actions and not down(KEY_SPACE):
		c.gun = false
		c.missile = c.missile or not previous.get("pinched",false)
	previous.pinched = "gun" in actions
	c.assist = not manual and not live and last_good >= 0 and (Time.get_ticks_msec()-last_good >= cfg.lost_ms or status == "lost")
	return c
