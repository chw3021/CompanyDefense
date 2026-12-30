# 사무용품 탭: 골드로 구매/강화하는 영구 보너스
extends VBoxContainer

const Story = preload("res://scripts/stage/story.gd")

var main
var _summary: Label
var _inventory: HBoxContainer
var _cards := {}   # eqId -> {level, effect}


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	add_child(UI.heading("사무용품", "모든 스테이지에 적용"))
	var office := UI.office(0, 160)
	office.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(office)
	_inventory = UI.hbox(8)
	_inventory.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_inventory.offset_left = 14
	_inventory.offset_top = -96
	office.add_child(_inventory)
	_summary = UI.wrap_label("", 24, UI.GOLD)
	add_child(_summary)
	var list := UI.vbox(12)
	for id in GameData.equipment_ids:
		list.add_child(_card(id))
	var scroll := UI.scroll(list)
	scroll.custom_minimum_size.y = 675
	scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(scroll)
	_refresh()


static func level_text(level: int) -> String:
	return "미보유" if level <= 0 else "Lv.%d" % level


func _card(id: String) -> Control:
	var eq: Dictionary = GameData.equipment[id]
	var parts := UI.card_button(UI.CARD, _open.bind(id))
	var v: VBoxContainer = parts[1]
	var row := UI.hbox(16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := UI.panel(UI.PANEL, 16, 8)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(UI.icon_texture(UI.symbol("staff" if id == "badge" else id), 80))
	row.add_child(frame)
	var text := UI.vbox(4)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := UI.hbox(10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(UI.label(eq.eqName, 30))
	var level := UI.label("", 24, UI.GOLD)
	head.add_child(level)
	text.add_child(head)
	var effect := UI.wrap_label("", 23, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	text.add_child(effect)
	row.add_child(text)
	var price := UI.coin_row("", 24)
	row.add_child(price)
	v.add_child(row)
	_cards[id] = {"level": level, "effect": effect, "price": price.get_node("Amount"), "frame": frame}
	return parts[0]


func _refresh() -> void:
	for item in _inventory.get_children():
		item.queue_free()
	var owned := 0
	var levels := 0
	for id in _cards:
		var lv: int = Save.user.equipment[id]
		_cards[id].level.text = level_text(lv)
		_cards[id].level.add_theme_color_override("font_color", UI.GOLD if lv > 0 else UI.MUTED)
		var eq: Dictionary = GameData.equipment[id]
		if lv > 0:
			owned += 1
			levels += lv
			var tile := UI.panel(UI.PANEL, 16, 8)
			tile.add_child(UI.icon_texture(UI.symbol("staff" if id == "badge" else id), 64))
			_inventory.add_child(tile)
		_cards[id].frame.self_modulate = UI.SUCCESS if lv > 0 else Color.WHITE
		_cards[id].price.text = "최대" if lv >= GameData.MAX_EQUIPMENT_LEVEL else UI.compact_num(GameData.equipment_cost(eq, lv))
		_cards[id].effect.text = GameData.equipment_effect_text(eq, maxi(lv, 1)) + ("" if lv > 0 else " (구매 시)")
	_summary.text = "비품 보유  %d / %d     /     총 레벨  %d" % [owned, _cards.size(), levels]


func _open(id: String) -> void:
	var eq: Dictionary = GameData.equipment[id]
	var v := UI.vbox(14)
	v.add_child(UI.icon_texture(UI.symbol("staff" if id == "badge" else id), 150))
	v.add_child(UI.wrap_label(str(eq.eqDescription).replace("타워", "직원"), 26))
	var level_label := UI.label("", 32, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(level_label)
	var effect := UI.wrap_label("", 26, UI.GOLD)
	v.add_child(effect)
	var buy := UI.hold_button("", UI.SUCCESS)
	var product: TextureRect = v.get_child(0)
	buy.custom_minimum_size.y = 90
	v.add_child(buy)
	v.add_child(UI.wrap_label("길게 눌러 연속 강화", 22))
	var refresh := func():
		var lv: int = Save.user.equipment[id]
		var maxed := lv >= GameData.MAX_EQUIPMENT_LEVEL
		level_label.text = "미보유" if lv <= 0 else "레벨 %d%s" % [lv, " (최대)" if maxed else ""]
		var text := "구매 전" if lv <= 0 else "현재 효과: " + GameData.equipment_effect_text(eq, lv)
		if not maxed:
			text += "\n다음 레벨: " + GameData.equipment_effect_text(eq, lv + 1)
		if not maxed:
			var left := Save.gold() - GameData.equipment_cost(eq, lv)
			text += "\n" + ("남을 골드 %d" % left if left >= 0 else "골드 %d 부족" % -left)
		effect.text = text
		buy.disabled = maxed
		buy.text = "최대 레벨" if maxed else "%s  (%d 골드)" % ["구매" if lv <= 0 else "강화", GameData.equipment_cost(eq, lv)]
	buy.action = func() -> bool:
		var lv: int = Save.user.equipment[id]
		if lv >= GameData.MAX_EQUIPMENT_LEVEL:
			return false
		if Save.gold() < GameData.equipment_cost(eq, lv):
			UI.toast("골드가 부족합니다", UI.DANGER)
			return false
		if not Save.buy_level("equipment", id, GameData.equipment_cost(eq, lv)):
			return false
		if lv == 0:
			Story.teach("equipment", false)
		UI.celebrate(product)
		refresh.call()
		_refresh()
		return true
	refresh.call()
	UI.modal(eq.eqName, v, [["닫기", UI.CARD_HI]], main)
