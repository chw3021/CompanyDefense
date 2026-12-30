## 신입사원 교육. 실전 저장과 분리된 연습 전투에서 한 단계씩 직접 조작한다.
extends Control

const Flow = preload("res://scripts/autoload/onboarding.gd")
const Practice = preload("res://scripts/screens/training_battle.gd")
enum Step { WELCOME, HIRE, MOVE, DEFEND, COLLEAGUE, MERGE, UPGRADE, BOSS, DONE }

const LESSONS := [
	["첫 출근", "첫 출근을 환영합니다! 방금 AI가\n전 직원의 해고를 승인했어요.\n통지서를 뽑는 프린터부터 막아 볼까요?", "교육 시작", "contract"],
	["직원 고용", "고용한 직원은 빈 책상에 앉습니다.\n교육용 코인으로 인턴 개발자를\n한 명 고용해 보세요.", "고용   100코인", "hire"],
	["자리 이동", "직원을 초록색 책상으로 끌어 놓으세요.\n입구에 가까울수록 일찍 공격해요.\n옮긴 뒤에는 잠시 이동할 수 없어요.", "대신 이동하기", "staff"],
	["첫 방어", "웨이브를 시작하세요. 직원은 사거리\n안의 적을 자동으로 공격합니다.\n스킬도 준비되면 알아서 사용해요.", "웨이브 시작", "play"],
	["동료 채용", "세 대를 막았어요! 적을 처치하거나\n웨이브를 끝내면 코인을 받습니다.\n인턴 개발자를 한 명 더 고용하세요.", "고용   100코인", "hire"],
	["직원 승진", "오른쪽 직원을 왼쪽 직원 위에 놓으세요.\n같은 직원 둘을 합치면 한 등급 높은\n직원이 무작위로 나옵니다.", "대신 승진하기", "promote"],
	["팀 강화", "주니어 개발자로 승진했어요.\n개발팀을 강화하면 이번 전투에서\n팀 전원의 공격력이 10% 올라갑니다.", "개발팀 강화   50코인", "boost"],
	["보스 방어", "부장님이 오셨습니다. 정확히는\n부장님의 프린터입니다. 일반 적을 놓치면\n목숨이 줄고 보스를 놓치면 패배해요.", "보스 웨이브 시작", "printer"],
	["교육 수료", "해고 통지서를 출력할 프린터가\n사라졌습니다. 축하합니다!\n내일도 출근하실 수 있습니다.", "교육 마치기", "cup"],
]

var replay := false
var battle := Practice.new()
var _step := Step.WELCOME
var _watching := false
var _leaving := false
var _confirm: Control
var _frame := Control.new()
var _board := Control.new()
var _view := BattleView.new()
var _hint := Control.new()
var _title: Label
var _counter: Label
var _coins: Label
var _speech: Label
var _action: Button
var _skip: Button
var _bars: Array[ColorRect] = []


