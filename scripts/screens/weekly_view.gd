## 모든 계정에 열려 있는 주간 특별 감사와 주차별 순위.
extends RefCounted

const Weekly = preload("res://scripts/stage/weekly_audit.gd")


static func open(parent: Node) -> void:
	var week := Weekly.index()
	var id := Weekly.stage(week)
	var stage: Dictionary = StageDefs.STAGES[id]
	var v := UI.vbox(12)
	v.add_child(UI.office(id - 1, 126))
	v.add_child(UI.wrap_label("%s    /    %s" % [Weekly.period(week), stage.name], 29, UI.GOLD))
	v.add_child(UI.wrap_label(stage.brief, 23, UI.TEXT))
	var card := UI.panel(UI.CARD, 16, 14)
	var info := UI.vbox(8)
	card.add_child(info)
	info.add_child(UI.wrap_label("이번 주 공통 조건   /   %d웨이브" % stage.waves.size(), 25, UI.SUCCESS))
	info.add_child(UI.wrap_label("직원 Lv.%d   취미 Lv.%d   사무용품 Lv.%d\n시작 코인 %d   /   시드 %d" % [
		Weekly.LEVEL, Weekly.HOBBY, Weekly.EQUIPMENT, Weekly.COINS, Weekly.run_seed(week)], 24, UI.TEXT))
	info.add_child(UI.wrap_label("광고, 법인카드, 선호 배치 제외  /  신화 임시 해금\n일반 진행도, 미션, 인사기록부에는 반영되지 않습니다.", 21))
	v.add_child(card)
	var row: Dictionary = Save.user.audit if Weekly.best(week) else {}
	var best := Weekly.best(week)
	v.add_child(UI.wrap_label("내 최고 점수  %s" % str(best) if best else "이번 주 첫 기록에 도전하세요.", 25, UI.GOLD))
	v.add_child(UI.wrap_label("3웨이브 완료  %s     /     클리어  %s" % [
		"지급 완료" if int(row.get("waves", 0)) >= 3 else "골드 %d" % Weekly.TRIAL_REWARD,
		"지급 완료" if row.get("won", false) else "골드 %d" % Weekly.CLEAR_REWARD], 22, UI.TEXT))
	v.add_child(UI.wrap_label("각 보상은 매주 한 번 메일로 지급됩니다.\n월요일 0시(한국 시간) 이전에 전투를 마쳐야 기록됩니다.", 21))
	v.add_child(Battle.Orders.loadout_button(parent))
	var ctx := {}
	var start := UI.button("감사 시작", UI.PRIMARY, Callable(), 30)
	start.custom_minimum_size.y = 80
	start.pressed.connect(func():
		if start.disabled:
			return
		start.disabled = true
		UI.close_modal(ctx.modal)
		if week != Weekly.index():
			open(parent)
			return
		UI.go("res://scenes/stage.tscn", func(s):
			s.stage_id = id
			s.audit_week = week))
	v.add_child(start)
	var rank := UI.button("주간 랭킹", UI.GOLD, open_ranking.bind(parent, week), 24)
	rank.custom_minimum_size.y = 68
	UI.decorate(rank, "cup", 38)
	v.add_child(rank)
	ctx.modal = UI.modal("주간 특별 감사", v, [["닫기", UI.CARD_HI]], parent)


static func open_ranking(parent: Node, week: int) -> void:
	var list := UI.vbox(10)
	list.add_child(UI.wrap_label("%s    /    내 최고 점수 %d" % [Weekly.period(week), Weekly.best(week)], 26, UI.GOLD))
	list.add_child(UI.wrap_label("완료 웨이브가 많을수록 유리합니다. 클리어하면 남은 목숨과 방어 속도, 패배하면 처치 수를 반영합니다.", 22))
	var status := UI.wrap_label("순위를 불러오는 중입니다.", 23, UI.TEXT)
	list.add_child(status)
	UI.modal("주간 랭킹", UI.bind_modal_scroll(UI.scroll(list), 560, 760), [["닫기", UI.CARD_HI]], parent)
	if week != Weekly.index():
		status.text = "감사 기간이 끝났습니다. 이번 주 도전을 확인하세요."
		return
	if OS.has_feature("web"):
		status.text = "웹 테스트에서는 순위를 등록하지 않습니다."
		return
	if not Account.can_sync():
		status.text = "온라인 순위는 설정에서 Google 계정을 연동한 뒤 이용할 수 있습니다."
		return
	var sent := await Account.submit_weekly_rank(week)
	var ranks = await Account.fetch_weekly_ranks(week)
	if not is_instance_valid(status) or not status.is_inside_tree():
		return
	if ranks == null:
		status.text = "주간 랭킹에 연결할 수 없습니다. 내 기록은 기기에 보관됩니다."
		return
	status.text = "아직 등록된 기록이 없습니다." if ranks.is_empty() else "상위 50명    /    동점은 공동 순위"
	if Weekly.best(week) and not sent:
		status.text += "\n내 기록 전송을 확인하지 못했습니다."
	for entry in ranks:
		var card := UI.panel(UI.CARD, 14, 12)
		var row := UI.hbox(12)
		var color := UI.SUCCESS if entry.me else UI.TEXT
		row.add_child(UI.label("%d위" % entry.rank, 24, UI.GOLD))
		var nick := UI.label(entry.name, 24, color)
		nick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nick.clip_text = true
		row.add_child(nick)
		row.add_child(UI.label("%d점" % entry.score, 25, color))
		card.add_child(row)
		list.add_child(card)
