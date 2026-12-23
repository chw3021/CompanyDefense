# 상점 탭: 상품 그리드(이미지) + 일반/프리미엄 패스 트리
extends VBoxContainer

const SeasonPass = preload("res://scripts/autoload/season_pass.gd")

const ACCENTS := {
	"gold": Color("ffc940"),
	"purple": Color("9b6cff"),
	"blue": Color("4c8dff"),
	"danger": Color("e5534b"),
	"success": Color("2fbf71"),
}

var main
var _mode := "shop"  # shop | pass
var _body: VBoxContainer
var _shop_tab: Button
var _pass_tab: Button
var _hint: Label
var _shop_buy_btns: Array = []  # {btn, item} — 쿨/잔액 갱신용


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	add_child(UI.heading("사내 상점", "법인카드 전용"))
	_hint = UI.label("", 22, UI.MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_hint)
	var tabs := UI.hbox(10)
	_shop_tab = UI.button("상품", UI.PRIMARY, func(): _switch("shop"), 26)
	_pass_tab = UI.button("시즌 패스", UI.CARD_HI, func(): _switch("pass"), 26)
	for b in [_shop_tab, _pass_tab]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 68
		tabs.add_child(b)
	add_child(tabs)
	_body = UI.vbox(12)
	add_child(UI.scroll(_body))
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_tick_shop_buttons)
	add_child(tick)
	if not Save.changed.is_connected(_on_save_changed):
		Save.changed.connect(_on_save_changed)
	_switch("shop")


func _exit_tree() -> void:
	if Save.changed.is_connected(_on_save_changed):
		Save.changed.disconnect(_on_save_changed)


func _on_save_changed() -> void:
	_tick_shop_buttons()


func _switch(mode: String) -> void:
	_mode = mode
	UI.recolor(_shop_tab, UI.PRIMARY if mode == "shop" else UI.CARD_HI)
	UI.recolor(_pass_tab, UI.PRIMARY if mode == "pass" else UI.CARD_HI)
	_rebuild()


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	if _mode == "shop":
		_hint.text = "법인카드로 필요한 물품을 교환하세요."
		_fill_shop()
	else:
		var p := Save.pass_data()
		var lv := SeasonPass.level_from_xp(int(p.xp))
		_hint.text = "%s / Lv.%d / 받을 보상 %d개" % [
			SeasonPass.SEASON_NAME, lv, SeasonPass.claimable_count(Save.user)]
		_fill_pass()
	if main:
		main.refresh_top_bar()


func _accent(item: Dictionary) -> Color:
	return ACCENTS.get(str(item.get("accent", "blue")), UI.PRIMARY)


func _fill_shop() -> void:
	_shop_buy_btns.clear()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item: Dictionary in Save.SHOP_ITEMS:
		grid.add_child(_shop_card(item))
	_body.add_child(grid)


## 보유/잔액/광고 쿨에 따라 구매 가능 여부
func _shop_avail(item: Dictionary) -> Dictionary:
	if item.get("unlock_pass", false) and Save.pass_data().premium:
		return {"ok": false, "owned": true, "label": "보유 중"}
	if item.get("no_ads", false) and Save.ads_removed():
		return {"ok": false, "owned": true, "label": "보유 중"}
	if item.get("ad", false):
		if Save.corp_ad_left() <= 0:
			return {"ok": false, "owned": false, "label": "오늘 한도"}
		var cool := Save.ad_cooldown_left()
		if cool > 0:
			return {"ok": false, "owned": false, "label": "대기 %s" % Save.format_cooldown(cool)}
		return {"ok": true, "owned": false, "label": "광고 보기"}
	var cost := int(item.get("cost_corp", 0))
	if cost > 0 and Save.corp_card() < cost:
		return {"ok": false, "owned": false, "label": "%d장 부족" % (cost - Save.corp_card())}
	if item.get("unlock_pass", false):
		return {"ok": true, "owned": false, "label": "%d장으로 해금" % cost}
	return {"ok": true, "owned": false, "label": "%d장으로 교환" % cost}


