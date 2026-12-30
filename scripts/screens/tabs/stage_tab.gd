# 스테이지 선택 탭
class_name StageTab
extends VBoxContainer

const WeeklyView = preload("res://scripts/screens/weekly_view.gd")
const StyleView = preload("res://scripts/screens/style_view.gd")
const DIFFICULTY_COLORS := {"쉬움": Color("3ccf5a"), "보통": Color("ffb22e"), "어려움": Color("ff5a5a"), "무한": Color("a66bff"),
	"도전": Color("fd9254"), "극한": Color("ee5984"), "최종": Color("e25252")}
const RANK_SHOW_MAX := 50

var main


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	var header := UI.heading("오늘의 근무지")
	header.add_child(UI.label("별 %d / 24" % Save.total_stars(), 24, UI.GOLD))
	var rank_btn := UI.button("무한 랭킹", UI.GOLD, func(): open_endless_ranking(main if main else self), 24)
	rank_btn.custom_minimum_size = Vector2(190, 70)
	UI.decorate(rank_btn, "cup", 38)
	header.add_child(rank_btn)
	add_child(header)
	var extra := UI.hbox(10)
	var weekly := UI.button("주간 특별 감사", UI.PURPLE, WeeklyView.open.bind(main if main else self), 26)
	UI.decorate(weekly, "mission", 42)
	weekly.custom_minimum_size.y = 70
	weekly.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra.add_child(weekly)
	var styles := UI.button("사무실 꾸미기", UI.CARD_HI, StyleView.open.bind(main if main else self), 26)
	UI.decorate(styles, "office", 42)
	styles.custom_minimum_size.y = 70
	styles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra.add_child(styles)
	add_child(extra)
	var run := EndlessRun.read()
	if not run.is_empty():
		var resume := UI.button("무한 야근 이어하기  (%d라운드)" % (run.wave_index + 1), UI.SUCCESS, _resume_run, 28)
		resume.custom_minimum_size.y = 76
		add_child(resume)
	var list := UI.vbox(14)
	add_child(UI.scroll(list))
	var order := StageDefs.CAMPAIGN.duplicate()
	order.insert(3, StageDefs.ENDLESS_ID)
	for id in order:
		list.add_child(_stage_card(id))
	list.add_child(_mascots())


## 화면 아래에서 통통 튀는 팀별 신입 사원 셋 + 말풍선
func _mascots() -> Control:
	var box := Control.new()
	box.custom_minimum_size.y = 168
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bubble := UI.panel(Color("ffffff"), 24, 12)
	var say := UI.label(["오늘도 칼퇴 가능?", "야근은 싫어요!", "사무기기를 막아라!"].pick_random(), 24, UI.OUTLINE, HORIZONTAL_ALIGNMENT_CENTER)
	say.add_theme_constant_override("outline_size", 0)
	bubble.add_child(say)
	bubble.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bubble.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.add_child(bubble)
	var row := UI.hbox(28)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_top = 60
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	for i in GameData.TEAMS.size():
		var data: Dictionary = GameData.towers["tower_%s1" % GameData.TEAMS[i]]
		var pic := UI.icon_texture(UI.Style.sprite(data), 106)
		var update := func(): pic.texture = UI.Style.sprite(data)
		Save.changed.connect(update)
		pic.tree_exiting.connect(func(): Save.changed.disconnect(update))
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pic)
		# 서로 엇갈려 통통 튄다
		pic.resized.connect(func(): pic.pivot_offset = Vector2(pic.size.x / 2, pic.size.y))
		var tw := pic.create_tween().set_loops()
		tw.tween_interval(i * 0.18)
		tw.tween_property(pic, "scale", Vector2(1.08, 0.9), 0.16)
		tw.tween_property(pic, "scale", Vector2(0.95, 1.06), 0.14)
		tw.tween_property(pic, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK)
		tw.tween_interval(0.9 - i * 0.18)
	return box


