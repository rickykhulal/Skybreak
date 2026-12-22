extends RefCounted
## Serializable story progression for the six fixed campaign sorties.
## Only mission IDs, outcome codes, and boolean story flags are persisted.
const MISSION_IDS = [0, 1, 2, 3, 4, 5]
const FLAG_BY_MISSION = {
	0: "lark_safe",
	1: "relay_disabled",
	2: "corridor_clear",
	3: "northstar_secure",
	4: "course_complete",
	5: "leviathan_defeated"
}
const STORY_LINKS = [
	"Lark's safe arrival gives Northstar the relay's last known location.",
	"The disabled relay exposes the spoofed patrol traffic ahead.",
	"Control can route the hostile formation away from Northstar.",
	"Northstar's relief crew clears the channel for the low-level route.",
	"The cleared route brings Kite within range of Leviathan.",
	"The archipelago is secure."
]
const DEFAULT_STATE = {
	"checkpoint": 0,
	"checkpoint_stage": 0,
	"active_mission": -1,
	"outcomes": {},
	"flags": {}
}
var state: Dictionary = DEFAULT_STATE.duplicate(true)

func reset() -> void:
	state = DEFAULT_STATE.duplicate(true)

func load_state(value: Variant) -> void:
	reset()
	if typeof(value) != TYPE_DICTIONARY:
		return
	var checkpoint_value = value.get("checkpoint", 0)
	if typeof(checkpoint_value) in [TYPE_INT, TYPE_FLOAT]:
		state.checkpoint = clampi(int(checkpoint_value), 0, MISSION_IDS.size())
	var stage_value = value.get("checkpoint_stage", 0)
	if typeof(stage_value) in [TYPE_INT, TYPE_FLOAT]:
		state.checkpoint_stage = maxi(0, int(stage_value))
	var active_value = value.get("active_mission", -1)
	if typeof(active_value) in [TYPE_INT, TYPE_FLOAT]:
		var active = int(active_value)
		if active in MISSION_IDS and active <= state.checkpoint:
			state.active_mission = active
	var outcomes_value = value.get("outcomes", {})
	if typeof(outcomes_value) == TYPE_DICTIONARY:
		for mission_id in MISSION_IDS:
			var result = outcomes_value.get(str(mission_id), "")
			if result in ["won", "failed"]:
				state.outcomes[str(mission_id)] = result
	var flags_value = value.get("flags", {})
	if typeof(flags_value) == TYPE_DICTIONARY:
		for mission_id in MISSION_IDS:
			var flag_name: String = FLAG_BY_MISSION[mission_id]
			if bool(flags_value.get(flag_name, false)):
				state.flags[flag_name] = true

func to_dict() -> Dictionary:
	return state.duplicate(true)

func is_story_mission(mission_id: int) -> bool:
	return mission_id in MISSION_IDS

func is_unlocked(mission_id: int) -> bool:
	return is_story_mission(mission_id) and mission_id <= int(state.checkpoint)

func resume_mission() -> int:
	var active = int(state.active_mission)
	if active in MISSION_IDS and active <= int(state.checkpoint):
		return active
	return mini(int(state.checkpoint), MISSION_IDS.size() - 1)

func is_complete() -> bool:
	return int(state.checkpoint) >= MISSION_IDS.size()

func begin_sortie(mission_id: int, resume_checkpoint: bool = false) -> bool:
	if not is_unlocked(mission_id):
		return false
	var saved_stage = int(state.checkpoint_stage) if resume_checkpoint and int(state.active_mission) == mission_id else 0
	state.active_mission = mission_id
	state.checkpoint_stage = saved_stage
	state.outcomes[str(mission_id)] = "in_progress"
	return true

func record_stage(mission_id: int, stage: int) -> bool:
	if not is_story_mission(mission_id) or int(state.active_mission) != mission_id:
		return false
	var next_stage = maxi(0, int(stage))
	if next_stage <= int(state.checkpoint_stage):
		return false
	state.checkpoint_stage = next_stage
	return true

func finish_sortie(mission_id: int, won: bool) -> bool:
	if not is_story_mission(mission_id):
		return false
	var result = "won" if won else "failed"
	state.outcomes[str(mission_id)] = result
	if won:
		state.flags[FLAG_BY_MISSION[mission_id]] = true
		if mission_id == int(state.checkpoint):
			state.checkpoint = mini(mission_id + 1, MISSION_IDS.size())
		state.checkpoint_stage = 0
		state.active_mission = -1
	else:
		state.active_mission = mission_id
	return true

func story_link_for(mission_id: int) -> String:
	if not is_story_mission(mission_id):
		return ""
	if mission_id == 0:
		return ""
	var previous_flag: String = FLAG_BY_MISSION[mission_id - 1]
	if bool(state.flags.get(previous_flag, false)):
		return STORY_LINKS[mission_id - 1]
	return ""
