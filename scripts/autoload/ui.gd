# 공통 UI: 색상 팔레트, 테마, 자주 쓰는 위젯 생성 헬퍼, 토스트, 모달 창, 화면 전환.
extends Node

signal cancel_holds

const HoldButton = preload("res://scripts/ui/hold_button.gd")
const Style = preload("res://scripts/screens/office_style.gd")

const BG := Color("10203e")
const PANEL := Color("192e50")
const CARD := Color("28446a")
const CARD_HI := Color("3a5982")
const LINE := Color("5177a4")
const TEXT := Color("ffffff")
const MUTED := Color("c5d9f3")
const GOLD := Color("ffcf56")
const PRIMARY := Color("3265d6")
const SUCCESS := Color("53dfb4")
const DANGER := Color("ff7e82")
const WARN := Color("ffaf52")
const PURPLE := Color("b5a0ff")
## 버튼·카드·글자를 감싸는 진한 외곽선 (아기자기한 카툰 느낌)
const OUTLINE := Color("101f3a")
const OUTLINE_W := 3

const RADIUS := 22

var theme: Theme
var _toast_layer: CanvasLayer
var _fade: ColorRect
var _web_idle_since := 0
var _version := ""
var _update_announced := ""
var _updated := false


## 고정 비율 화면을 노치와 홈 표시줄 안쪽으로 맞춘다.
func fit_frame(frame: Control, area: Vector2, width := 720.0) -> void:
	var rect := Rect2(Vector2.ZERO, area)
	if OS.has_feature("mobile"):
		var screen := Vector2(DisplayServer.screen_get_size())
		var safe := Rect2(DisplayServer.get_display_safe_area())
		if screen.x > 0 and screen.y > 0 and safe.has_area():
			var scale := area / screen
			rect = rect.intersection(Rect2(safe.position * scale, safe.size * scale))
			width = frame.size.x
	if rect.has_area():
		frame.scale = Vector2.ONE * minf(rect.size.x / width, rect.size.y / frame.size.y)
		frame.position = rect.get_center() - frame.size * frame.scale * 0.5


