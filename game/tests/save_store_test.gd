extends SceneTree

const SAVE_STORE = preload("res://core/save_store.gd")
var failures = 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ",label)

func _initialize() -> void:
	var path = "user://settings_recovery_test.json"
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	check(SAVE_STORE.write_json(path,{"master":0.8,"subtitles":true},2),"initial settings write")
	check(SAVE_STORE.write_json(path,{"master":0.4,"subtitles":false},2),"settings update")
	check(FileAccess.file_exists(path+".bak"),"settings previous version backed up")
	var damaged = FileAccess.open(path,FileAccess.WRITE)
	damaged.store_string("{ corrupt settings")
	damaged.close()
	var recovered = SAVE_STORE.read_json(path,2)
	check(recovered.found and recovered.recovered,"corrupt settings recover")
	check(is_equal_approx(float(recovered.data.master),0.8) and recovered.data.subtitles,"backup restores previous settings")
	check(SAVE_STORE.read_json(path,2).found,"recovered primary restored")
	var future = FileAccess.open(path,FileAccess.WRITE)
	future.store_string(JSON.stringify({"_schema_version":99,"master":0.1}))
	future.close()
	var future_recovery = SAVE_STORE.read_json(path,2)
	check(future_recovery.found and future_recovery.recovered,"unsupported future version recovers backup")
	var missing = SAVE_STORE.read_json("user://settings_recovery_missing.json",2)
	check(not missing.found,"missing settings use defaults")
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Save recovery checks complete, failures = ",failures)
	quit(failures)
