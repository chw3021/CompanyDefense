## 같은 버전의 정책 원문을 앱과 공식 홈페이지에서 사용한다.
extends RefCounted

const HOME := "https://chw3021.github.io/CompanyDefense/site/"
const TITLES := {"terms": "이용약관", "privacy": "개인정보처리방침", "operations": "운영정책", "delete": "계정 삭제 안내"}
static var _docs := {}


static func version() -> String:
	if _docs.is_empty():
		var content = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/policies.json"))
		if content is Dictionary:
			_docs = content
	return str(_docs.get("version", ""))


static func accepted(key := "terms") -> bool:
	return version() != "" and Save.settings.get_value("service", key, "") == version()


static func _remember(key: String) -> bool:
	if version().is_empty():
		return false
	Save.settings.set_value("service", key, version())
	Save.settings.set_value("service", key + "_at", int(Time.get_unix_time_from_system()))
	if Save.settings.save(Save.SETTINGS_PATH) != OK:
		Save.settings.erase_section_key("service", key)
		UI.toast("이용 기록을 저장하지 못했습니다. 저장 공간을 확인해 주세요.", UI.WARN)
		return false
	return true


static func document(parent: Node, key: String) -> void:
	var v := UI.vbox(14)
	v.add_child(UI.label("Team Ace    /    v%s" % version(), 22, UI.GOLD))
	for section in _docs.get(key, []):
		v.add_child(UI.wrap_label(section.title, 27, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		v.add_child(UI.wrap_label(section.body, 23, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		v.add_child(HSeparator.new())
	if _docs.is_empty():
		v.add_child(UI.wrap_label("문서를 불러오지 못했습니다. 홈페이지에서 확인해 주세요."))
	UI.modal(TITLES[key], UI.bind_modal_scroll(UI.scroll(v), 550, 750), [["닫기", UI.CARD_HI]], parent)


static func resources(parent: Node) -> void:
	var current := version()
	var email: String = _docs.get("email", "")
	var body := UI.vbox(12)
	body.add_child(UI.wrap_label("Team Ace  /  %s\n%s" % [_docs.get("operator", ""), email], 24))
	for key in TITLES:
		body.add_child(UI.button(TITLES[key], UI.CARD, document.bind(parent, key), 26))
	if accepted():
		var date := Time.get_date_string_from_unix_time(int(Save.settings.get_value("service", "terms_at", 0)))
		body.add_child(UI.wrap_label("이용약관 v%s 동의  ·  %s (UTC)" % [current, date], 21))
	if accepted("online"):
		var date := Time.get_date_string_from_unix_time(int(Save.settings.get_value("service", "online_at", 0)))
		body.add_child(UI.wrap_label("온라인 기능 v%s 동의  ·  %s (UTC)" % [current, date], 21))
	body.add_child(UI.button("공식 홈페이지", UI.PRIMARY, func(): OS.shell_open(HOME), 26))
	if not email.is_empty():
		body.add_child(UI.button("이메일 문의", UI.PRIMARY, func(): OS.shell_open("mailto:" + email), 26))
	UI.modal("이용 안내 및 고객지원", body, [["닫기", UI.CARD_HI]], parent)


static func require_terms(parent: Node, proceed: Callable) -> void:
	if accepted():
		proceed.call()
		return
	var body := UI.vbox(14)
	body.add_child(UI.wrap_label("컴퍼니 디펜스는 만 14세 이상을 대상으로 합니다.\n약관과 개인정보 처리 내용을 확인해 주세요.", 24, UI.TEXT))
	for key in ["terms", "privacy"]:
		body.add_child(UI.button(TITLES[key] + " 보기", UI.CARD, document.bind(parent, key), 26))
	var age := CheckBox.new()
	age.text = "만 14세 이상입니다."
	var terms := CheckBox.new()
	terms.text = "이용약관 v%s에 동의합니다." % version()
	var next := UI.button("확인하고 계속", UI.GOLD)
	for item in [age, terms]:
		item.custom_minimum_size.y = 70
		item.add_theme_font_size_override("font_size", 26)
		body.add_child(item)
		item.toggled.connect(func(_on): next.disabled = not (age.button_pressed and terms.button_pressed))
	next.disabled = true
	next.custom_minimum_size.y = 82
	body.add_child(next)
	var modal := UI.modal("서비스 이용 안내", body, [["돌아가기", UI.CARD_HI]], parent, false)
	next.pressed.connect(func():
		if not next.disabled and _remember("terms"):
			next.disabled = true
			UI.close_modal(modal)
			proceed.call())


static func online(parent: Node, proceed: Callable) -> void:
	var v := UI.vbox(14)
	v.add_child(UI.wrap_label("Google 연동은 선택 사항입니다. 거절해도 이 기기에서 플레이할 수 있습니다.", 25, UI.TEXT))
	v.add_child(UI.wrap_label("계정 확인과 저장 복구를 위해 이메일, 이름, 프로필 사진, 식별자, 인증 정보와 저장본을 처리합니다. 닉네임과 점수는 순위에 공개됩니다.", 23, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(UI.wrap_label("연동·저장·순위 이용 시 Google LLC의 Firebase로 전송됩니다. 미국 서버에 계정 삭제 시까지 보관하며 인증 기록의 보관 기간은 방침에서 확인하세요. 연동하지 않으면 온라인 기능은 사용할 수 없습니다.", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(UI.button("개인정보처리방침 보기", UI.CARD, document.bind(parent, "privacy"), 25))
	UI.modal("온라인 기능 이용 안내", v, [
		["취소", UI.CARD_HI],
		["동의하고 연동", UI.PRIMARY, func():
			if _remember("online"):
				proceed.call()],
	], parent, false)
