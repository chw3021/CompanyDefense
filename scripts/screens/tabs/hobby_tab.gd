# 취미 탭: 시간 1 을 써서 무작위 취미 레벨을 올린다
extends VBoxContainer

var main
var _cards := {}   # hobbyId -> {button, level, effect}
var _result: Label
var _time_ad_btn: Button
var _corp_ad_btn: Button


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	add_child(UI.label("취미", 44, UI.TEXT))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	for id in GameData.hobby_ids:
		grid.add_child(_card(id))
	add_child(UI.scroll(grid))

	var go := UI.hold_button("취미 활동 하기!  (시간 1)", UI.SUCCESS, _do_hobby, 34)
	go.icon = load("res://assets/icons/time.svg")
	go.expand_icon = true
	go.custom_minimum_size.y = 110
	add_child(go)
	var ad_row := UI.hbox(10)
	_time_ad_btn = UI.button("광고로 시간 +%d" % Save.TIME_AD_AMOUNT, UI.PRIMARY, _watch_time_ad, 26)
	_time_ad_btn.icon = load("res://assets/icons/time.svg")
	_time_ad_btn.expand_icon = true
	_time_ad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_ad_btn.custom_minimum_size.y = 72
	ad_row.add_child(_time_ad_btn)
	_corp_ad_btn = UI.button("광고로 법인카드", UI.PURPLE, _watch_corp_ad, 26)
	_corp_ad_btn.icon = load("res://assets/icons/corp_card.svg")
	_corp_ad_btn.expand_icon = true
	_corp_ad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_corp_ad_btn.custom_minimum_size.y = 72
	ad_row.add_child(_corp_ad_btn)
	add_child(ad_row)
	_result = UI.label("시간은 30분마다 1씩 충전됩니다. 상단 시간/법인카드를 탭해도 됩니다.", 24, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	add_child(_result)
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
	row.add_child(UI.icon(GameData.asset(h.hobbyImagePath), 84))
	var text := UI.vbox(2)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UI.label(h.hobbyName, 30))
	var level := UI.label("", 24, UI.GOLD)
	text.add_child(level)
	var effect := UI.label("", 22, UI.MUTED)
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
	if not Save.spend_time():
		_result.text = "시간이 부족합니다. 광고로 충전할 수 있습니다."
		_result.add_theme_color_override("font_color", UI.DANGER)
		return false
	# 최대 레벨에 닿은 취미는 더 오르지 않게 뽑기에서 뺀다
	var id: String = GameData.hobby_ids.filter(func(h): return not GameData.hobby_maxed(h, Save.user.hobbies[h])).pick_random()
	Save.user.hobbies[id] += 1
	Save.save()
	_refresh()
	var h: Dictionary = GameData.hobbies[id]
	_result.text = "%s 레벨 업! (%s)" % [h.hobbyName, GameData.hobby_effect_text(id, Save.user.hobbies[id])]
	_result.add_theme_color_override("font_color", UI.SUCCESS)
	# 오른 카드를 반짝여 알려 준다
	var card: Button = _cards[id].button
	var tw := card.create_tween()
	for i in 2:
		tw.tween_property(card, "modulate", Color(1.6, 1.6, 1.2), 0.12)
		tw.tween_property(card, "modulate", Color.WHITE, 0.12)
	return true


func _open(id: String) -> void:
	var h: Dictionary = GameData.hobbies[id]
	var lv: int = Save.user.hobbies[id]
	var v := UI.vbox(14)
	var img := UI.icon(GameData.asset(h.hobbyImagePath), 180)
	v.add_child(img)
	v.add_child(UI.label("레벨 MAX" if GameData.hobby_maxed(id, lv) else "레벨 %d" % lv, 32, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UI.wrap_label(h.hobbyDescription, 26))
	v.add_child(UI.label("현재 효과: " + GameData.hobby_effect_text(id, lv), 28, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	UI.modal(h.hobbyName, v, [["닫기", UI.CARD_HI]], main)
