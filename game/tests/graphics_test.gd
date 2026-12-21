extends SceneTree

var failures = 0

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	var graphics = preload("res://core/graphics.gd")
	var gib = 1024 * 1024 * 1024
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_DISCRETE, 8, 16 * gib) == 2, "strong discrete PC starts at High")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_DISCRETE, 4, 8 * gib) == 2, "GTX 1650 class PC can start at High")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_DISCRETE, 4, 4 * gib) == 1, "memory-limited discrete PC starts at Medium")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_INTEGRATED, 8, 16 * gib) == 1, "strong integrated PC starts at Medium")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_INTEGRATED, 4, 8 * gib) == 0, "basic integrated PC starts at Low")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_OTHER, 8, 16 * gib) == 1, "unknown adapter stays conservative")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_CPU, 32, 64 * gib) == 0, "software renderer starts at Low")
	check(graphics.detect_first_run_quality() in [0, 1, 2], "live adapter detection returns a supported preset")
	print("Graphics preset checks complete, failures = ", failures)
	quit(failures)
