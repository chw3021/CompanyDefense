## 타이틀과 설정에서 동일한 연동·복구·삭제 절차를 사용한다.
extends RefCounted

const Guide = preload("res://scripts/screens/service_guide.gd")
const Flow = preload("res://scripts/autoload/onboarding.gd")


static func _actions(parent: Node, title: String, message: String, choices: Array, back := "닫기") -> void:
	var body := UI.vbox(12)
	body.add_child(UI.wrap_label(message, 25, UI.TEXT))
	var ctx := {"used": false}
	for spec in choices:
		var action: Callable = spec[2]
		var b := UI.button(spec[0], spec[1], func():
			if ctx.used:
				return
			ctx.used = true
			UI.close_modal(ctx.modal)
			action.call(), 27)
		b.custom_minimum_size.y = 78
		body.add_child(b)
	ctx.modal = UI.modal(title, body, [[back, UI.CARD_HI]], parent, false)


static func first_day(parent: Node) -> void:
	if Account.is_linked() and not Account.can_sync():
		manage(parent)
	elif Save.has_user() or Account.is_linked():
		Flow.enter()
	else:
		var options := [["게스트로 시작", UI.GOLD, Flow.enter]]
		if not OS.has_feature("web") and not Account.API_KEY.is_empty():
			options.append(["Google 연동 및 복구", UI.PRIMARY, _link.bind(parent)])
		if not Save.Channel.live:
			options.append(["백업 가져오기", UI.CARD, import_backup.bind(parent)])
		_actions(parent, "첫 출근", "게스트 기록은 이 기기에만 남습니다.", options, "돌아가기")


static func manage(parent: Node) -> void:
	var choices := []
	var message := "게스트는 이 기기에만 저장됩니다. 기기나 브라우저를 바꾸기 전에 백업하거나 Google을 연동해 주세요."
	if Account.is_linked():
		message = Account.email + "\n"
		if Account.can_sync():
			message += "진행 상황을 클라우드에 자동 저장합니다."
			if Save.has_user():
				choices.append(["지금 클라우드에 저장", UI.PRIMARY, _upload.bind(parent)])
		else:
			message += "자동 저장이 보류되어 있습니다. 저장본을 확인하거나 연동을 해제하고 기기 기록으로 계속하세요."
		choices.append(["저장본 비교 및 복구", UI.PRIMARY, _link.bind(parent)])
		choices.append(["연동 해제", UI.CARD, _unlink.bind(parent)])
	else:
		if not OS.has_feature("web") and not Account.API_KEY.is_empty():
			choices.append(["Google 연동 및 복구", UI.PRIMARY, _link.bind(parent)])
			choices.append(["다른 기기의 Google 연동 계정 삭제", UI.CARD, request_delete.bind(parent)])
		else:
			message = "이 빌드에서는 이 기기에만 저장됩니다."
		if not Save.Channel.live:
			choices.append(["백업 가져오기", UI.CARD, Guide.require_terms.bind(parent, import_backup.bind(parent))])
	if Save.has_user() or Account.is_linked() or Account.has_legacy():
		choices.append(["계정 및 데이터 삭제", UI.DANGER, request_delete.bind(parent) if Account.is_linked() else confirm_delete.bind(parent)])
	_actions(parent, "계정 관리", message, choices)


static func _unlink(parent: Node) -> void:
	UI.modal("연동 해제", UI.wrap_label("이 기기와 클라우드의 진행 기록은 유지됩니다. 다시 연동하기 전에는 자동 저장과 순위 등록이 중지됩니다.", 26, UI.TEXT), [
		["취소", UI.CARD_HI],
		["해제", UI.DANGER, func():
			Account.unlink()
			UI.go("res://scenes/title.tscn")
			UI.toast("계정 연동을 해제했습니다.")],
	], parent, false)


