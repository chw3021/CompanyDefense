## 빈 테스트 프로필과 mock_account.gd 자동 로드가 필수다. 실제 네트워크 요청을 허용하지 않는다.
extends Node

const Guide = preload("res://scripts/screens/service_guide.gd")
const Accounts = preload("res://scripts/screens/account_panel.gd")
const SIGN_IN := {"localId": "test", "email": "staff@example.invalid", "displayName": "Tester", "idToken": "sample", "refreshToken": "fake"}
var mock
var dev


func _shot(id: String) -> void:
	if DisplayServer.get_name() != "headless":
		await dev.shot(id)


func _press(text: String) -> void:
	assert(dev.press(text))
	await dev.frames(28)


func run(driver) -> void:
	dev = driver
	mock = Account
	if not OS.has_feature("editor") or not mock.has_method("simulate") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or Save.has_user() or Account.is_linked() or Account.has_legacy():
		push_error("모의 계정 전용 테스트 환경이 필요합니다.")
		get_tree().quit(1)
		return
	Save.create_user("기기")
	assert(await Account.claim_name("기기", "") == "")
	assert(not await Account.upload() and await Account.fetch_endless_ranks() == null)
	assert(not (await Account._firebase_sign_in("", false)).is_empty())
	assert(mock.requests.is_empty())
	Guide._remember("terms")
	Guide._remember("online")
	mock.simulate(200, SIGN_IN)
	assert(await Account._firebase_sign_in("", false) == "")
	assert(Account.sync_pending and not Account.can_sync() and not await Account.upload())
	assert(JSON.parse_string(FileAccess.get_file_as_string(Account.ACCOUNT_PATH)).sync_pending)
	assert(not Save.export_user_json().contains("refreshToken"))
	await UI.go("res://scenes/title.tscn")
	var scene = get_tree().current_scene
	mock.simulate(500, null)
	await Accounts.reconcile(scene)
	await dev.frames(14)
	assert(Account.sync_pending and Save.user.name == "기기")
	await _shot("15-held")
	await _press("닫기")
	mock.simulate(200, {"data": "{}"})
	assert(await Account.download() == null)
	mock.simulate(200, null)
	assert((await Account.download()).is_empty())
	var cloud := Save.user.duplicate(true)
	cloud.name = "클라우드"
	cloud.gold = 2110
	var row := {"data": JSON.stringify(cloud), "updated": 1777777777}
	mock.simulate(200, row, "one")
	await Accounts.reconcile(scene)
	await dev.frames(20)
	await _shot("16-conflict")
	await _press("보류")
	assert(Account.sync_pending and Save.user.name == "기기" and not await Account.upload())
	mock.simulate(200, row, "one")
	await Accounts.reconcile(scene)
	await dev.frames(14)
	await _press("클라우드 사용")
	assert(Account.can_sync() and Save.user.name == "클라우드" and Save.user.gold == 2110)
	mock.simulate(200, row, "two")
	assert(await Account.upload() and "if-match: one" in mock.requests.back().headers)
	mock.simulate(412, row)
	assert(not await Account.upload() and Account.sync_pending and "if-match: two" in mock.requests.back().headers)
	mock.simulate(200, row, "three")
	Save.user.name = "로컬"
	await Accounts.reconcile(get_tree().current_scene)
	await dev.frames(14)
	mock.simulate(200, null)
	mock.simulate(200, "test")
	mock.simulate(200, row, "four")
	await _press("기기 사용")
	assert(Account.can_sync() and Save.user.name == "로컬" and mock.responses.is_empty())
	assert(JSON.parse_string(mock.requests.back().body).name == "로컬")
	var other := SIGN_IN.duplicate()
	other.localId = "different"
	mock.simulate(200, other)
	assert(await Account._firebase_sign_in("", true) != "" and Account.deletion.is_empty() and Account.uid == "test")
	assert(JSON.parse_string(mock.requests.back().body).autoCreate == false)
	mock.simulate(200, SIGN_IN)
	assert(await Account._firebase_sign_in("", true) == "")
	Accounts.confirm_delete(get_tree().current_scene)
	await dev.frames(14)
	await _shot("17-delete")
	# 취소와 오류 모두 로컬 저장을 유지한다.
	var modal = get_tree().get_nodes_in_group("ui_modal").back()
	dev.find_button(modal, "취소").pressed.emit()
	await dev.frames(14)
	assert(Account.deletion.is_empty() and Account.is_linked())
	mock.simulate(200, SIGN_IN)
	assert(await Account._firebase_sign_in("", true) == "")
	mock.simulate(503, null)
	assert(await Account.delete_data() != "")
	assert(Account.is_linked() and Save.user.name == "로컬" and not Account.can_sync())
	mock.simulate(200, SIGN_IN)
	assert(await Account._firebase_sign_in("", true) == "")
	mock.simulate(200, {"deleted": true})
	assert(await Account.delete_data() == "")
	assert(not Account.is_linked() and not Save.has_user() and not Guide.accepted())
	assert(mock.requests.back().url == Account.DELETE_URL and JSON.parse_string(mock.requests.back().body) == {"confirm": true})
	Save.create_user("게스트")
	mock.simulate(200, SIGN_IN)
	assert(await Account._firebase_sign_in("", true) == "")
	mock.simulate(200, {"deleted": true})
	assert(await Account.delete_data(true) == "" and Save.user.name == "게스트")
	Account._anon = {"uid": "legacy", "refresh_token": "fake"}
	mock.simulate(200, {"user_id": "legacy", "id_token": "sample"})
	mock.simulate(200, {"deleted": true})
	assert(await Account.delete_data() == "" and not Account.has_legacy())
	assert(mock.responses.is_empty())
	dev.say("account_recovery: PASS")
	dev.finish()
