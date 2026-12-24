# {
#   責務: [dialogue_frame: 会話の本文の枠、話者名の札、選択肢の枠、文字送りを持ち、決定入力で全文を出します。]
#   フィールド: [
#     CHARS_PER_SECOND: 文字送りで1秒に出す文字数（float）
#     BODY_PADDING: 本文の枠の内側の余白（int）
#     BODY_LINES: 本文の枠に固定で出す行数（int）
#     name_tag: 話者名の札（PanelContainer）
#     name_label: 話者名の文字（Label）
#     body: 本文の枠（PanelContainer）
#     scroll: 本文の縦スクロール（ScrollContainer）
#     text_label: 本文の文字。全文を入れ、見える文字数だけを変えます（Label）
#     choice_panel: 選択肢と「とじる」を出す小さな枠（PanelContainer）
#     choice_column: 選択肢のボタンを縦に並べる列（VBoxContainer）
#     dismiss_button: 選択肢がない会話を閉じるボタン（Button）
#     bindings: 探索の今のキー割当。決定キーの判定に使います（Dictionary）
#     typed: 文字送りで出した文字数の小数部を含む値（float）
#     typing: 文字送りの途中かどうか（bool）
#     body_height: 本文の枠の高さ。行の高さと余白から作ります（float）
#   ]
# }
extends Control

const Style = preload("res://ui/pixel_theme.gd")
const KeyBindings = preload("res://engine/key_bindings.gd")
const CHARS_PER_SECOND := 40.0
const BODY_PADDING := 16
const BODY_BORDER := 3
const BODY_LINES := 4
const BODY_GAP := 6.0
const TAG_PADDING := 4
const TAG_BORDER := 2
const SIDE_MARGIN := 16.0

signal choice_picked(index: int)

var name_tag: PanelContainer
var name_label: Label
var body: PanelContainer
var scroll: ScrollContainer
var text_label: Label
var choice_panel: PanelContainer
var choice_column: VBoxContainer
var dismiss_button: Button
var bindings: Dictionary = KeyBindings.defaults()
var typed := 0.0
var typing := false
var body_height := 0.0


# {
#   責務: [build: 会話枠の部品を作り、本文・札・選択肢の枠を配置します。]
#   処理: [
#     1: 本文の枠を固定の行数の高さで、画面下部に置きます。
#     2: 話者名の札と選択肢の枠を、本文の枠に重ねて置きます。
#     3: 非表示のとき、文字送りと入力を止めます。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func build() -> void:
	# 枠の外の入力は、この会話枠が受け取らないように、背後の画面と同じ操作にします。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 20
	offset_right = -20
	offset_top = -452
	offset_bottom = -52
	visibility_changed.connect(_on_visibility_changed)
	body = PanelContainer.new()
	add_child(body)
	body.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	text_label = Label.new()
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(text_label)
	# 本文の高さは4行と余白で決めます。行の高さは表示のフォントから取ります。
	body_height = text_label.get_line_height() * BODY_LINES + BODY_PADDING * 2 + BODY_BORDER * 2 + 8
	body.offset_top = -body_height
	name_tag = PanelContainer.new()
	name_tag.add_theme_stylebox_override("panel", Style.frame(Style.PAPER, TAG_BORDER, TAG_PADDING))
	add_child(name_tag)
	name_tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	name_label = Label.new()
	name_tag.add_child(name_label)
	name_tag.hide()
	choice_panel = PanelContainer.new()
	add_child(choice_panel)
	var column := VBoxContainer.new()
	choice_panel.add_child(column)
	choice_column = VBoxContainer.new()
	column.add_child(choice_column)
	dismiss_button = Style.button("とじる  [Esc]")
	column.add_child(dismiss_button)
	choice_panel.hide()
	hide()


# {
#   責務: [show_dialogue: 話者・全文・選択肢を会話枠へ設定し、文字送りを先頭から始めます。]
#   処理: [
#     1: 前回の文字送り・選択肢・フォーカスを残さないよう、全部の状態を初期化します。
#     2: 全文を本文へ入れ、見える文字数を0にして文字送りを始めます。
#     3: 話者名の札と選択肢のボタンを作り、表示を始めます。選択肢と閉じるボタンは全文の後に出します。
#   ]
#   引数: [
#     speaker: 話者名。空なら札を出しません（String）
#     text: 本文の全文（String）
#     choices: 選択肢の文字列の並び。空なら閉じるボタンを出します（Array）
#   ]
#   戻り値: [result: なし]
# }
func show_dialogue(speaker: String, text: String, choices: Array = []) -> void:
	# 会話を開き直すたびに、前の文字送りと選択肢を残さないようにします。
	typing = false
	typed = 0.0
	set_process(false)
	name_label.text = speaker
	name_label.visible = not speaker.is_empty()
	name_tag.visible = not speaker.is_empty()
	text_label.text = text
	text_label.visible_characters = 0
	scroll.scroll_vertical = 0
	for old in choice_column.get_children():
		choice_column.remove_child(old)
		old.queue_free()
	# 選択肢ごとにボタンを作り、押下時に順番を通知する接続を付けます。
	# 制約: 通知する番号は配列の順番で固定し、表示文字列では識別しないため、同じ文字の選択肢があっても取り違えません。
	for index in choices.size():
		var button := Style.button(str(choices[index]))
		button.pressed.connect(_pick.bind(index))
		choice_column.add_child(button)
	choice_column.visible = not choices.is_empty()
	dismiss_button.visible = choices.is_empty()
	# 文字送りの間は選択肢の枠を隠します。ボタンは作ってあるので、選択肢の有無は保たれます。
	choice_panel.hide()
	show()
	typing = true
	set_process(true)
	# 幅や高さは、ボタンを作った後の最小寸法で決めます。
	_place_tags()


