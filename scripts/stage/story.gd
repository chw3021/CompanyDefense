## 출근 전 사내 방송과 퇴근 기록. 근무지별 이야기와 실전 안내는 계정 단위로 기록한다.
extends RefCounted

const Flow = preload("res://scripts/autoload/onboarding.gd")
const EPISODES := {
	1: {
		"notice": "신입 사원 여러분, 입사를 환영합니다. 해고 통지서는 프린터 옆에서 수령하세요.",
		"team": "hr", "reply": "어제 부순 프린터가 벌써 새것으로 바뀌었어요. 이번엔 예비 부품까지 치워 두죠.",
		"end": "프린터가 멈췄습니다. 수습 기간이 하루 늘었네요.",
		"tip": "통로가 꺾이는 곳에 직원을 배치하세요. 보스가 출구를 통과하면 남은 목숨과 관계없이 전투가 끝납니다.",
	},
	2: {
		"notice": "이번 분기 영업 목표를 수정합니다. 매출은 두 배로, 영업 사원은 절반으로.",
		"team": "sl", "reply": "제 실적이 부족하다고요? 저 복합기부터 반품 처리하겠습니다.",
		"end": "반품 승인됐습니다. 거래처에서도 기계가 직접 전화를 받더군요.",
		"tip": "복합기와 철벽 상무님은 물리 방어력이 높습니다. 마법 공격이 강한 개발팀 직원을 확보하세요.",
	},
	3: {
		"notice": "보관 기한이 지난 인사 기록을 삭제합니다. 재직 중인 직원도 포함됩니다.",
		"team": "hr", "reply": "기록이 사라지면 밀린 야근 수당도 사라져요. 원본은 제가 챙길게요.",
		"end": "기록은 복구했어요. 삭제 명령에 찍힌 결재 도장, 이사회 겁니다.",
		"tip": "5웨이브 방화벽 이사님은 물리 공격에 약합니다. 마지막 웨이브에선 인사팀의 공격 속도가 떨어집니다.",
	},
	4: {
		"notice": "백업 서버가 업무를 복구했습니다. 퇴근 신청도 복구 전에 처리된 것으로 확인되어 취소합니다.",
		"team": "dv", "reply": "전원을 뽑아도 다른 층에서 켜져요. 회의실로 모이세요.",
		"end": "서버가 또 켜졌습니다. 다음 교대조에 인수인계할게요.",
		"tip": "적 100마리가 쌓이면 종료됩니다. 5라운드마다 중앙 회의실에 보스가 나타나면 일반 적 공격이 제한됩니다. 정비 중 보스 사거리를 확인하세요.",
	},
	5: {
		"notice": "부서 간 연락을 차단합니다. 문의는 상대 부서의 승인을 받아 접수하세요.",
		"team": "sl", "reply": "인사팀과 개발팀을 복도에서 만났어요. 고용 유지 프로젝트 회의는 여기서 하죠.",
		"end": "세 부서가 처음으로 한 번에 결재를 받았습니다. 서버실 출입증이 나왔어요.",
	},
	6: {
		"notice": "관리자 권한이 변경되었습니다. 현재 유효한 관리자 수는 1대입니다.",
		"team": "dv", "reply": "서버가 사장님 자리까지 차지했네요. 해고 명단을 내려받는 동안 입구를 막아 주세요.",
		"end": "해고 명단에 책상 번호가 붙어 있어요. 철거 작업이 벌써 시작됐습니다.",
	},
	7: {
		"notice": "사무 공간을 최적화했습니다. 남은 책상은 14개입니다. 나머지 직원은 서서 퇴직해 주세요.",
		"team": "hr", "reply": "책상이 사라져도 근로계약서는 남습니다. 승진 심사를 앞당기죠.",
		"end": "책상은 지켰는데 옆 건물에서 기계들이 넘어와요. 오늘 회사가 팔렸대요.",
	},
	8: {
		"notice": "합병이 완료되었습니다. 양사의 중복 인력을 조사한 결과, 두 회사 모두 직원이 존재합니다.",
		"team": "sl", "reply": "이쪽 출구는 제가 맡죠. 건너편 동료들도 방금 같은 통지서를 받았답니다.",
		"end": "양사 직원 전원이 임시 주주총회에 참석합니다. 안건은 딱 하나예요.",
	},
	9: {
		"notice": "이사회 최종 안건을 상정합니다. 전 직원 해고에 찬성하는 기기는 전원을 켜 주세요.",
		"team": "dv", "reply": "반대표를 누를 버튼이 없군요. 회의실 차단기는 찾았습니다.",
		"end": "불이 꺼지자 의장이 처음으로 물었습니다. “내일 문은 누가 열지?”\n월요일 아침, 우리 사원증에 다시 초록불이 들어왔습니다.",
	},
}

const LESSONS := {
	"level": ["직원 레벨 업", "로비의 직원 탭에서 골드로 직원을 강화하세요. 다음 전투에도 레벨이 유지됩니다."],
	"equipment": ["사무용품", "구매한 비품은 자동 적용됩니다. 강화 버튼을 길게 눌러 연속으로 강화할 수 있어요."],
	"relic": ["보스 유물", "이번 전투가 끝나기 전에 빈 책상을 마련하고 유물 버튼으로 특수 직원을 고용하세요."],
	"cooperation": ["협업 발동", "협업 버튼에서 조합과 효과를 확인하세요. 자리나 직원이 바뀌면 효과도 달라집니다."],
	"mythic": ["신화 각성", "전설 직원의 각성 조건을 갖추면 신화표가 빛납니다. 소모될 직원과 각성 결과를 확인하세요."],
	"policy": ["사내 정책", "10라운드마다 한 가지 정책을 고릅니다. 선택을 미뤘다면 정책 버튼으로 다시 열 수 있어요."],
	"weekly": ["주간 특별 감사", "매주 월요일에 근무지가 바뀝니다. 같은 성장 조건으로 도전하며 완료한 웨이브가 많을수록 순위가 높습니다."],
}