func _ready() -> void:
	battle.prepare()
	add_child(battle)
	# 진행 단계만 저장한다. 전투 중 종료했다면 해당 웨이브를 시작하기 전으로 돌아온다.
	if not replay:
		var checkpoint := clampi(Flow.training_step(), Step.WELCOME, Step.DONE)
		for i in checkpoint:
			_perform()
			while battle.wave_running:
				battle.advance(1.0 / 30.0)
			_step += 1
	_build()
	_refresh()
	Audio.play_stage_bgm(1)


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	add_child(_frame)
	_frame.size = Vector2(720, 1280)
	resized.connect(_layout)
	_layout()
	_place(UI.label("신입사원 교육", 42), 30, 28, 390, 70)
	_skip = UI.button("건너뛰기", UI.CARD, _ask_skip, 27)
	_place(_skip, 510, 28, 180, 70)
	for i in Step.DONE:
		var bar := ColorRect.new()
		_place(bar, 30 + i * 83, 116, 78, 8)
		_bars.append(bar)
	_counter = UI.label("", 26, UI.GOLD)
	_place(_counter, 30, 130, 100, 54)
	_title = UI.label("", 30)
	_place(_title, 140, 130, 300, 54)
	var wallet := UI.coin_row("", 28)
	wallet.alignment = BoxContainer.ALIGNMENT_END
	_coins = wallet.get_node("Amount")
	_place(wallet, 500, 130, 190, 54)
	_place(_board, 30, 196, 660, 660)
	_board.clip_contents = true
	_board.add_child(_view)
	_view.setup(battle)
	_board.gui_input.connect(_on_board_input)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board.add_child(_hint)
	_hint.draw.connect(_draw_hint)

	var card := UI.panel(UI.PANEL, 18, 18)
	_place(card, 30, 876, 660, 200)
	var row := UI.hbox(16)
	card.add_child(row)
	row.add_child(UI.icon("res://assets/tower/hr/hr2.png", 112))
	var text := UI.vbox(6)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	text.add_child(UI.label("인사팀  ·  교육 담당자", 23, GameData.TEAM_COLORS.hr))
	_speech = UI.wrap_label("", 26, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	text.add_child(_speech)
	_action = UI.button("", UI.GOLD, _on_action, 35)
	_place(_action, 30, 1098, 660, 96)
	_place(UI.label("연습 전투는 시간과 보유 재화를 소모하지 않습니다.", 22, UI.MUTED,
			HORIZONTAL_ALIGNMENT_CENTER), 30, 1204, 660, 48)


func _layout() -> void:
	var ratio := minf(size.x / _frame.size.x, size.y / _frame.size.y)
	_frame.scale = Vector2.ONE * ratio
	_frame.position = (size - _frame.size * ratio) * 0.5


func _place(item: Control, x: float, y: float, w: float, h: float) -> void:
	_frame.add_child(item)
	item.position = Vector2(x, y)
	item.size = Vector2(w, h)


func _refresh() -> void:
	var lesson: Array = LESSONS[_step]
	_counter.text = "%02d / 08" % mini(_step + 1, Step.DONE)
	_title.text = lesson[0]
	_coins.text = str(battle.coins)
	_speech.text = lesson[1]
	_skip.visible = _step != Step.DONE
	_action.text = lesson[2]
	UI.decorate(_action, lesson[3], 46)
	UI.recolor(_action, UI.CARD if _step in [Step.MOVE, Step.MERGE] else UI.GOLD)
	for i in _bars.size():
		_bars[i].color = UI.SUCCESS if i < _step else (UI.GOLD if i == _step else UI.CARD)
	_hint.queue_redraw()


func _source() -> Vector2i:
	return Practice.FIRST if _step == Step.MOVE else Practice.SECOND


func _draw_hint() -> void:
	if _leaving:
		return
	if _step in [Step.WELCOME, Step.HIRE, Step.COLLEAGUE]:
		var desk := Practice.SECOND if _step == Step.COLLEAGUE else Practice.FIRST
		var center := battle.cell_center(desk)
		var label := "고용할 자리"
		var font := _title.get_theme_font("font")
		var origin := center - Vector2(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x * 0.5, 60)
		_hint.draw_string_outline(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 10, UI.OUTLINE)
		_hint.draw_string(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, UI.GOLD)
		_hint.draw_rect(Rect2(center - Vector2.ONE * 28, Vector2.ONE * 56), UI.GOLD, false, 6)
		return
	if _step not in [Step.MOVE, Step.MERGE]:
		return
	var a := battle.cell_center(_source())
	var b := battle.cell_center(Practice.FRONT)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 215.0)
	for point in [a, b]:
		var rect := Rect2(point - Vector2.ONE * 32, Vector2.ONE * 64)
		if point == b:
			_hint.draw_rect(rect, Color(UI.SUCCESS, (0.44 if _step == Step.MOVE else 0.08) + pulse * 0.2))
		_hint.draw_rect(rect.grow(1), UI.OUTLINE, false, 9)
		_hint.draw_rect(rect, UI.GOLD if point == a else UI.SUCCESS, false, 6 + pulse * 2)
	var dir := a.direction_to(b)
	var head := b - dir * (48.0 + pulse * 9.0)
	for width in [14, 7]:
		var color := UI.OUTLINE if width == 14 else UI.GOLD
		_hint.draw_line(a + dir * 46.0, head, color, width, true)
		for signum in [-1, 1]:
			_hint.draw_line(head, head - dir.rotated(signum * 0.65) * 27, color, width, true)


