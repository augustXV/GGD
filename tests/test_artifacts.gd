extends RefCounted

# Runner supplies an existing, unique output directory. Manual capture keeps its old path.
static func path(original: String) -> String:
	var directory := OS.get_environment("GGD_TEST_ARTIFACTS")
	if directory.is_empty():
		return original
	return directory.path_join(original.replace("\\", "/").get_file())