func _stage_card(id: int) -> Control:
	var s: Dictionary = StageDefs.STAGES[id]
	var unlocked := Save.is_stage_unlocked(id)
	var n := StageDefs.number(id)
	var cleared: bool = n > 0 and n <= Save.user.max_cleared
	var featured: bool = (n == Save.user.max_cleared + 1) or (n == 0 and Save.user.max_cleared >= StageDefs.CAMPAIGN.size())
	var bg := UI.CARD.lerp(UI.PRIMARY, 0.28) if featured else UI.CARD
	var parts := UI.card_button(bg, _open_stage.bind(id))
	var b: Button = parts[0]
	var v: VBoxContainer = parts[1]
	b.disabled = not unlocked
	var extra := clampf((get_viewport_rect().size.y - 1280) * 0.25, 0, 88)
	if featured:
		v.add_child(UI.office(id - 1, 150 + extra))
	var row := UI.hbox(16)
	v.add_child(row)
	if not featured:
		var thumbnail := UI.office(id - 1, 108 + extra)
		thumbnail.custom_minimum_size.x = 154
		if not unlocked:
			thumbnail.modulate = Color(0.72, 0.78, 0.9)
		row.add_child(thumbnail)
	var desc := UI.vbox(5)
	desc.alignment = BoxContainer.ALIGNMENT_CENTER
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(desc)
	var title := UI.label("%02d   %s" % [n, s.name] if n else s.name, 36 if featured else 31, UI.TEXT if unlocked else UI.MUTED)
	desc.add_child(title)
	var chips := UI.hbox(7)
	desc.add_child(chips)
	chips.add_child(_chip(s.difficulty, DIFFICULTY_COLORS[s.difficulty]))
	chips.add_child(_chip("무한 라운드" if StageDefs.is_endless(id) else "웨이브 %d" % s.waves.size(), UI.PANEL))
	if n:
		chips.add_child(UI.star_rating(Save.stars_for(id), 28.0))
	var detail := "첫 완료 보상  /  골드 %d  /  시간 2" % (300 * n)
	if not unlocked:
		var required: int = StageDefs.CAMPAIGN[n - 2] if n else 3
		detail = "%s 완료 후 개방" % StageDefs.STAGES[required].name
	elif StageDefs.is_endless(id):
		detail = "최고 %d라운드  /  적 100마리 누적 시 종료" % Save.user.round_best
	elif cleared:
		detail = "최고 점수 %d" % Save.user.best_scores.get(str(id), 0)
	desc.add_child(UI.wrap_label(detail, 23, UI.GOLD if unlocked else UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if unlocked:
		var play := UI.panel(UI.SUCCESS if featured else UI.CARD_HI, 32, 14)
		play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		play.add_child(UI.icon_texture(UI.play_icon(), 38))
		row.add_child(play)
	else:
		row.add_child(UI.icon_texture(UI.symbol("lock"), 52))
	_ignore_card_art(b)
	return b


func _ignore_card_art(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_card_art(child)


func _open_stage(id: int) -> void:
	if not Save.is_stage_unlocked(id):
		return
	if StageDefs.is_endless(id):
		var run := EndlessRun.read()
		if not run.is_empty():
			var info := UI.label("%d라운드  /  직원 %d명  /  코인 %d\n새 판을 시작하면 저장된 전투가 사라집니다." % [
					run.wave_index + 1, run.towers.size(), run.coins], 25, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
			UI.modal("무한 야근", info, [
				["취소", UI.CARD_HI],
				["새로 시작", UI.DANGER, _open_new_stage.bind(id)],
				["이어하기", UI.SUCCESS, _resume_run],
			], main)
			return
	_open_new_stage(id)


func _resume_run() -> void:
	var run := EndlessRun.read()
	if run.is_empty():
		UI.toast("저장된 전투를 불러올 수 없습니다.", UI.WARN)
		return
	UI.go("res://scenes/stage.tscn", func(scene):
		scene.stage_id = run.stage_id
		scene.resume_data = run)


func _open_new_stage(id: int) -> void:
	var body := UI.vbox(12)
	body.add_child(UI.office(id - 1, 145))
	if StageDefs.is_endless(id):
		body.add_child(UI.wrap_label("적이 100마리 모이기 전에 처치하세요.", 26, UI.GOLD))
		body.add_child(UI.endless_rest_option())
	else:
		var def: Dictionary = StageDefs.STAGES[id]
		body.add_child(UI.wrap_label("%s  /  웨이브 %d  /  시작 코인 %d" % [def.difficulty, def.waves.size(), int(def.start_coins) + GameData.start_coin_bonus(Save.user)], 26, UI.GOLD))
		if def.has("brief"):
			body.add_child(UI.wrap_label(def.brief, 24, UI.TEXT))
		body.add_child(UI.star_rating(Save.stars_for(id), 42.0))
		body.add_child(UI.wrap_label("별 1개 클리어  /  2개 목숨 5 이상  /  3개 무손실", 23))
		if StageDefs.number(id) > Save.user.max_cleared:
			body.add_child(UI.wrap_label("첫 완료 시 골드 %d와 시간 2를 메일로 지급합니다." % (300 * StageDefs.number(id)), 23))
	body.add_child(Battle.Orders.loadout_button(main if main else self))
	var ctx := {}
	var start := UI.button("바로 시작", UI.PRIMARY, func():
		UI.close_modal(ctx.modal)
		UI.go("res://scenes/stage.tscn", func(scene): scene.stage_id = id), 34)
	start.custom_minimum_size.y = 94
	body.add_child(start)
	var ad := UI.button("광고 보고 시작  /  코인 +%d" % Save.START_COIN_AD_BONUS, UI.PURPLE, func():
		UI.close_modal(ctx.modal)
		_start_with_coin_ad(id), 26)
	UI.decorate(ad, "ad")
	ad.custom_minimum_size.y = 76
	ad.visible = Ads.can_show_rewarded()
	body.add_child(ad)
	var buttons := [["취소", UI.CARD_HI]]
	ctx.modal = UI.modal(StageDefs.STAGES[id].name, body, buttons, main)


## 무한 야근 클라우드 랭킹 모달 (로비·게임오버에서 공통 사용)
static func open_endless_ranking(parent: Node) -> void:
	var list := UI.vbox(10)
	var status := UI.label("랭킹을 불러오는 중입니다...", 26, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	list.add_child(status)
	var my_best: int = int(Save.user.get("round_best", 0)) if Save.has_user() else 0
	var my_score: int = int(Save.user.best_scores.get("4", 0)) if Save.has_user() else 0
	var mine := UI.panel(UI.CARD, 16, 16)
	mine.add_child(UI.label("내 최고 기록\n%d라운드 / 점수 %d" % [my_best, my_score], 26, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(mine)
	UI.modal("무한 야근 랭킹", UI.bind_modal_scroll(UI.scroll(list), 560, 640), [["닫기", UI.CARD_HI]], parent)
	if OS.has_feature("web"):
		status.text = "웹 테스트에서는 순위를 등록하지 않습니다."
		return
	if not Account.can_sync():
		status.text = "설정에서 Google 계정을 연동해 주세요."
		return
	await Account.queue_submit_endless_rank()
	var ranks = await Account.fetch_endless_ranks()
	if not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	if is_instance_valid(status):
		status.queue_free()
	if ranks == null:
		list.add_child(UI.wrap_label(
				"클라우드 랭킹을 불러오지 못했습니다.\n인터넷 연결을 확인하거나, 잠시 후 다시 시도해 주세요.",
				24, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return
	if ranks.is_empty():
		list.add_child(UI.label("아직 등록된 기록이 없습니다.\n무한 야근을 플레이해 보세요!", 26, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 10)
	grid.add_child(UI.label("순위", 24, UI.GOLD))
	grid.add_child(UI.label("닉네임", 24, UI.GOLD))
	grid.add_child(UI.label("라운드", 24, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT))
	var shown := mini(ranks.size(), RANK_SHOW_MAX)
	for i in shown:
		var row: Dictionary = ranks[i]
		var color: Color = UI.SUCCESS if row.get("me", false) else UI.TEXT
		grid.add_child(UI.label(str(i + 1), 24, color))
		var nick := UI.label(str(row.get("name", Save.DEFAULT_NAME)), 24, color)
		nick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nick.clip_text = true
		nick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		grid.add_child(nick)
		var rounds_l := UI.label(str(int(row.get("rounds", 0))), 24, color, HORIZONTAL_ALIGNMENT_RIGHT)
		rounds_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(rounds_l)
	var box := UI.panel(UI.CARD, 16, 16)
	box.add_child(grid)
	list.add_child(box)
	if ranks.size() > RANK_SHOW_MAX:
		list.add_child(UI.label("상위 %d명까지 표시합니다." % RANK_SHOW_MAX, 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))


func _start_with_coin_ad(id: int) -> void:
	if not await Ads.show_rewarded("start_coin"):
		return
	UI.toast("시작 코인 +%d 적용!" % Save.START_COIN_AD_BONUS, UI.GOLD)
	UI.go("res://scenes/stage.tscn", func(scene):
		scene.stage_id = id
		scene.start_coin_ad = true)


func _chip(text: String, color: Color) -> Label:
	var l := UI.label(text, 22, UI.OUTLINE if color.get_luminance() > 0.32 else UI.TEXT)
	var sb := UI.box(color, 14, 0)
	sb.border_color = UI.OUTLINE
	sb.set_border_width_all(2)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	l.add_theme_stylebox_override("normal", sb)
	return l
