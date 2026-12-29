# 시스템 글꼴에 의존하지 않고 배포 글꼴만으로 게임 문구와 한글 닉네임을 표시할 수 있는지 검사한다.
extends SceneTree

const FONT := preload("res://fonts/game_font.tres")

var _missing := {}
var _files := 0
var _tokens := RegEx.create_from_string(r"""#.*|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'""")


func _init() -> void:
	_check_text("…·", "말줄임표와 가운뎃점")
	for code in range(0xAC00, 0xD7A4):
		_check_char(code, "한글 닉네임")
	for code in range(32, 127):
		_check_char(code, "영문과 기호")
	for folder in ["res://scripts", "res://scenes", "res://assets/data"]:
		_scan(folder)
	for code: int in _missing.keys().slice(0, 12):
		printerr("%s - U+%04X %s" % [_missing[code], code, String.chr(code)])
	print("Glyph check: %d files, %d missing" % [_files, _missing.size()])
	# 첫 프레임에 자동으로 시작되는 로비 음악을 게임과 같은 순서로 정리한다.
	await process_frame
	await root.get_node("Audio").quit_game()
	quit(0 if _files > 0 and _missing.is_empty() else 1)


func _scan(folder: String) -> void:
	for subdir in DirAccess.get_directories_at(folder):
		_scan(folder.path_join(subdir))
	for file in DirAccess.get_files_at(folder):
		if file == "account_keys.gd" or file.get_extension() not in ["gd", "tscn", "json"]:
			continue
		_files += 1
		var path := folder.path_join(file)
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			for token in _tokens.search_all(lines[i]):
				var value := token.get_string()
				if not value.begins_with("#"):
					_check_text(value.c_unescape(), "%s:%d" % [path, i + 1])


func _check_text(value: String, source: String) -> void:
	for i in value.length():
		_check_char(value.unicode_at(i), source)


func _check_char(code: int, source: String) -> void:
	if code >= 32 and not FONT.has_char(code) and not _missing.has(code):
		_missing[code] = source