static func _link(parent: Node) -> void:
	var proceed := reconcile.bind(parent) if Account.is_linked() else _login.bind(parent, false)
	Guide.require_terms(parent, func():
		if Account.is_linked() and Guide.accepted("online"):
			proceed.call()
		else:
			Guide.online(parent, proceed))


static func _login(parent: Node, for_delete: bool) -> void:
	if OS.has_feature("android") or OS.has_feature("ios"):
		var wait := _wait(parent, "Google 계정을 확인하고 있습니다.")
		var result := await Account.start_native_login(for_delete)
		UI.close_modal(wait)
		after_login(parent, result)
		return
	if Account.use_redirect_login():
		if Account.web_client_id.is_empty():
			UI.toast("Google 로그인 설정을 확인해 주세요.", UI.WARN)
			return
		Save.save()
		Account.start_redirect_login(for_delete)
		return
	var v := UI.vbox(14)
	var guide := UI.wrap_label("로그인 코드를 받는 중입니다.", 26, UI.TEXT)
	v.add_child(guide)
	var code := UI.label("", 52, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(code)
	var row := UI.hbox(10)
	v.add_child(row)
	var ctx := {"url": "", "cancel": false}
	for spec in [["브라우저 열기", func(): OS.shell_open(ctx.url)], ["코드 복사", func():
			DisplayServer.clipboard_set(code.text)
			UI.toast("코드를 복사했습니다.")]]:
		var b := UI.button(spec[0], UI.PRIMARY, spec[1], 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 76
		row.add_child(b)
	row.visible = false
	var cancel := func():
		ctx.cancel = true
		Account.cancel_device_login()
	var modal := UI.modal("Google 계정 확인", v, [["취소", UI.CARD_HI, cancel]], parent, false)
	var on_code := func(user_code: String, verification_url: String):
		ctx.url = verification_url
		code.text = user_code
		guide.text = "%s 에서 아래 코드를 입력한 뒤 Google 계정으로 로그인해 주세요." % verification_url
		row.visible = true
	Account.device_code_ready.connect(on_code)
	var error := await Account.start_device_login(for_delete)
	Account.device_code_ready.disconnect(on_code)
	if ctx.cancel:
		return
	UI.close_modal(modal)
	after_login(parent, error)


static func after_login(parent: Node, error: String) -> void:
	if error != "":
		UI.modal("계정 확인", UI.wrap_label(error), [["닫기", UI.CARD_HI]], parent)
	elif not Account.deletion.is_empty():
		confirm_delete(parent)
	else:
		reconcile(parent)


static func _summary(profile: Dictionary) -> String:
	if profile.is_empty():
		return "저장본 없음"
	return "%s    /    클리어 %d곳    /    골드 %d" % [profile.name, profile.get("max_cleared", 0), profile.gold]


static func _wait(parent: Node, message: String) -> Control:
	return UI.modal("", UI.wrap_label(message, 27, UI.TEXT), [], parent, false)


static func reconcile(parent: Node) -> void:
	if not Account.pause_sync():
		UI.toast("저장 중이거나 기기에 기록할 수 없습니다. 다시 시도해 주세요.", UI.WARN)
		return
	var wait := _wait(parent, "클라우드 저장본을 확인하고 있습니다.")
	var cloud = await Account.download()
	UI.close_modal(wait)
	if cloud == null:
		_actions(parent, "저장본 확인 실패", "연결이나 저장 형식을 확인할 수 없어 자동 저장을 보류했습니다. 기기와 클라우드 기록은 그대로 유지됩니다.", [
			["다시 확인", UI.PRIMARY, reconcile.bind(parent)],
			["연동 해제", UI.CARD, _unlink.bind(parent)]])
		return
	if cloud.is_empty() and not Save.has_user():
		_continue()
		return
	var v := UI.vbox(14)
	v.add_child(UI.wrap_label(Account.email, 24))
	for source in ["이 기기", "클라우드"]:
		var local: bool = source == "이 기기"
		var profile: Dictionary = Save.user if local else cloud.get("user", {})
		var panel := UI.panel(UI.CARD)
		var column := UI.vbox(8)
		panel.add_child(column)
		column.add_child(UI.label(source, 28, UI.GOLD))
		column.add_child(UI.wrap_label(_summary(profile), 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		if not local and not profile.is_empty():
			column.add_child(UI.label(Time.get_datetime_string_from_unix_time(cloud.updated, true) + " UTC", 21, UI.MUTED))
		v.add_child(panel)
	v.add_child(UI.wrap_label("선택한 기록으로 반대쪽을 덮어씁니다. 클라우드를 선택하면 현재 기기의 무한 야근 이어하기도 지워집니다. 보류 중에는 자동 저장이 중지됩니다.", 24, UI.WARN))
	var choices := [["보류", UI.CARD_HI]]
	if Save.has_user():
		choices.append(["기기 사용", UI.PRIMARY, _choose_local.bind(parent, Save.user.name)])
	if not cloud.is_empty():
		choices.append(["클라우드 사용", UI.SUCCESS, _choose_cloud.bind(cloud.user)])
	UI.modal("저장본 선택", v, choices, parent, false)


static func _continue() -> void:
	if Account.resume_sync():
		Flow.enter()
	else:
		UI.toast("연동 상태를 저장하지 못했습니다. 계정 관리에서 다시 시도해 주세요.", UI.WARN, 3.0)


static func _choose_cloud(profile: Dictionary) -> void:
	if not Save.replace_user(profile):
		UI.toast("기기에 저장하지 못했습니다. 저장 공간을 확인해 주세요.", UI.WARN, 3.0)
		return
	EndlessRun.clear()
	_continue()


static func _choose_local(parent: Node, nick: String) -> void:
	var wait := _wait(parent, "닉네임을 확인하고 있습니다.")
	var error := await Account.claim_name(nick, "", true)
	UI.close_modal(wait)
	if error != "":
		var v := UI.vbox(10)
		v.add_child(UI.wrap_label(error, 24, UI.WARN))
		v.add_child(UI.wrap_label("다른 닉네임으로 다시 시도하거나 저장본 선택을 보류하세요.", 24))
		var edit := LineEdit.new()
		edit.max_length = Save.NICKNAME_MAX
		edit.placeholder_text = Save.DEFAULT_NAME
		edit.custom_minimum_size.y = 76
		v.add_child(edit)
		UI.modal("닉네임 확인", v, [["보류", UI.CARD_HI], ["다시 시도", UI.PRIMARY, func():
			var typed := edit.text.strip_edges()
			_choose_local(parent, Save.DEFAULT_NAME if typed.is_empty() else typed)]], parent, false)
		return
	Save.set_user_name(nick)
	if not Account.resume_sync():
		UI.toast("계정 관리에서 다시 시도해 주세요.", UI.WARN)
		return
	if await _upload(parent):
		Flow.enter()


static func _upload(parent: Node) -> bool:
	var wait := _wait(parent, "클라우드에 저장하고 있습니다.")
	var ok := await Account.upload()
	UI.close_modal(wait)
	if not ok:
		Account.pause_sync()
		UI.modal("저장 보류", UI.wrap_label("클라우드 저장을 확인하지 못했습니다. 계정 관리에서 저장본을 다시 확인해 주세요."), [["닫기", UI.CARD_HI]], parent)
	else:
		UI.toast("클라우드에 저장했습니다.", UI.SUCCESS)
	return ok


static func import_backup(parent: Node) -> void:
	if Save.Channel.live:
		return
	if Account.is_linked():
		UI.modal("백업 가져오기", UI.wrap_label("클라우드 기록을 보호하려면 계정 관리에서 연동을 먼저 해제하세요."), [["닫기", UI.CARD_HI]], parent)
		return
	var v := UI.vbox(12)
	v.add_child(UI.wrap_label("내보낸 세이브 JSON을 붙여 넣으세요. 복구하면 이 기기의 기존 진행 기록과 무한 야근 이어하기가 사라집니다.", 24))
	var edit := TextEdit.new()
	edit.custom_minimum_size = UI.modal_scroll_size(520, 250)
	edit.placeholder_text = "여기에 JSON 붙여넣기"
	v.add_child(edit)
	UI.modal("백업 가져오기", v, [["취소", UI.CARD_HI], ["기록 확인", UI.PRIMARY, func():
		var profile := Save.parse_user_json(edit.text)
		if profile.is_empty():
			UI.toast("유효한 게임 저장본을 붙여 넣어 주세요.", UI.WARN, 2.0)
			return
		UI.modal("이 기록으로 복구할까요?", UI.wrap_label(_summary(profile), 26, UI.TEXT), [
			["취소", UI.CARD_HI], ["복구", UI.DANGER, func():
				if not Save.replace_user(profile):
					UI.toast("기기에 저장하지 못했습니다. 저장 공간을 확인해 주세요.", UI.WARN, 3.0)
					return
				EndlessRun.clear()
				Flow.enter()]], parent, false)]], parent)


static func request_delete(parent: Node) -> void:
	var detail := "연동했던 Google 계정으로 로그인해 본인 확인을 진행합니다. 다음 화면에서 삭제할 계정과 범위를 확인해 주세요."
	if not Account.is_linked():
		detail += "\n이 기기의 게스트 기록은 유지됩니다."
	UI.modal("계정 삭제 요청", UI.wrap_label(detail, 25, UI.TEXT), [
		["취소", UI.CARD_HI], ["본인 확인", UI.PRIMARY, _login.bind(parent, true)]], parent, false)


static func confirm_delete(parent: Node) -> void:
	var google := not Account.deletion.is_empty()
	var remote_only := google and not Account.is_linked()
	var detail := ""
	if google:
		detail = "%s\n컴퍼니 디펜스 계정과 클라우드 저장본, 닉네임, 모든 순위가 삭제됩니다. Google 계정 자체는 유지됩니다.\n" % Account.deletion.email
	if not remote_only:
		detail += "이 기기의 진행도와 설정을 삭제합니다.\n"
		if Account.has_legacy():
			detail += "구버전의 익명 계정과 등록 닉네임, 순위도 삭제합니다.\n"
	detail += "삭제된 기록은 복구할 수 없습니다."
	var v := UI.vbox(16)
	v.add_child(UI.wrap_label(detail, 26, UI.TEXT))
	var edit := LineEdit.new()
	edit.placeholder_text = "확인하려면 ‘삭제’ 입력"
	edit.custom_minimum_size.y = 82
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(edit)
	var remove := UI.button("영구 삭제", UI.DANGER, Callable(), 29)
	remove.disabled = true
	remove.custom_minimum_size.y = 82
	v.add_child(remove)
	edit.text_changed.connect(func(t): remove.disabled = t.strip_edges() != "삭제")
	var modal := UI.modal("계정 및 데이터 삭제", v, [["취소", UI.CARD_HI, func(): Account.deletion.clear()]], parent, false)
	remove.pressed.connect(func():
		if remove.disabled or edit.text.strip_edges() != "삭제":
			return
		remove.disabled = true
		UI.close_modal(modal)
		var wait := _wait(parent, "삭제 요청을 처리하고 있습니다.")
		var error := await Account.delete_data(remote_only)
		UI.close_modal(wait)
		if error != "":
			UI.modal("삭제 확인 필요", UI.wrap_label(error), [["닫기", UI.CARD_HI], ["고객지원", UI.PRIMARY, Guide.resources.bind(parent)]], parent)
			return
		UI.go("res://scenes/title.tscn")
		UI.toast("삭제를 완료했습니다.", UI.SUCCESS, 2.5))
