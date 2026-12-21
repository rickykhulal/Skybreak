extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	var Campaign = preload("res://core/campaign.gd")
	var campaign = Campaign.new()
	check(campaign.resume_mission() == 0, "fresh campaign resumes first mission")
	check(campaign.is_unlocked(0) and not campaign.is_unlocked(1), "only first mission unlocked")
	check(campaign.begin_sortie(0), "start first mission")
	check(campaign.to_dict()["active_mission"] == 0, "active mission checkpoint")
	check(campaign.record_stage(0, 1), "record sortie stage")
	check(campaign.to_dict()["checkpoint_stage"] == 1, "stage checkpoint persists in memory")
	check(campaign.finish_sortie(0, false), "record failed sortie")
	check(campaign.resume_mission() == 0 and not campaign.is_unlocked(1), "failed sortie stays available")
	check(campaign.finish_sortie(0, true), "record successful sortie")
	check(campaign.is_unlocked(1) and campaign.resume_mission() == 1, "success unlocks next mission")
	check(campaign.story_link_for(1).contains("Lark"), "story link follows prior outcome")
	var persisted = campaign.to_dict()
	var restored = Campaign.new()
	restored.load_state(persisted)
	check(restored.is_unlocked(1) and restored.to_dict()["flags"].get("lark_safe", false), "checkpoint restores flags")
	restored.load_state({"checkpoint": 99, "active_mission": 5, "outcomes": {"5": "won"}, "flags": {"leviathan_defeated": true}})
	check(restored.is_complete() and restored.resume_mission() == 5, "completed campaign clamps restore")
	print("Campaign checks complete, failures = ", failures)
	quit(failures)