func _on_board_input(event: InputEvent) -> void:
	if _leaving or _step not in [Step.MOVE, Step.MERGE]:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := battle.cell_at(event.position)
		if event.pressed and cell != _source():
			return
		if not event.pressed and cell != Practice.FRONT:
			_view.cancel_drag()
			return
	_view.handle_input(event)
	if _step == Step.MOVE and battle.tower_at_cell(Practice.FRONT) != null:
		_next()
	elif _step == Step.MERGE and battle.session.merges == 1:
		_next()


func _perform() -> void:
	match _step:
		Step.HIRE:
			battle.recruit_intern(Practice.FIRST)
		Step.MOVE:
			battle.reposition(battle.tower_at_cell(Practice.FIRST), Practice.FRONT)
		Step.COLLEAGUE:
			battle.recruit_intern(Practice.SECOND)
		Step.MERGE:
			battle.merge(battle.tower_at_cell(Practice.SECOND), battle.tower_at_cell(Practice.FRONT), false)
		Step.UPGRADE:
			battle.upgrade_team("dv")
		Step.DEFEND, Step.BOSS:
			battle.start_wave()


func _on_action() -> void:
	if _leaving or is_instance_valid(_confirm):
		return
	if _step == Step.DONE:
		_finish()
		return
	if _watching:
		battle.speed = 2.0 if battle.speed == 1.0 else 1.0
		_action.text = "보통 속도로 보기" if battle.speed == 2.0 else "두 배속으로 보기"
		return
	_view.cancel_drag()
	_perform()
	if battle.wave_running:
		_watching = true
		Audio.wave()
		_speech.text = "직원이 프린터를 공격하고 있어요.\n세 대를 모두 막으면 다음 교육으로\n넘어갑니다."
		if _step == Step.BOSS:
			_speech.text = "보스의 주황색 체력 막대를 보세요.\n실전에서 보스를 처치하면 특수 직원을\n고용할 수 있는 유물을 얻습니다."
		_action.text = "두 배속으로 보기"
		UI.decorate(_action, "play")
	else:
		_next()


func _process(_delta: float) -> void:
	if _leaving:
		return
	if _step in [Step.MOVE, Step.MERGE]:
		_hint.queue_redraw()
	if _watching:
		_coins.text = str(battle.coins)
		if not battle.wave_running:
			_watching = false
			battle.speed = 1.0
			_next()


func _next() -> void:
	_step += 1
	if not replay:
		Flow.set_training_step(_step)
	_refresh()


func _ask_skip() -> void:
	if _leaving or is_instance_valid(_confirm):
		return
	if _step == Step.DONE:
		_finish()
		return
	_view.cancel_drag()
	battle.paused = true
	var info := "설정에서 언제든 다시 교육을 받을 수 있습니다."
	if not replay:
		info += "\n건너뛰어도 첫 출근 보상을 받습니다."
	_confirm = UI.modal("교육을 건너뛸까요?", UI.wrap_label(info), [
		["계속하기", UI.CARD_HI, func(): battle.paused = false],
		["교육 종료", UI.GOLD, _finish],
	], self, false)


func _finish() -> void:
	if _leaving:
		return
	_leaving = true
	battle.paused = true
	Flow.finish_training(replay)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_ask_skip()
