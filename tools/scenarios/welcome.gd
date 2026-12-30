## 별도 프로젝트 사본과 빈 테스트 프로필에서만 실행한다.
extends Node

const Guide = preload("res://scripts/screens/service_guide.gd")
const Flow = preload("res://scripts/autoload/onboarding.gd")
const Accounts = preload("res://scripts/screens/account_panel.gd")
var dev


func _shot(id: String) -> void:
	if DisplayServer.get_name() != "headless":
		await dev.shot(id)


func _press(text: String, frames := 24) -> void:
	var button = dev.find_button(get_tree().root, text)
	if not is_instance_valid(button) or button.disabled:
		push_error("사용할 수 없는 버튼 " + text)
		get_tree().quit(1)
		return
	button.pressed.emit()
	await dev.frames(frames)


func run(p_dev) -> void:
	dev = p_dev
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or Save.has_user() or Account.is_linked() or Account.has_legacy():
		push_error("사용자 저장소와 분리한 빈 테스트 프로젝트에서만 실행할 수 있습니다.")
		get_tree().quit(1)
		return
	await UI.go("res://scenes/title.tscn")
	await _shot("00-title")
	await _press("이용 안내")
	await _shot("00-resources")
	await _press("닫기")
	await _press("입사하기")
	assert(not Guide.accepted() and dev.find_button(get_tree().root, "확인하고").disabled)
	await _shot("01-terms")
	await _press("개인정보처리방침 보기")
	await _shot("02-privacy")
	await _press("닫기")
	var checks := get_tree().current_scene.find_children("*", "CheckBox", true, false)
	assert(checks.size() == 2)
	checks[0].button_pressed = true
	assert(dev.find_button(get_tree().root, "확인하고").disabled)
	checks[1].button_pressed = true
	await _press("확인하고")
	assert(Guide.accepted() and not Guide.accepted("online"))
	await _shot("03-choice")
	await _press("게스트로 시작")
	await _shot("04-prologue")
	await _press("다음")
	await _shot("05-notice")
	await _press("다음")
	await _shot("06-copier")
	await _press("다음")
	await _shot("07-project")
	await _press("사원증 만들기")
	await _shot("08-name")
	var edit: LineEdit = get_tree().current_scene.find_children("*", "LineEdit", true, false)[0]
	edit.text = "월급날"
	await _press("사원증 발급")
	assert(Save.user.name == "월급날" and Flow.phase() == "badge" and not Account.has_legacy())
	await _shot("09-badge")
	await UI.go("res://scenes/title.tscn")
	await _press("출근하기")
	assert(Flow.phase() == "badge")
	await _press("교육 건너뛰기")
	assert(Flow.phase() == "reward")
	await _shot("10-reward")
	await _press("받고 출근하기")
	assert(Flow.phase() == "complete" and Save.user.gold == 1500 and Save.user.time == Save.MAX_TIME + 3)
	Flow.collect_welcome()
	assert(Save.user.gold == 1500 and Save.user.mails[0].claimed and Save.valid_user(Save.user))
	var backup := Save.export_user_json()
	var main = get_tree().current_scene
	main._open_settings()
	await dev.frames(20)
	await _shot("11-settings")
	await _press("프롤로그 다시 보기")
	await _press("건너뛰기")
	assert(Save.user.gold == 1500 and Flow.phase() == "complete")
	main = get_tree().current_scene
	main._open_settings()
	await dev.frames(20)
	await _press("계정 관리")
	await _shot("12-accounts")
	await _press("Google 연동")
	await _shot("13-online")
	await _press("취소")
	assert(not Account.can_sync() and not Guide.accepted("online"))
	Accounts.manage(main)
	await dev.frames(20)
	await _press("계정 및 데이터 삭제")
	await _shot("14-delete")
	edit = main.find_children("*", "LineEdit", true, false)[0]
	assert(dev.find_button(get_tree().root, "영구 삭제").disabled)
	edit.text = "삭제"
	edit.text_changed.emit(edit.text)
	await _press("영구 삭제")
	assert(not Save.has_user() and not Guide.accepted())
	# 기존 이용자는 신규 보상, 프롤로그, 교육이 자동으로 시작되지 않는다.
	var legacy := JSON.parse_string(backup) as Dictionary
	legacy.erase("onboarding")
	Save.replace_user(legacy)
	assert(not Flow.is_new_hire() and Flow.phase() == "complete")
	Guide._remember("terms")
	await UI.go("res://scenes/title.tscn")
	await _press("출근하기")
	assert(get_tree().current_scene.scene_file_path == Flow.MAIN)
	Accounts.import_backup(get_tree().current_scene)
	await dev.frames(18)
	get_tree().current_scene.find_children("*", "TextEdit", true, false)[0].text = backup
	await _press("기록 확인")
	await _press("복구")
	assert(Flow.is_new_hire() and Save.user.name == "월급날" and Save.user.gold == 1500)
	Save.settings.set_value("service", "terms", "0")
	assert(not Guide.accepted())
	dev.say("welcome: PASS")
	dev.finish()
