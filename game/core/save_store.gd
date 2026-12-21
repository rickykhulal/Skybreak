extends RefCounted

## Reads JSON save files with a previous-good-copy fallback and writes a
## versioned temporary file before replacing the primary.
static func read_json(path: String, current_version: int) -> Dictionary:
	for candidate in [path, path+".bak"]:
		if not FileAccess.file_exists(candidate): continue
		var parser = JSON.new()
		if parser.parse(FileAccess.get_file_as_string(candidate))!=OK: continue
		var parsed = parser.data
		if typeof(parsed)!=TYPE_DICTIONARY: continue
		var version = parsed.get("_schema_version",1)
		if typeof(version) not in [TYPE_INT,TYPE_FLOAT] or int(version)<1 or int(version)>current_version: continue
		var recovered = candidate!=path
		if recovered:
			var absolute_path = ProjectSettings.globalize_path(path)
			var absolute_backup = ProjectSettings.globalize_path(candidate)
			DirAccess.remove_absolute(absolute_path)
			if DirAccess.copy_absolute(absolute_backup,absolute_path)!=OK:
				push_warning("Loaded backup save but could not restore primary file: "+path)
			else:
				print("Recovered save from backup: "+path)
		return {"found":true,"recovered":recovered,"data":parsed}
	return {"found":false,"recovered":false,"data":{}}

static func write_json(path: String, data: Dictionary, current_version: int) -> bool:
	var payload = data.duplicate(true)
	payload["_schema_version"] = current_version
	var temp_path = path+".tmp"
	var file = FileAccess.open(temp_path,FileAccess.WRITE)
	if file==null:
		push_warning("Could not open temporary save file: "+temp_path)
		return false
	file.store_string(JSON.stringify(payload,"  "))
	file.flush()
	file.close()
	var absolute_path = ProjectSettings.globalize_path(path)
	var absolute_temp = ProjectSettings.globalize_path(temp_path)
	var absolute_backup = ProjectSettings.globalize_path(path+".bak")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(absolute_backup)
		if DirAccess.copy_absolute(absolute_path,absolute_backup)!=OK:
			DirAccess.remove_absolute(absolute_temp)
			push_warning("Could not preserve previous save as backup: "+path)
			return false
		DirAccess.remove_absolute(absolute_path)
	var result = DirAccess.rename_absolute(absolute_temp,absolute_path)
	if result!=OK:
		DirAccess.remove_absolute(absolute_temp)
		push_warning("Could not replace save file: "+path)
	return result==OK
