extends SceneTree
var failures=0
func check(ok,label):
	if not ok: failures+=1; printerr("FAIL ",label)
func _initialize():
	var p=preload("res://core/profile.gd").new()
	p.path="user://profile_test.json"
	p.data.credits=5000
	check(p.buy("Vector"),"buy aircraft")
	check(p.data.selected=="Vector" and p.data.credits==4250,"aircraft purchase")
	check(p.buy("speed") and p.level_of("speed")==1,"speed upgrade")
	check(p.data.credits==4125,"upgrade charge")
	var q=preload("res://core/profile.gd").new()
	q.path=p.path
	q.load_profile()
	check(q.data.selected=="Vector" and q.data.upgrades.speed==1,"reload")
	var xp=q.data.xp
	q.reward(true,0,400)
	check(q.data.xp>xp and 0 in q.data.cleared,"mission award")
	var after=q.data.credits
	q.reward(true,0,100)
	check(q.data.credits>=after,"replay award")
	check(q.rank_name()=="Pilot","rank")
	var old_xp=q.data.xp
	q.reward(true,6,9999)
	check(q.data.xp==old_xp and q.payout==[0,0],"free flight")
	q.reward(true,7,0)
	check(q.data.xp==old_xp and 7 not in q.data.cleared,"no award for leaving an empty arena")
	for score in [12,99,98,101,0,40]: q.reward(false,7,score)
	var r=preload("res://core/profile.gd").new()
	r.path=p.path
	r.load_profile()
	check(r.data.scores==[101,99,98,40,12],"top five arena scores on disk")
	print("Pilot profile checks complete, failures = ",failures)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	quit(failures)
