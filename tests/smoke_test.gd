extends SceneTree

## Automated headless smoke test for Frame Breaker VR.
## Run with: godot --headless --script res://tests/smoke_test.gd


var _failures: int = 0


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		printerr("ASSERTION FAILED: %s" % message)
		_failures += 1


func _init() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	_assert_true(packed != null, "Failed to load res://scenes/main.tscn")
	if packed == null:
		quit(1)
		return

	var main: Node3D = packed.instantiate() as Node3D
	_assert_true(main != null, "Failed to instantiate Main scene")
	if main == null:
		quit(1)
		return

	root.add_child(main)
	for _i in range(4):
		await process_frame

	# Verify core scene subsystems exist
	_assert_true(main.get_node_or_null("SoundFX") != null, "SoundFX node missing")
	_assert_true(main.get_node_or_null("Arena") != null, "Arena node missing")
	_assert_true(main.get_node_or_null("XROrigin3D/LeftController") != null, "LeftController missing")
	_assert_true(main.get_node_or_null("XROrigin3D/RightController") != null, "RightController missing")
	_assert_true(main.get_node_or_null("UIContainer/MenuPanel") != null, "MenuPanel missing")

	# Start Survival mode and verify initial targets spawn
	_assert_true(int(main.call("get_state")) == 0, "Expected initial state MENU (0)")
	main.call("start_game", 0)
	await process_frame
	await process_frame

	_assert_true(int(main.call("get_state")) == 1, "Expected state PLAYING (1) after starting Survival")
	var targets: Array = main.call("get_active_targets") as Array
	_assert_true(targets.size() >= 1, "Expected at least 1 active target after starting Survival")

	# Simulate destroying the first target and verify score + combo increment
	if targets.size() >= 1:
		var target: TargetEntity = targets[0] as TargetEntity
		_assert_true(target != null, "First active target is not a TargetEntity")
		if target != null:
			target.apply_hit(10, target.global_position)
			await process_frame
			_assert_true(int(main.call("get_score")) > 0, "Expected score > 0 after destroying target")
			_assert_true(int(main.call("get_combo")) >= 1, "Expected combo >= 1 after destroying target")

	# Cycle foveation level and verify wrap-around
	var start_fov: int = int(main.call("get_foveation_level"))
	main.call("cycle_foveation")
	var next_fov: int = int(main.call("get_foveation_level"))
	_assert_true(next_fov == (start_fov + 1) % 4, "cycle_foveation did not advance level properly")

	# Start Arcade mode and verify targets spawn
	main.call("start_game", 1)
	await process_frame
	var arcade_targets: Array = main.call("get_active_targets") as Array
	_assert_true(int(main.call("get_state")) == 1, "Expected state PLAYING (1) in Arcade mode")
	_assert_true(arcade_targets.size() >= 1, "Expected targets in Arcade mode")

	# Return to menu cleanly
	main.call("return_to_menu")
	await process_frame
	_assert_true(int(main.call("get_state")) == 0, "Expected state MENU (0) after return_to_menu")

	main.queue_free()
	await process_frame

	if _failures > 0:
		printerr("SMOKE_TEST_FAILED (%d failure(s))" % _failures)
		quit(1)
	else:
		print("SMOKE_TEST_PASSED")
		quit(0)