func _shop_card(item: Dictionary) -> Control:
	var avail: Dictionary = _shop_avail(item)
	var locked: bool = bool(avail.owned)
	var can: bool = bool(avail.ok)
	var accent := _accent(item)
	var bg := UI.CARD.lerp(accent, 0.16)
	if locked or not can:
		bg = UI.PANEL
	var card := UI.panel(bg, 16, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 280)
	card.clip_contents = true
	var root := UI.vbox(0)
	card.add_child(root)

	var stripe := ColorRect.new()
	stripe.custom_minimum_size = Vector2(0, 8)
	stripe.color = accent if can and not locked else UI.LINE
	root.add_child(stripe)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(pad)
	var v := UI.vbox(8)
	pad.add_child(v)

	var frame := UI.panel(Color(0, 0, 0, 0.28), 18, 10)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var icons := {"gold_s": "coin", "gold_m": "gift", "gold_l": "safe", "corp_ad": "corp", "time_pack": "clock", "pass_prem": "cup", "no_banner": "ad"}
	frame.add_child(UI.icon_texture(UI.symbol(icons[item.id]), 84))
	v.add_child(frame)

	var title := UI.label(item.name, 24, UI.TEXT if can else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(title)
	var desc := UI.label("프리미엄 보상 및 즉시 보너스" if item.get("unlock_pass", false) else item.desc, 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(desc)

	if item.get("ad", false):
		v.add_child(UI.label("오늘 %d회 남음" % Save.corp_ad_left(), 21, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	elif not can and not locked:
		v.add_child(UI.label("법인카드 %d장" % item.cost_corp, 21, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var btn_color := UI.CARD_HI if locked or not can else (UI.PURPLE if item.get("unlock_pass", false) or item.get("ad", false) else UI.SUCCESS)
	var b := UI.button(str(avail.label), btn_color, func(): _buy(item), 22)
	b.disabled = locked or not can
	UI.decorate(b, "ad" if item.get("ad", false) else "corp", 35)
	b.custom_minimum_size.y = 74
	v.add_child(b)
	_shop_buy_btns.append({"btn": b, "item": item})
	return card


func _tick_shop_buttons() -> void:
	if _mode != "shop":
		return
	for row in _shop_buy_btns:
		if not is_instance_valid(row.btn):
			continue
		var avail: Dictionary = _shop_avail(row.item)
		var locked: bool = bool(avail.owned)
		var can: bool = bool(avail.ok)
		if row.btn.text == str(avail.label) and row.btn.disabled == (locked or not can):
			continue
		row.btn.text = str(avail.label)
		row.btn.disabled = locked or not can
		var btn_color := UI.CARD_HI if locked or not can else (UI.PURPLE if row.item.get("unlock_pass", false) or row.item.get("ad", false) else UI.SUCCESS)
		UI.recolor(row.btn, btn_color)


func _buy(item: Dictionary) -> void:
	var avail: Dictionary = _shop_avail(item)
	if bool(avail.owned) or not bool(avail.ok):
		UI.toast("지금은 구매할 수 없습니다. (%s)" % str(avail.label), UI.WARN)
		_tick_shop_buttons()
		return
	if item.get("ad", false):
		_buy_corp_ad()
		return
	if item.get("unlock_pass", false):
		_offer_premium_purchase()
		return
	if item.get("no_ads", false) or item.cost_corp >= 15:
		var detail := UI.wrap_label("법인카드 %d장을 사용합니다.\n교환 후 잔액  %d장" % [item.cost_corp, Save.corp_card() - item.cost_corp], 26, UI.TEXT)
		UI.modal(item.name, detail, [["취소", UI.CARD_HI], ["교환하기", UI.SUCCESS, _exchange.bind(item)]], main)
		return
	_exchange(item)


func _exchange(item: Dictionary) -> void:
	var msg := Save.buy_shop_item(str(item.id))
	if msg.begins_with("법인카드가") or msg.begins_with("이미") or msg.begins_with("상품") or msg.begins_with("저장"):
		UI.toast(msg, UI.WARN)
		_tick_shop_buttons()
		return
	UI.toast(msg, UI.SUCCESS)
	_rebuild()


func _buy_corp_ad() -> void:
	if Save.corp_ad_left() <= 0:
		UI.toast("오늘은 법인카드 광고 한도에 도달했습니다.", UI.MUTED)
		_tick_shop_buttons()
		return
	var cool := Save.ad_cooldown_left()
	if cool > 0:
		UI.toast("광고 보상은 %s 후에 다시 받을 수 있습니다." % Save.format_cooldown(cool), UI.WARN)
		_tick_shop_buttons()
		return
	if not await Ads.show_rewarded("corp_card"):
		_tick_shop_buttons()
		return
	var n := Save.grant_corp_from_ad()
	if n <= 0:
		UI.toast("오늘은 더 이상 충전할 수 없습니다.", UI.WARN)
		_tick_shop_buttons()
		return
	UI.toast("법인카드 +%d!" % n, UI.PURPLE)
	_rebuild()


func _fill_pass() -> void:
	var p := Save.pass_data()
	var lv := SeasonPass.level_from_xp(int(p.xp))

	_body.add_child(_pass_status_banner(p, lv))
	_body.add_child(_pass_track_cards(p))

	if SeasonPass.claimable_count(Save.user) > 0:
		var collect := UI.button("모두 받기", UI.SUCCESS, _claim_all, 28)
		collect.custom_minimum_size.y = 78
		UI.decorate(collect, "gift")
		_body.add_child(collect)
	var legend := UI.hbox(8)
	var free_l := UI.label("일반 패스", 22, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	free_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.add_child(free_l)
	var mid := UI.label("레벨", 22, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	mid.custom_minimum_size.x = 64
	legend.add_child(mid)
	var prem_l := UI.label("프리미엄 패스", 22, UI.PURPLE, HORIZONTAL_ALIGNMENT_CENTER)
	prem_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.add_child(prem_l)
	_body.add_child(legend)

	for level in range(1, SeasonPass.MAX_LEVEL + 1):
		_body.add_child(_pass_tree_node(level, lv, p))
		if level < SeasonPass.MAX_LEVEL:
			_body.add_child(_pass_connector(level < lv))


func _claim_all() -> void:
	var count := 0
	var highest := SeasonPass.level_from_xp(Save.pass_data().xp)
	for level in range(1, highest + 1):
		for premium in [false, true]:
			if Save.claim_pass_reward(level, premium):
				count += 1
	if count > 0:
		UI.toast("패스 보상 %d개를 받았습니다." % count, UI.GOLD)
	_rebuild()


func _pass_status_banner(p: Dictionary, lv: int) -> Control:
	var head := UI.panel(UI.CARD.lerp(UI.PURPLE, 0.08), 16, 16)
	var hv := UI.vbox(10)
	head.add_child(hv)
	var title_row := UI.hbox(10)
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_child(UI.icon("res://assets/ui/mission.svg", 40))
	title_row.add_child(UI.label(SeasonPass.SEASON_NAME, 30, UI.GOLD))
	title_row.add_child(UI.icon("res://assets/ui/cup.svg", 40))
	hv.add_child(title_row)
	hv.add_child(UI.label("레벨 %d / %d" % [lv, SeasonPass.MAX_LEVEL], 26, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 18)
	bar.max_value = SeasonPass.XP_PER_LEVEL
	bar.value = SeasonPass.xp_into_level(int(p.xp)) if lv < SeasonPass.MAX_LEVEL else SeasonPass.XP_PER_LEVEL
	bar.add_theme_stylebox_override("background", UI.box(Color(0, 0, 0, 0.4), 8, 0))
	bar.add_theme_stylebox_override("fill", UI.box(UI.PURPLE, 8, 0))
	hv.add_child(bar)
	var xp_line := "MAX" if lv >= SeasonPass.MAX_LEVEL else "%d / %d XP" % [SeasonPass.xp_into_level(int(p.xp)), SeasonPass.XP_PER_LEVEL]
	hv.add_child(UI.label(xp_line, 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	if lv < SeasonPass.MAX_LEVEL:
		hv.add_child(UI.wrap_label("다음 일반 보상  /  " + SeasonPass.reward_text(SeasonPass.reward(lv + 1, false)), 24, UI.SUCCESS))
	hv.add_child(UI.label("한 판 +%d XP / 승리 시 +%d XP" % [SeasonPass.XP_PLAY, SeasonPass.XP_WIN], 20, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	return head


func _pass_track_cards(p: Dictionary) -> Control:
	var banner := UI.office(2, 135)
	var strip := UI.panel(Color(UI.BG, 0.86), 18, 10)
	strip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	strip.grow_vertical = Control.GROW_DIRECTION_BOTH
	strip.position.x = 12
	var content := UI.vbox(5)
	strip.add_child(content)
	content.add_child(UI.label("프리미엄 출근 패스", 27, UI.GOLD))
	if p.premium:
		content.add_child(UI.label("프리미엄 보상 해금 완료", 24, UI.SUCCESS))
	else:
		var buy := UI.button("법인카드 %d장으로 해금" % SeasonPass.PREMIUM_CORP_COST, UI.PURPLE, _offer_premium_purchase, 24)
		buy.custom_minimum_size.y = 68
		content.add_child(buy)
	banner.add_child(strip)
	return banner


func _offer_premium_purchase() -> void:
	if Save.pass_data().premium:
		UI.toast("이미 프리미엄 패스를 보유 중입니다.", UI.MUTED)
		return
	var body := UI.vbox(12)
	body.add_child(UI.icon("res://assets/ui/cup.svg", 96))
	body.get_child(0).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(UI.label("프리미엄 출근 패스", 30, UI.PURPLE, HORIZONTAL_ALIGNMENT_CENTER))
	body.add_child(UI.wrap_label("일반 패스와 별도로 프리미엄 트랙 보상을 받습니다.\n구매 즉시 골드 1,000 + 시간 2도 지급됩니다.", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	var price := UI.hbox(8)
	price.alignment = BoxContainer.ALIGNMENT_CENTER
	price.add_child(UI.icon("res://assets/ui/corp.svg", 32))
	price.add_child(UI.label("법인카드 %d장" % SeasonPass.PREMIUM_CORP_COST, 28, UI.PURPLE))
	body.add_child(price)
	UI.modal("프리미엄 패스 구매", body, [
		["취소", UI.CARD_HI],
		["구매하기", UI.PURPLE, func():
			if Save.unlock_pass_premium():
				UI.toast("프리미엄 패스를 구매했습니다!", UI.SUCCESS)
				_rebuild()
				if main:
					main.refresh_top_bar()
			else:
				UI.toast("법인카드가 부족합니다.", UI.WARN)],
	], main if main else self)


func _pass_connector(reached: bool) -> Control:
	var wrap := CenterContainer.new()
	wrap.custom_minimum_size = Vector2(0, 18)
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(6, 18)
	line.color = UI.PRIMARY if reached else UI.LINE
	wrap.add_child(line)
	return wrap


func _pass_tree_node(level: int, reached_lv: int, p: Dictionary) -> Control:
	var unlocked := level <= reached_lv
	var row := UI.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var free_r := SeasonPass.reward(level, false)
	var prem_r := SeasonPass.reward(level, true)
	row.add_child(_pass_reward_cell(free_r, level, false, unlocked, p))

	var node := UI.label(str(level), 26, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	node.custom_minimum_size = Vector2(56, 56)
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var node_color := UI.SUCCESS if unlocked and Save.is_pass_claimed(level, false) and (not p.premium or Save.is_pass_claimed(level, true)) else (UI.PRIMARY if unlocked else UI.LINE)
	node.add_theme_stylebox_override("normal", UI.box(node_color, 28, 0))
	row.add_child(node)

	row.add_child(_pass_reward_cell(prem_r, level, true, unlocked, p))
	return row


func _pass_reward_cell(reward: Dictionary, level: int, premium: bool, unlocked: bool, p: Dictionary) -> Control:
	var locked_prem: bool = premium and not bool(p.premium)
	var claimed: bool = Save.is_pass_claimed(level, premium)
	var can: bool = unlocked and not claimed and not locked_prem and Save.can_claim_pass(level, premium)
	var bg := UI.CARD.lerp(UI.PURPLE, 0.12) if premium and not locked_prem else UI.CARD
	if locked_prem or not unlocked:
		bg = UI.PANEL
	var panel := UI.panel(bg, 10, 10)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UI.vbox(6)
	panel.add_child(v)
	if premium:
		if locked_prem:
			v.add_child(UI.icon("res://assets/ui/lock.svg", 36))
		else:
			v.add_child(UI.icon("res://assets/ui/cup.svg", 28))
		v.get_child(0).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	else:
		v.add_child(UI.icon("res://assets/ui/mission.svg", 28))
		v.get_child(0).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var desc := UI.label(SeasonPass.reward_text(reward), 23, UI.TEXT if unlocked and not locked_prem else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(desc)
	if not can:
		var state := "수령 완료" if claimed else ("패스 잠김" if locked_prem else "레벨 %d 달성 시" % level)
		v.add_child(UI.label(state, 21, UI.SUCCESS if claimed else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return panel
	var b := UI.button("받기", UI.SUCCESS, func():
		if Save.claim_pass_reward(level, premium):
			UI.toast("%d레벨 보상을 받았습니다!" % level, UI.GOLD)
			_rebuild()
		else:
			UI.toast("받을 수 없습니다.", UI.WARN), 24)
	b.custom_minimum_size.y = 72
	v.add_child(b)
	return panel
