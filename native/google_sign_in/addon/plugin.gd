@tool
extends EditorPlugin

var android_export: EditorExportPlugin


func _enter_tree() -> void:
	android_export = AndroidExport.new()
	add_export_plugin(android_export)


func _exit_tree() -> void:
	remove_export_plugin(android_export)
	android_export = null


class AndroidExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "CompanyGoogle"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var variant := "debug" if debug else "release"
		return PackedStringArray(["company_google/company-google-%s.aar" % variant])

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		var text := FileAccess.get_file_as_string("res://addons/company_google/maven.txt")
		return text.replace("\r", "").split("\n", false)