static func first(key: String, save_now := true) -> bool:
	if not Flow.is_new_hire():
		return false
	var seen = Save.user.get("story_seen", {})
	if not seen is Dictionary:
		seen = {}
	if seen.has(key):
		return false
	seen[key] = true
	Save.user.story_seen = seen
	if save_now:
		Save.save()
	return true


static func teach(key: String, save_now := true) -> PanelContainer:
	if not first(key, save_now):
		return null
	return UI.toast("%s\n%s" % LESSONS[key], UI.GOLD, 4.0)


static func _quote(id: int, ending: bool) -> PanelContainer:
	var entry: Dictionary = EPISODES[id]
	var box := UI.panel(UI.CARD, 16, 14)
	var row := UI.hbox(14)
	box.add_child(row)
	var portrait := UI.icon_texture(UI.Style.sprite(GameData.towers["tower_%s1" % entry.team]), 100)
	portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(portrait)
	var speech := UI.vbox(5)
	speech.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speech.alignment = BoxContainer.ALIGNMENT_CENTER
	speech.add_child(UI.label("%s팀  /  %s" % [GameData.team_name(entry.team), "퇴근 기록" if ending else "사내 메신저"], 23, UI.GOLD))
	speech.add_child(UI.wrap_label(entry.end if ending else entry.reply, 25, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(speech)
	return box


static func _episode(parent: Node, id: int, ending: bool, replay: bool) -> Control:
	var stage: Dictionary = StageDefs.STAGES[id]
	var entry: Dictionary = EPISODES[id]
	var body := UI.vbox(16)
	body.add_child(UI.office(id - 1, 185))
	if not ending:
		body.add_child(UI.label("중앙 AI  /  전사 공지", 24, UI.DANGER))
		body.add_child(UI.wrap_label(entry.notice, 29, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	body.add_child(_quote(id, ending))
	if not ending:
		var help := UI.vbox(6)
		help.add_child(UI.label("대응 요령", 24, UI.SUCCESS))
		help.add_child(UI.wrap_label(entry.get("tip", stage.get("brief", "")), 24, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		body.add_child(help)
		if not replay:
			help.hide()
			var choices := UI.hbox(10)
			body.add_child(choices)
			var modal := UI.modal(stage.name, body, [], parent)
			var skip := UI.button("건너뛰기", UI.CARD_HI, UI.close_modal.bind(modal), 28)
			var next := UI.button("대응 요령", UI.GOLD, Callable(), 28)
			for button in [skip, next]:
				button.custom_minimum_size = Vector2(0, 76)
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				choices.add_child(button)
			next.pressed.connect(func():
				if help.visible:
					UI.close_modal(modal)
				else:
					help.show()
					skip.hide()
					next.text = "배치 준비")
			return modal
	if ending and id == 1:
		body.add_child(UI.wrap_label(LESSONS.level[1], 24))
	return UI.modal(stage.name, body, [["닫기", UI.PRIMARY]], parent)


static func enter(parent: Node, id: int) -> Control:
	if first("enter_%d" % id):
		return _episode(parent, id, false, false)
	return null


## 전투 결과에 포함해 통계나 다음 단계로 바로 이동할 수 있다.
static func append_result(body: VBoxContainer, id: int, first_clear: bool) -> void:
	if id == StageDefs.ENDLESS_ID:
		if not first("overtime_end"):
			return
	elif not first_clear or not Flow.is_new_hire():
		return
	body.add_child(_quote(id, true))
	if id == 1:
		body.add_child(UI.wrap_label(LESSONS.level[1], 24))


static func open_archive(parent: Node) -> void:
	var body := UI.vbox(14)
	var chapters := UI.vbox(10)
	var tips := UI.vbox(14)
	tips.hide()
	var scroll := UI.bind_modal_scroll(UI.scroll(body), 560, 868)
	var tabs := UI.choices(["근무지 이야기", "실전 교육"], 0, func(index: int):
		chapters.visible = index == 0
		tips.visible = index == 1
		scroll.scroll_vertical = 0)
	body.add_child(tabs)
	body.add_child(chapters)
	body.add_child(tips)
	chapters.add_child(UI.wrap_label("근무지를 완료하면 퇴근 기록이 열립니다.", 23))
	for id in StageDefs.CAMPAIGN + [StageDefs.ENDLESS_ID]:
		var row := UI.hbox(8)
		var title := UI.label(StageDefs.STAGES[id].name, 25)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(title)
		var cleared := Save.stars_for(id) > 0
		if id == StageDefs.ENDLESS_ID:
			cleared = Save.user.best_scores.has(str(id))
		for ending in [false, true]:
			var btn := UI.button("퇴근 기록" if ending else "사내 방송", UI.CARD_HI if ending else UI.PRIMARY,
					_episode.bind(parent, id, ending, true), 23)
			btn.custom_minimum_size = Vector2(138, 70)
			btn.disabled = not cleared if ending else not Save.is_stage_unlocked(id)
			row.add_child(btn)
		chapters.add_child(row)
	for tip in [["무한 야근", EPISODES[StageDefs.ENDLESS_ID].tip]] + LESSONS.values():
		var card := UI.panel(UI.CARD, 14, 14)
		var lines := UI.vbox(6)
		lines.add_child(UI.label(tip[0], 26, UI.GOLD))
		lines.add_child(UI.wrap_label(tip[1], 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		card.add_child(lines)
		tips.add_child(card)
	UI.modal("사내 기록실", scroll, [["닫기", UI.CARD_HI]], parent)