# {
#   責務: [advance_typing: 文字送りを経過時間の分だけ進め、全文が出たら操作を開きます。]
#   処理: [
#     1: 経過時間に文字数を掛けて、出す文字数を増やします。
#     2: 全文の文字数に届いたら、全文を出して操作を開きます。
#   ]
#   引数: [delta: 前の描画からの経過秒数（float）]
#   戻り値: [result: なし]
# }
func advance_typing(delta: float) -> void:
	if not typing:
		return
	typed += delta * CHARS_PER_SECOND
	var total := text_label.get_total_character_count()
	if int(typed) >= total:
		reveal_all()
		return
	text_label.visible_characters = int(typed)


# {
#   責務: [reveal_all: 文字送りを止めて全文を出し、選択肢か「とじる」を操作できるようにします。]
#   処理: [
#     1: 見える文字数を全部（-1）にして、文字送りを止めます。
#     2: 選択肢がある時だけ、選択肢の枠を出して先頭の選択肢へフォーカスします。
#     3: 選択肢が無い時はフォーカスを動かしません。決定キーと矢印をフィールドが受けられるようにするためです。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func reveal_all() -> void:
	if not typing:
		return
	typing = false
	set_process(false)
	text_label.visible_characters = -1
	choice_panel.show()
	_place_tags()
	var buttons: Array[Control] = []
	for button in choice_column.get_children():
		buttons.append(button)
	if buttons.is_empty():
		return
	Style.cycle_focus(buttons)
	buttons[0].grab_focus.call_deferred()


# {
#   責務: [is_typing: 文字送りの途中かどうかを返します。]
#   処理: [1: typingの値を返します。]
#   引数: []
#   戻り値: [result: 文字送りの途中ならtrue（bool）]
# }
func is_typing() -> bool:
	return typing


# {
#   責務: [_process: 文字送りの途中だけ、描画の経過時間で文字を進めます。]
#   処理: [1: 経過秒数をadvance_typingへ渡します。]
#   引数: [delta: 前の描画からの経過秒数（float）]
#   戻り値: [result: なし]
# }
func _process(delta: float) -> void:
	advance_typing(delta)


# {
#   責務: [_input: 文字送り中の決定入力とクリックだけを受け取り、全文を出します。会話が閉じている時と全文の後は何も受け取りません。]
#   処理: [
#     1: 会話が表示されていない時、または文字送りが終わった後は、何もせず戻ります。
#     2: 決定キー（割当の調べる、Enter、Space）・ゲームパッドの決定・本文の枠の左クリックなら、全文を出して入力を処理済みにします。
#   ]
#   引数: [event: 画面へ届いた入力]
#   戻り値: [result: なし]
# }
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not typing:
		return
	if _is_finish_input(event):
		reveal_all()
		get_viewport().set_input_as_handled()


# {
#   責務: [_is_finish_input: 入力が文字送りを全文表示にする操作かを判定します。]
#   処理: [
#     1: キーボードは押下の調べる割当（Enter・Spaceを含む）だけを、echo以外で受けます。
#     2: ゲームパッドは決定ボタン（ui_accept）の押下を受けます。
#     3: マウスは本文の枠の中の左ボタン押下を受けます。
#   ]
#   引数: [event: 画面へ届いた入力]
#   戻り値: [result: 全文表示の操作ならtrue（bool）]
# }
func _is_finish_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo and KeyBindings.action_for(bindings, event.physical_keycode) == "interact"
	if event is InputEventJoypadButton:
		return event.is_action_pressed("ui_accept")
	if event is InputEventMouseButton:
		return (
			event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT
			and body.get_global_rect().has_point(event.global_position)
		)
	return false


# {
#   責務: [_pick: 押された選択肢の順番を通知します。]
#   処理: [1: 選択肢の順番をchoice_pickedで送ります。]
#   引数: [index: 押された選択肢の0始まりの順番]
#   戻り値: [result: なし]
# }
func _pick(index: int) -> void:
	choice_picked.emit(index)


# {
#   責務: [_on_visibility_changed: 会話枠が隠れた時に文字送りを止めます。]
#   処理: [1: 表示されていなければ文字送りの状態を止めます。]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_visibility_changed() -> void:
	if not visible:
		typing = false
		set_process(false)


# {
#   責務: [_place_tags: 話者名の札と選択肢の枠を、本文の枠の左上と右上に置きます。]
#   処理: [
#     1: 話者名の札を本文の枠の上の辺に重ねて、左に置きます。
#     2: 選択肢の枠を本文の枠の少し上に、右寄せで置きます。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _place_tags() -> void:
	var tag_size := name_tag.get_combined_minimum_size()
	name_tag.offset_left = SIDE_MARGIN
	name_tag.offset_right = SIDE_MARGIN + tag_size.x
	name_tag.offset_top = -body_height - floorf(tag_size.y / 2.0)
	name_tag.offset_bottom = name_tag.offset_top + tag_size.y
	var panel_size := choice_panel.get_combined_minimum_size()
	choice_panel.anchor_left = 1.0
	choice_panel.anchor_right = 1.0
	choice_panel.anchor_top = 1.0
	choice_panel.anchor_bottom = 1.0
	choice_panel.offset_right = -SIDE_MARGIN
	choice_panel.offset_left = -SIDE_MARGIN - panel_size.x
	choice_panel.offset_bottom = -body_height - BODY_GAP
	choice_panel.offset_top = choice_panel.offset_bottom - panel_size.y
