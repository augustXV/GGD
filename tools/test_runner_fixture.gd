extends SceneTree

func _initialize() -> void:
	var mode := OS.get_cmdline_user_args()[0]
	match mode:
		"exit":
			print("FAIL: intentional runner fixture")
			quit(7)
		"error":
			push_error("Intentional runner error with exit 0")
			quit(0)
		"timeout":
			pass
		"profile":
			var actual := OS.get_user_data_dir().replace("\\", "/")
			var expected := OS.get_environment("GGD_TEST_USER_ROOT")
			var ok := actual.begins_with(expected + "/") or actual == expected
			print("PASS: " if ok else "FAIL: ", "isolated user:// ", actual)
			quit(0 if ok else 1)