func _ready() -> void:
	_version = "v" + str(ProjectSettings.get_setting("application/config/version"))
	if OS.has_feature("web"):
		var build := str(JavaScriptBridge.eval("document.querySelector('meta[name=cd-build]')?.content || ''"))
		if not build.is_empty():
			_version += "  /  웹 빌드 " + build
		_updated = str(JavaScriptBridge.eval("window.cdJustUpdated ? 'yes' : ''")) == "yes"
	theme = _build_theme()
	get_tree().root.theme = theme
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 100
	add_child(_toast_layer)
	_fade = ColorRect.new()
	_fade.color = Color(BG, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_toast_layer.add_child(_fade)
	if OS.has_feature("web") and JavaScriptBridge.eval("typeof window.cdPendingUpdate") == "function":
		Save.changed.connect(_delay_web_update)
		var timer := Timer.new()
		timer.wait_time = 1.0
		timer.timeout.connect(_check_web_update)
		add_child(timer)
		timer.start()


func version_label() -> Label:
	var info := outlined(_version, 23, Color("dce8fa"), 5)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return info


func _delay_web_update() -> void:
	_web_idle_since = Time.get_ticks_msec()


func _check_web_update() -> void:
	var scene := get_tree().current_scene
	var release := str(JavaScriptBridge.eval("window.cdPendingUpdate()"))
	if not release.is_empty() and release != _update_announced and scene != null:
		_update_announced = release
		if scene.scene_file_path == "res://scenes/stage.tscn":
			toast("새 버전이 준비됐습니다.\n전투 후 로비에서 자동으로 적용됩니다.", GOLD, 2.6)
		elif get_tree().has_group("ui_modal"):
			toast("새 버전이 준비됐습니다.\n열린 창을 모두 닫으면 자동으로 적용됩니다.", GOLD, 2.6)
		else:
			toast("새 버전이 준비됐습니다.\n조작을 잠시 멈추면 자동으로 적용됩니다.", GOLD, 2.6)
		_delay_web_update()
		return
	# 결과·부활·정비를 포함한 모든 전투 화면과 저장 직후에는 전환하지 않는다.
	if scene == null or scene.scene_file_path not in ["res://scenes/title.tscn", "res://scenes/main.tscn"] \
			or _fade.mouse_filter != Control.MOUSE_FILTER_IGNORE or get_tree().has_group("ui_modal") \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or not Account.can_reload_web():
		_delay_web_update()
		return
	if not release.is_empty() and Time.get_ticks_msec() - _web_idle_since >= 4000:
		JavaScriptBridge.eval("window.cdApplyUpdate()")


# ------------------------------------------------------------------ 테마

static func box(color: Color, radius := RADIUS, margin := 16, shadow := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	sb.anti_aliasing = true
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 10
		sb.shadow_offset = Vector2(0, 4)
	return sb


## 정보 카드는 얇은 테두리로 버튼과 구분한다.
static func card_box(color: Color, radius := RADIUS, margin := 16, shadow := false) -> StyleBoxFlat:
	var sb := box(color, radius, margin, shadow)
	if color.a >= 0.99:
		sb.border_color = color.lightened(0.14)
		sb.set_border_width_all(2 if radius > 0 else 0)
	return sb


## 외곽선 + 아래쪽이 두꺼운 말랑한 입체 버튼
## margin 을 줄이면 좁은 HUD/툴 버튼에서 글자가 덜 잘린다
static func button_box(color: Color, pressed := false, margin := 14) -> StyleBoxFlat:
	var sb := box(color, 20, margin)
	sb.border_color = color.darkened(0.34)
	sb.set_border_width_all(2)
	sb.border_width_bottom = 2 if pressed else 8
	sb.content_margin_top = margin + (5 if pressed else 0)
	sb.content_margin_bottom = margin
	return sb


## 좁은 인게임 버튼용 (좌우 여백을 줄여 글자 공간을 확보)
func recolor_compact(b: Button, color: Color, margin := 8) -> void:
	_set_ink(b, color)
	for state in ["normal", "hover"]:
		b.add_theme_stylebox_override(state, button_box(color, false, margin))
	b.add_theme_stylebox_override("pressed", button_box(color.darkened(0.12), true, margin))
	b.add_theme_stylebox_override("disabled", button_box(Color("394c66"), false, margin))


func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = preload("res://fonts/game_font.tres")
	t.default_font_size = 30

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	# 외곽선은 배경 그림 위의 제목 등 필요한 곳에만 쓴다.
	t.set_color("font_outline_color", "Label", OUTLINE)
	t.set_constant("outline_size", "Label", 0)
	t.set_color("font_outline_color", "Button", OUTLINE)
	t.set_constant("outline_size", "Button", 0)

	for state in ["normal", "hover", "focus"]:
		t.set_stylebox(state, "Button", button_box(PRIMARY))
	t.set_stylebox("pressed", "Button", button_box(PRIMARY.darkened(0.15), true))
	t.set_stylebox("disabled", "Button", button_box(Color("394c66")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(TEXT, 0.55))
	t.set_constant("h_separation", "Button", 12)
	t.set_constant("icon_max_width", "Button", 56)

	t.set_stylebox("panel", "PanelContainer", card_box(CARD))
	t.set_stylebox("panel", "Panel", card_box(CARD))

	var line_edit := box(Color("ffffff"), 14, 18)
	line_edit.border_color = OUTLINE
	line_edit.set_border_width_all(OUTLINE_W)
	t.set_stylebox("normal", "LineEdit", line_edit)
	var line_focus := line_edit.duplicate() as StyleBoxFlat
	line_focus.border_color = PRIMARY
	t.set_stylebox("focus", "LineEdit", line_focus)
	t.set_color("font_color", "LineEdit", OUTLINE)
	t.set_color("font_placeholder_color", "LineEdit", Color("556383"))
	t.set_font_size("font_size", "LineEdit", 34)

	var scroll_grabber := box(Color(1, 1, 1, 0.25), 6, 0)
	t.set_stylebox("grabber", "VScrollBar", scroll_grabber)
	t.set_stylebox("grabber_highlight", "VScrollBar", scroll_grabber)
	t.set_stylebox("grabber_pressed", "VScrollBar", scroll_grabber)
	t.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())

	var slider := box(Color("0f1319"), 8, 4)
	t.set_stylebox("slider", "HSlider", slider)
	var fill := box(PRIMARY, 8, 4)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)

	var progress_bg := box(Color("0f1319"), 10, 0)
	t.set_stylebox("background", "ProgressBar", progress_bg)
	t.set_stylebox("fill", "ProgressBar", box(SUCCESS, 10, 0))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_font_size("font_size", "ProgressBar", 20)
	return t


# ------------------------------------------------------------------ 위젯

func label(text: String, size := 30, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## 테두리 글자 (맵 위에 띄우는 글자처럼 배경이 복잡한 곳에 쓴다)
func outlined(text: String, size := 30, color := TEXT, outline := 8) -> Label:
	var l := label(text, size, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_color_override("font_outline_color", OUTLINE)
	l.add_theme_constant_override("outline_size", outline)
	return l


func button(text: String, color := PRIMARY, on_pressed: Callable = Callable(), size := 30) -> Button:
	var b := Button.new()
	_style_button(b, text, color, size)
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.pressed.connect(_click_feedback.bind(b))
	return b


func hold_button(text: String, color: Color, action := Callable(), size := 30) -> HoldButton:
	var b := HoldButton.new()
	_style_button(b, text, color, size)
	b.action = action
	cancel_holds.connect(b.cancel_hold)
	return b


## 한 번에 하나의 값만 선택하는 설정. 선택된 값을 다시 눌러도 해제되지 않는다.
func choices(labels: Array, selected: int, choose: Callable, columns := 0) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = labels.size() if columns <= 0 else columns
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for i in labels.size():
		var b := button(labels[i], CARD_HI, Callable(), 24)
		b.custom_minimum_size.y = 74
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		recolor_compact(b, GOLD if i == selected else CARD_HI)
		b.pressed.connect(func():
			choose.call(i)
			for option in grid.get_children():
				recolor_compact(option, GOLD if option == b else CARD_HI))
		grid.add_child(b)
	return grid


func endless_rest_option() -> VBoxContainer:
	var box := vbox(8)
	var row := hbox(12)
	var title := label("자동 정비", 26, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var options := choices(["끔", "켬"], int(Save.endless_auto_rest()), func(i): Save.set_endless_auto_rest(i == 1))
	options.custom_minimum_size.x = 264
	row.add_child(options)
	box.add_child(row)
	box.add_child(wrap_label("보스전 직전에 정비하고 10라운드마다 사내 정책 하나를 선택합니다. 자동 정비를 끄면 전투가 계속되며 정책 버튼에서 나중에 선택할 수 있습니다.", 22, MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	return box


func _style_button(b: Button, text: String, color: Color, size: int) -> void:
	b.text = text
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	b.add_theme_font_size_override("font_size", size)
	recolor(b, color)


func _set_ink(b: Button, color: Color) -> void:
	var ink := OUTLINE if color.srgb_to_linear().get_luminance() >= 0.32 else TEXT
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, ink)


func recolor(b: Button, color: Color) -> void:
	_set_ink(b, color)
	for state in ["normal", "hover"]:
		b.add_theme_stylebox_override(state, button_box(color))
	b.add_theme_stylebox_override("pressed", button_box(color.darkened(0.15), true))
	b.add_theme_stylebox_override("disabled", button_box(Color("394c66")))
	b.add_theme_color_override("font_disabled_color", Color(TEXT, 0.82))


func play_icon() -> Texture2D:
	return preload("res://assets/ui/play.svg")


func fx_icon(quality: String = "") -> Texture2D:
	match Save.effect_quality() if quality.is_empty() else quality:
		Save.FX_ON: return preload("res://assets/ui/fx.svg")
		Save.FX_MIN: return preload("res://assets/ui/fx_min.svg")
		_: return preload("res://assets/ui/fx_off.svg")


func mute_icon(muted := false) -> Texture2D:
	return preload("res://assets/ui/silent.svg") if muted else preload("res://assets/ui/sound.svg")


func symbol(id: String) -> Texture2D:
	return load("res://assets/ui/%s.svg" % id)


func decorate(b: Button, id: String, width := 40) -> void:
	b.icon = symbol(id)
	b.expand_icon = true
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	b.add_theme_constant_override("icon_max_width", width)
	b.add_theme_constant_override("h_separation", 6)


## 네 장의 사무실 풍경을 한 텍스처로 공유한다. 경계 픽셀은 제외한다.
func office(index: int, height: float) -> TextureRect:
	var tile := AtlasTexture.new()
	tile.atlas = preload("res://assets/menu/floors.png")
	var h := tile.atlas.get_height() / 4.0
	tile.region = Rect2(0, (index % 4) * h + 3, tile.atlas.get_width(), h - 6)
	tile.filter_clip = true
	var art := icon_texture(tile, 0)
	if index >= 4:
		art.self_modulate = [Color("c9dfff"), Color("92dcee"), Color("ffcaaa"), Color("a9faea"), Color("ffbed8")][index - 4]
	art.custom_minimum_size.y = height
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	return art


## 숫자나 폰트 글리프에 의존하지 않는 근무지 별점 표시.
func star_rating(count: int, diameter := 34.0) -> Control:
	var stars := Control.new()
	stars.custom_minimum_size = Vector2(diameter * 3.2, diameter)
	stars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stars.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stars.draw.connect(func():
		for i in 3:
			var c := Vector2((0.5 + i * 1.1) * diameter, diameter * 0.5)
			var points := PackedVector2Array()
			for j in 10:
				var ray := Vector2.UP.rotated(j * PI / 5.0)
				points.append(c + ray * diameter * (0.48 if j % 2 == 0 else 0.25))
			stars.draw_colored_polygon(points, GOLD if i < count else Color("586786"))
			points.append(points[0])
			stars.draw_polyline(points, OUTLINE, 2, true))
	return stars


func heading(title: String, detail := "") -> HBoxContainer:
	var row := hbox(12)
	var text := label(title, 40)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	if detail != "":
		row.add_child(label(detail, 23, MUTED))
	return row


func icon(path: String, size: float) -> TextureRect:
	return icon_texture(load(path), size)


func icon_texture(texture: Texture2D, size: float) -> TextureRect:
	var r := TextureRect.new()
	r.texture = texture
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(size, size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func add_skill_icon(header: HBoxContainer, skill: Dictionary) -> void:
	var path := str(skill.get("skillImagePath", ""))
	if not path.is_empty() and ResourceLoader.exists(GameData.asset(path)):
		header.add_child(icon(GameData.asset(path), 52))


## 로비 골드와 전투 자금은 서로 다른 아이콘을 쓴다.
func coin_row(amount_text: String, size := 28, color := GOLD, currency := "coin") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(icon_texture(symbol(currency), maxi(size, 30)))
	var l := label(amount_text, size, color)
	l.name = "Amount"
	h.add_child(l)
	return h


func panel(color := CARD, radius := RADIUS, margin := 16, shadow := false) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", card_box(color, radius, margin, shadow))
	return p


func vbox(separation := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	return v


func hbox(separation := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	return h


func spacer(min_size := 0.0, vertical := true) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, min_size) if vertical else Vector2(min_size, 0)
	if vertical:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


## 카드 모양 버튼. 안쪽 내용은 돌려받은 VBox 에 넣는다 (버튼 크기는 내용에 맞춰진다).
## mouse_filter 는 PASS: 스크롤 목록에서 카드 위를 드래그해도 부모 ScrollContainer 가 스크롤된다.
func card_button(color := CARD, on_pressed: Callable = Callable()) -> Array:
	var b := button("", color, on_pressed)
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	for state in ["normal", "hover"]:
		b.add_theme_stylebox_override(state, card_box(color, RADIUS, 14))
	var pressed := card_box(color.darkened(0.15), RADIUS, 14)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", card_box(color.darkened(0.3), RADIUS, 14))
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var v := vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(v)
	b.add_child(margin)
	# Button 은 자식 크기를 모르므로, 내용이 만들어진 뒤와 바뀔 때마다 최소 높이를 맞춘다
	var fit := func(): b.custom_minimum_size.y = margin.get_combined_minimum_size().y
	margin.minimum_size_changed.connect(fit)
	fit.call_deferred()
	return [b, v]


## 세로 스크롤 영역 (가로 스크롤 없음).
## 모바일/웹에서는 자식 Button/Panel 이 터치를 가로채면 드래그 스크롤이 죽어서,
## STOP 인 컨트롤만 PASS 로 바꿔 ScrollContainer 까지 이벤트가 올라가게 한다 (IGNORE 는 유지).
func scroll(content: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 짧은 탭은 클릭, 이 이상 움직이면 스크롤로 본다
	s.scroll_deadzone = 24
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(content)
	_wire_touch_scroll(content)
	# 웹/모바일에서 자식이 이벤트를 먹어도 드래그 스크롤이 되도록 릴레이를 붙인다
	var relay: Node = load("res://scripts/ui/touch_scroll_relay.gd").new()
	s.add_child(relay)
	return s


## 스크롤 내용 트리에 터치 드래그가 통과되게 연결한다
func _wire_touch_scroll(node: Node) -> void:
	if node is Control:
		var c := node as Control
		if c.mouse_filter == Control.MOUSE_FILTER_STOP:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	if node is Container and not node.has_meta("_ui_touch_scroll"):
		node.set_meta("_ui_touch_scroll", true)
		node.child_entered_tree.connect(_on_touch_scroll_child)
	for child in node.get_children():
		_wire_touch_scroll(child)


func _on_touch_scroll_child(node: Node) -> void:
	# card_button 이 IGNORE 자식을 붙인 뒤에 적용하려고 한 프레임 미룬다
	call_deferred("_wire_touch_scroll_if_valid", node)


func _wire_touch_scroll_if_valid(node: Node) -> void:
	if is_instance_valid(node):
		_wire_touch_scroll(node)


## 모달 카드 가로폭 (좁은 웹/모바일에서 화면을 넘기지 않는다)
func modal_width(prefer := 600.0) -> float:
	var vp := get_viewport().get_visible_rect().size.x if get_viewport() else prefer
	return minf(prefer, maxf(280.0, vp - 40.0))


## 모달 안 스크롤 영역 크기 (최대 높이도 같게 맞춰야 스크롤이 동작한다)
func modal_scroll_size(prefer_w := 560.0, prefer_h := 640.0) -> Vector2:
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(prefer_w, prefer_h)
	var w := minf(prefer_w, maxf(240.0, modal_width() - 48.0))
	# 제목/닫기 버튼 자리를 빼고 스크롤 뷰포트 높이를 고정한다
	var h := minf(prefer_h, maxf(220.0, vp.y - 280.0))
	return Vector2(w, h)


## ScrollContainer 높이를 고정해 내용이 길면 스크롤되게 한다
func bind_modal_scroll(scroll: ScrollContainer, prefer_w := 560.0, prefer_h := 640.0) -> ScrollContainer:
	var sz := modal_scroll_size(prefer_w, prefer_h)
	scroll.custom_minimum_size = sz
	scroll.custom_maximum_size = sz
	return scroll


## 큰 숫자는 K/M/B 로 줄여 상단 바 폭을 아낀다.
static func compact_num(n: int) -> String:
	var sign := "-" if n < 0 else ""
	var a := absi(n)
	if a < 1000:
		return sign + str(a)
	if a < 1_000_000:
		return sign + _compact_unit(float(a) / 1000.0, "K")
	if a < 1_000_000_000:
		return sign + _compact_unit(float(a) / 1_000_000.0, "M")
	return sign + _compact_unit(float(a) / 1_000_000_000.0, "B")


static func _compact_unit(v: float, suffix: String) -> String:
	if v >= 100.0:
		return "%d%s" % [int(round(v)), suffix]
	var rounded: float = roundf(v * 10.0) / 10.0
	if is_equal_approx(rounded, roundf(rounded)):
		return "%d%s" % [int(roundf(rounded)), suffix]
	return "%.1f%s" % [rounded, suffix]


## 둥근 알약 모양 표시 (아이콘 + 글자). expand=false 면 내용 폭만 쓰고 줄어들지 않게 최소폭을 둔다.
func pill(icon_path: String, text: String, color := TEXT, expand := true) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _pill_box())
	if expand:
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		p.custom_minimum_size.x = 108
	p.clip_contents = true
	var h := hbox(6)
	h.add_child(icon(icon_path, 32))
	var l := label(text, 26, color)
	if expand:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	else:
		l.clip_text = false
	h.add_child(l)
	p.add_child(h)
	p.set_meta("text", l)
	return p


func _pill_box() -> StyleBoxFlat:
	var sb := box(Color(OUTLINE, 0.55), 40, 6)
	sb.border_color = OUTLINE
	sb.set_border_width_all(OUTLINE_W)
	sb.content_margin_left = 10
	sb.content_margin_right = 12
	return sb


func wrap_label(text: String, size := 26, color := MUTED, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := label(text, size, color, align)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 100
	return l


## 사진 배경을 화면에 꽉 차게 깔고 어둡게 덮는다
func backdrop(parent: Control, image_path: String, dim := 0.55) -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(bg)
	var tex := TextureRect.new()
	tex.texture = load(image_path)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(tex)
	var shade := ColorRect.new()
	shade.color = Color(BG, dim)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(shade)


## 로비 배경은 야간 사무실의 실루엣만 옅게 비춘다.
func lobby_backdrop(parent: Control) -> void:
	var grad := Gradient.new()
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 256
	var sky := TextureRect.new()
	sky.texture = gt
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky.stretch_mode = TextureRect.STRETCH_SCALE
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sky)
	var night := office(3, 0)
	night.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(night)
	var refresh := func():
		var wall: String = Style.equipped().wall
		if night.get_meta("wall", "") == wall:
			return
		night.set_meta("wall", wall)
		var spec: Dictionary = Style.CATALOG.wall[wall]
		grad.set_color(0, Color(spec.colors[0]))
		grad.set_color(1, Color(spec.colors[1]))
		var tile := night.texture as AtlasTexture
		var r := tile.region
		r.position.y = spec.art * tile.atlas.get_height() / 4.0 + 3
		tile.region = r
		night.modulate = Color(Color(spec.colors[2]), 0.12 if wall == Style.BASE else 0.32)
		night.queue_redraw()
	night.draw.connect(func():
		if night.get_meta("wall", "") == "stellar":
			for i in 55:
				night.draw_circle(Vector2(i * 117 % 719, i * 317 % 1279), 2 + i % 3, Color.WHITE))
	refresh.call()
	Save.changed.connect(refresh)
	night.tree_exiting.connect(func(): Save.changed.disconnect(refresh))


func celebrate(target: Control) -> void:
	if Save.effect_quality() != Save.FX_ON:
		return
	target.pivot_offset = target.size * 0.5
	var tw := target.create_tween().set_parallel()
	tw.tween_property(target, "scale", Vector2.ONE, 0.38).from(Vector2.ONE * 0.76).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(target, "modulate", Color.WHITE, 0.32).from(Color(1.4, 1.35, 1.1))


func _click_feedback(b: Control) -> void:
	# 웹: 버튼 press 제스처 안에서 오디오 unlock (autoload _input 보다 여기가 더 확실하다)
	Audio.ensure_web_unlocked()
	Audio.click()
	if not b.is_inside_tree() or b.is_queued_for_deletion() or Save.effect_quality() != Save.FX_ON:
		return
	b.pivot_offset = b.size / 2
	# 눌렸다가 통 튀어나오는 젤리 반응
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2(1.06, 0.9), 0.06)
	tw.tween_property(b, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------------ 토스트 / 모달

func toast(text: String, color := TEXT, duration := 1.3) -> PanelContainer:
	# 연달아 받은 알림이 같은 자리에서 겹치지 않게 한다.
	for prev in _toast_layer.get_children():
		if prev is PanelContainer:
			prev.hide()
			prev.queue_free()
	var p := panel(Color(0.05, 0.06, 0.08, 0.92), 24, 16)
	# 별도 CanvasLayer에 붙어 있어 루트의 글꼴을 상속받지 않는다.
	p.theme = theme
	p.clip_contents = true
	var l := wrap_label(text, 26, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 보이지 않는 상태에서 실제 화면 글꼴로 폭을 정하고 첫 렌더 전에 중앙에 배치한다.
	p.modulate.a = 0.0
	p.set_anchors_preset(Control.PRESET_CENTER_TOP)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_layer.add_child(p)
	var vp := get_viewport().get_visible_rect().size
	var font := l.get_theme_font("font")
	var text_width := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var width := clampf(ceilf(text_width) + 52.0, 140.0, minf(vp.x - 40.0, 560.0))
	p.custom_minimum_size.x = width
	p.custom_maximum_size.x = width
	p.offset_left = -width / 2.0
	p.offset_right = width / 2.0
	p.offset_top = vp.y * 0.16
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == "res://scenes/title.tscn":
		# 타이틀의 부제 아래 하늘 여백에 표시한다.
		p.offset_top = 312.0
	p.offset_bottom = p.offset_top
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.15)
	tw.tween_interval(duration)
	tw.tween_property(p, "modulate:a", 0.0, 0.3)
	tw.tween_callback(p.queue_free)
	return p


## 화면을 어둡게 덮는 모달 창. content 를 카드 안에 넣어 보여 주고, 닫는 함수를 돌려준다.
## buttons: [[텍스트, 색, 콜백], ...] - 콜백 뒤에 창이 닫힌다.
func modal(title: String, content: Control, buttons: Array = [], parent: Node = null, dismiss_on_backdrop := true) -> Control:
	cancel_holds.emit()
	var root := Control.new()
	root.add_to_group("ui_modal")
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.clip_contents = true
	root.modulate.a = 0.0

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var center := CenterContainer.new()
	# 팝업 바깥 입력은 배경으로 보내고, 카드 안쪽의 여백은 닫기 동작에서 제외한다.
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var card := panel(PANEL, 22, 22, true)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.clip_contents = true
	card.custom_minimum_size = Vector2(modal_width(), 0)
	# 세로도 화면을 넘기지 않게 상한
	var vp_h := get_viewport().get_visible_rect().size.y if get_viewport() else 1280.0
	card.custom_maximum_size = Vector2(modal_width(), maxf(320.0, vp_h - 48.0))
	center.add_child(card)
	var v := vbox(16)
	card.add_child(v)
	if title != "":
		var title_l := label(title, 36, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		title_l.clip_text = true
		v.add_child(title_l)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 스크롤은 높이를 고정해야 내용이 길 때 실제로 스크롤된다
	if content is ScrollContainer:
		var room := maxf(200.0, vp_h - 240.0)
		var want_h := content.custom_minimum_size.y if content.custom_minimum_size.y > 0.0 else room
		var want_w := content.custom_minimum_size.x if content.custom_minimum_size.x > 0.0 else modal_width() - 48.0
		var h := minf(want_h, room)
		var w := minf(want_w, modal_width() - 40.0)
		content.custom_minimum_size = Vector2(w, h)
		content.custom_maximum_size = Vector2(w, h)
		content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(content)
	if not buttons.is_empty():
		var row := hbox(10)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for spec in buttons:
			var b := button(spec[0], spec[1], Callable(), 28)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(0, 76)
			b.clip_text = true
			var cb: Callable = spec[2] if spec.size() > 2 else Callable()
			b.pressed.connect(func():
				close_modal(root)
				if cb.is_valid():
					cb.call())
			row.add_child(b)
		v.add_child(row)

	if dismiss_on_backdrop:
		dim.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.pressed:
				close_modal(root))

	root.theme = theme
	var layer := CanvasLayer.new()
	layer.layer = 50
	layer.add_child(root)
	(parent if parent != null else get_tree().current_scene).add_child(layer)

	# 크기가 정해진 뒤에 가운데를 기준으로 커지도록
	card.resized.connect(func(): card.pivot_offset = card.size / 2)
	card.scale = Vector2(0.9, 0.9)
	var tw := root.create_tween().set_parallel()
	tw.tween_property(root, "modulate:a", 1.0, 0.15)
	tw.tween_property(card, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return root


func close_modal(root: Control) -> void:
	if not is_instance_valid(root):
		return
	cancel_holds.emit()
	var layer := root.get_parent()
	var tw := root.create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.12)
	tw.tween_callback(layer.queue_free)


# ------------------------------------------------------------------ 화면 전환

func go(scene_path: String, setup: Callable = Callable()) -> void:
	_delay_web_update()
	cancel_holds.emit()
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.15)
	await tw.finished
	var scene: Node = load(scene_path).instantiate()
	if setup.is_valid():
		setup.call(scene)
	var tree := get_tree()
	var old := tree.current_scene
	tree.root.add_child(scene)
	tree.current_scene = scene
	if old:
		old.queue_free()
	var tw2 := create_tween()
	tw2.tween_property(_fade, "color:a", 0.0, 0.2)
	await tw2.finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _updated:
		_updated = false
		toast("업데이트가 완료됐습니다.", SUCCESS, 2.0)
