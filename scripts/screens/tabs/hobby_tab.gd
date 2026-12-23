# 취미 탭: 시간 1 을 써서 무작위 취미 레벨을 올린다
extends VBoxContainer

var main
var _cards := {}   # hobbyId -> {button, level, effect}
var _result: Label
var _mascot: TextureRect
var _time_ad_btn: Button
var _corp_ad_btn: Button


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	add_child(UI.heading("취미 휴게실", "모든 스테이지에 적용"))
	var art := UI.office(1, 160)
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(art)
	_mascot = UI.icon(GameData.asset(GameData.towers["tower_hr1"].towerSpritePath), 128)
	_mascot.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_mascot.offset_left = -148
	_mascot.offset_top = -132
	_mascot.offset_right = -20
	_mascot.offset_bottom = -4
	art.add_child(_mascot)
	var result_card := UI.panel(UI.CARD, 18, 14)
	_result = UI.wrap_label("최대 레벨을 제외한 취미 하나가 무작위로 성장합니다.", 25, UI.GOLD)
	result_card.add_child(_result)
	add_child(result_card)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	for id in GameData.hobby_ids:
		grid.add_child(_card(id))
	var scroll := UI.scroll(grid)
	scroll.custom_minimum_size.y = 420
	scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(scroll)

	var go := UI.hold_button("취미 활동 하기  /  시간 1", UI.SUCCESS, _do_hobby, 34)
	go.icon = load("res://assets/ui/clock.svg")
	go.expand_icon = true
	go.custom_minimum_size.y = 92
	go.add_theme_constant_override("icon_max_width", 48)
	add_child(go)
	var ad_row := UI.hbox(10)
	_time_ad_btn = UI.button("광고로 시간 +%d" % Save.TIME_AD_AMOUNT, UI.PRIMARY, _watch_time_ad, 26)
	_time_ad_btn.icon = load("res://assets/ui/clock.svg")
	_time_ad_btn.expand_icon = true
	_time_ad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_ad_btn.custom_minimum_size.y = 72
	ad_row.add_child(_time_ad_btn)
	_corp_ad_btn = UI.button("광고로 법인카드", UI.PURPLE, _watch_corp_ad, 26)
	_corp_ad_btn.icon = load("res://assets/ui/corp.svg")
	_corp_ad_btn.expand_icon = true
	_corp_ad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_corp_ad_btn.custom_minimum_size.y = 72
	ad_row.add_child(_corp_ad_btn)
	add_child(ad_row)
	add_child(UI.label("길게 눌러 연속 성장  /  시간은 30분마다 1씩 충전", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_refresh_ad_buttons)
	add_child(tick)
	if not Save.changed.is_connected(_refresh_ad_buttons):
		Save.changed.connect(_refresh_ad_buttons)
	_refresh()
	_refresh_ad_buttons()


func _exit_tree() -> void:
	if Save.changed.is_connected(_refresh_ad_buttons):
		Save.changed.disconnect(_refresh_ad_buttons)


func _card(id: String) -> Control:
	var h: Dictionary = GameData.hobbies[id]
	var parts := UI.card_button(UI.CARD, _open.bind(id))
	var b: Button = parts[0]
	var v: VBoxContainer = parts[1]
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := UI.hbox(14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(UI.icon_texture(UI.symbol("hobby" if id == "game" else id), 84))
	var text := UI.vbox(2)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UI.label(h.hobbyName, 30))
	var level := UI.label("", 24, UI.GOLD)
	text.add_child(level)
	var effect := UI.label("", 21, UI.MUTED)
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(effect)
	row.add_child(text)
	v.add_child(row)
	_cards[id] = {"button": b, "level": level, "effect": effect}
	return b


func _refresh() -> void:
	for id in _cards:
		var lv: int = Save.user.hobbies[id]
		_cards[id].level.text = "Lv.MAX" if GameData.hobby_maxed(id, lv) else "Lv.%d" % lv
		_cards[id].effect.text = GameData.hobby_effect_text(id, lv)


## 광고 버튼: 일일 한도/공통 쿨타임이면 잠그고 남은 시간을 적는다
func _refresh_ad_buttons() -> void:
	_apply_ad_button(_time_ad_btn, "광고로 시간 +%d" % Save.TIME_AD_AMOUNT, Save.time_ad_left())
	_apply_ad_button(_corp_ad_btn, "광고로 법인카드", Save.corp_ad_left())


func _apply_ad_button(b: Button, base: String, daily_left: int) -> void:
	if b == null:
		return
	var cool := Save.ad_cooldown_left()
	var locked := daily_left <= 0 or cool > 0
	if daily_left <= 0:
		b.text = "%s (오늘 한도)" % base
	elif cool > 0:
		b.text = "%s (%s)" % [base, Save.format_cooldown(cool)]
	else:
		b.text = "%s (남은 %d)" % [base, daily_left]
	b.disabled = locked
	UI.recolor(b, UI.CARD_HI if locked else (UI.PURPLE if b == _corp_ad_btn else UI.PRIMARY))


func _watch_time_ad() -> void:
	if Save.time_ad_left() <= 0:
		_result.text = "오늘은 시간 광고 한도에 도달했습니다"
		_result.add_theme_color_override("font_color", UI.MUTED)
		_refresh_ad_buttons()
		return
	if Save.ad_cooldown_left() > 0:
		_result.text = "광고 보상 쿨타임이 남아 있습니다"
		_result.add_theme_color_override("font_color", UI.WARN)
		_refresh_ad_buttons()
		return
	if not await Ads.show_rewarded("time"):
		_refresh_ad_buttons()
		return
	var n := Save.grant_time_from_ad()
	if n <= 0:
		_result.text = "오늘은 더 이상 충전할 수 없습니다"
		_result.add_theme_color_override("font_color", UI.WARN)
		_refresh_ad_buttons()
		return
	_result.text = "시간 +%d! (오늘 남은 광고 %d회)" % [n, Save.time_ad_left()]
	_result.add_theme_color_override("font_color", UI.SUCCESS)
	_refresh_ad_buttons()
	if main:
		main.refresh_top_bar()


func _watch_corp_ad() -> void:
	if Save.corp_ad_left() <= 0:
		_result.text = "오늘은 법인카드 광고 한도에 도달했습니다"
		_result.add_theme_color_override("font_color", UI.MUTED)
		_refresh_ad_buttons()
		return
	if Save.ad_cooldown_left() > 0:
		_result.text = "광고 보상 쿨타임이 남아 있습니다"
		_result.add_theme_color_override("font_color", UI.WARN)
		_refresh_ad_buttons()
		return
	if not await Ads.show_rewarded("corp_card"):
		_refresh_ad_buttons()
		return
	var n := Save.grant_corp_from_ad()
	if n <= 0:
		_result.text = "오늘은 더 이상 충전할 수 없습니다"
		_result.add_theme_color_override("font_color", UI.WARN)
		_refresh_ad_buttons()
		return
	_result.text = "법인카드 +%d! (오늘 남은 광고 %d회)" % [n, Save.corp_ad_left()]
	_result.add_theme_color_override("font_color", UI.PURPLE)
	_refresh_ad_buttons()
	if main:
		main.refresh_top_bar()


func _do_hobby() -> bool:
	var choices := GameData.hobby_ids.filter(func(h): return not GameData.hobby_maxed(h, Save.user.hobbies[h]))
	if choices.is_empty():
		_result.text = "모든 취미가 최대 레벨입니다."
		return false
	if not Save.spend_time():
		_result.text = "시간이 부족합니다. 광고로 충전할 수 있습니다."
		_result.add_theme_color_override("font_color", UI.DANGER)
		return false
	# 최대 레벨에 닿은 취미는 더 오르지 않게 뽑기에서 뺀다
	var id: String = choices.pick_random()
	var old: int = Save.user.hobbies[id]
	Save.user.hobbies[id] += 1
	Save.save()
	_refresh()
	var h: Dictionary = GameData.hobbies[id]
	_result.text = "%s   Lv.%d  >  Lv.%d\n%s   >   %s" % [h.hobbyName, old, old + 1, GameData.hobby_effect_text(id, old), GameData.hobby_effect_text(id, old + 1)]
	_result.add_theme_color_override("font_color", UI.SUCCESS)
	# 오른 카드를 반짝여 알려 준다
	var card: Button = _cards[id].button
	if Save.effect_quality() != Save.FX_ON:
		return true
	_mascot.texture = load(GameData.asset(GameData.towers["tower_%s1" % GameData.TEAMS[old % GameData.TEAMS.size()]].towerSpritePath))
	UI.celebrate(_mascot)
	var tw := card.create_tween()
	for i in 2:
		tw.tween_property(card, "modulate", Color(1.6, 1.6, 1.2), 0.12)
		tw.tween_property(card, "modulate", Color.WHITE, 0.12)
	return true


func _open(id: String) -> void:
	var h: Dictionary = GameData.hobbies[id]
	var lv: int = Save.user.hobbies[id]
	var v := UI.vbox(14)
	var img := UI.icon_texture(UI.symbol("hobby" if id == "game" else id), 180)
	v.add_child(img)
	v.add_child(UI.label("레벨 MAX" if GameData.hobby_maxed(id, lv) else "레벨 %d" % lv, 32, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UI.wrap_label(h.hobbyDescription, 26))
	var limit := GameData.hobby_max_level(id)
	if limit > 0:
		v.add_child(UI.wrap_label("성장 진행도  %d / %d" % [lv, limit], 24, UI.MUTED))
	v.add_child(UI.label("현재 효과: " + GameData.hobby_effect_text(id, lv), 28, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	UI.modal(h.hobbyName, v, [["닫기", UI.CARD_HI]], main)
