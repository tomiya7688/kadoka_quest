# {
#   責務: [key_settings_view: 探索のキー割当を一覧にし、操作を選んでから次のキーを押させる画面を白黒の枠で表示します。割当の判定や保存はせず、押されたキーを通知します]
#   フィールド: [
#     prompt: キー待ちの間に「新しいキーを押してください」を出すLabel。待ちの時だけ表示します（Label）
#     status: 割当の結果（入れ替え・拒否の理由）を出すLabel。空の時は隠します（Label）
#     action_buttons: 操作IDから、その操作のボタンへの辞書（Dictionary）
#     reset_button: キーを既定へ戻す要求のボタン（Button）
#     back_button: 設定画面へ戻る要求のボタン（Button）
#     waiting_action: キー待ち中の操作ID。待っていなければ空文字（String）
#     ignored_release: 待ちを終えた時に押されたキーのKey値。その離しを消費するために覚えます（int）
#   ]
# }
extends VBoxContainer

const Style = preload("res://ui/pixel_theme.gd")
const KeyBindings = preload("res://engine/key_bindings.gd")
signal assign_requested(action: String, keycode: int)
signal reset_requested
signal back_requested
var prompt: Label
var status: Label
var action_buttons: Dictionary = {}
var reset_button: Button
var back_button: Button
var waiting_action := ""
var ignored_release: int = KEY_NONE


# {
#   責務: [_ready: 操作ごとのボタン・既定へ戻す・もどるを作り、フォーカスの循環を作ります]
#   処理: [
#     1: 見出し・キー待ちの案内・結果欄を作り、待ちと結果は空の時に隠します
#     2: 操作ごとのボタンを二列に並べ、押下でそのキー待ちを始めます
#     3: 既定へ戻す・もどるを置き、押せるボタンだけで循環を作ります
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	prompt = _message_label()
	add_child(prompt)
	# 一覧は設定の枠に収める必要があるため、行間を詰めます。結果欄と重ならない高さを保つためです。
	add_theme_constant_override("separation", 2)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("v_separation", 2)
	grid.add_theme_constant_override("h_separation", 8)
	add_child(grid)
	var controls: Array[Control] = []
	for id in KeyBindings.ids():
		var button := Style.button("")
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_begin_wait.bind(id))
		action_buttons[id] = button
		grid.add_child(button)
		controls.append(button)
	var row := HBoxContainer.new()
	add_child(row)
	reset_button = Style.button("キーをはじめに戻す")
	reset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_button.pressed.connect(_on_reset_pressed)
	back_button = Style.button("もどる  [Esc]")
	back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_button.pressed.connect(_on_back_pressed)
	row.add_child(reset_button)
	row.add_child(back_button)
	controls.append_array([reset_button, back_button])
	status = _message_label()
	add_child(status)
	Style.cycle_focus(controls)
	visible = false


# {
#   責務: [_message_label: 案内と結果に使う、補助色で折り返す空の文字欄を作ります]
#   処理: [
#     1: 補助色と折り返しを設定し、空の時は隠した状態にします
#   ]
#   引数: []
#   戻り値: [result: 親へ追加する前のLabel]
# }
func _message_label() -> Label:
	var label := Label.new()
	label.add_theme_color_override("font_color", Style.MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.visible = false
	return label


# {
#   責務: [show_bindings: 今の割当を各操作のボタンの文字へ反映します]
#   処理: [
#     1: 操作ごとに「操作名  キー名」の文字を作ってボタンへ入れます
#   ]
#   引数: [bindings: 操作IDからキー名への辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_bindings(bindings: Dictionary) -> void:
	for id in action_buttons:
		action_buttons[id].text = "%s  %s" % [KeyBindings.name_of(id), KeyBindings.label(bindings, id)]


# {
#   責務: [show_result: 割当の結果（入れ替え・拒否の理由など）を結果欄に出します。空文字なら隠します]
#   処理: [
#     1: 文字を設定し、空かどうかで表示を切り替えます
#   ]
#   引数: [text: 表示する結果の文（String）]
#   戻り値: [result: なし（void）]
# }
func show_result(text: String) -> void:
	status.text = text
	status.visible = not text.is_empty()


# {
#   責務: [focus_first: 一覧を開いた時の最初のフォーカスを、先頭の操作のボタンに置きます]
#   処理: [
#     1: 次のフレームで先頭のボタンへフォーカスを移します（表示の切替の後に行うため）
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func focus_first() -> void:
	action_buttons[KeyBindings.ids()[0]].grab_focus.call_deferred()


# {
#   責務: [is_waiting: キー待ち中かを返します]
#   処理: [
#     1: 待っている操作IDが空でなければ待ち中とします
#   ]
#   引数: []
#   戻り値: [result: 待ち中ならtrue（bool）]
# }
func is_waiting() -> bool:
	return not waiting_action.is_empty()


# {
#   責務: [cancel_wait: キー待ちを終えて案内を隠します。割当は変えず、通知もしません]
#   処理: [
#     1: 待っている操作を空にし、案内を隠します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func cancel_wait() -> void:
	waiting_action = ""
	prompt.visible = false


# {
#   責務: [_begin_wait: 操作を選ばれた時に、その操作の新しいキーを待つ状態にします]
#   処理: [
#     1: 操作IDを覚え、「新しいキーを押してください（Escでやめる）」を出します
#     2: 前の結果は消します
#   ]
#   引数: [action: 選ばれた操作ID（String）]
#   戻り値: [result: なし（void）]
# }
func _begin_wait(action: String) -> void:
	waiting_action = action
	prompt.text = "「%s」の新しいキーを押してください（Escでやめる）" % KeyBindings.name_of(action)
	prompt.visible = true
	status.visible = false


# {
#   責務: [handle_key: キー待ちの間は、押されたキーを割当の要求として通知し、フォーカス移動やボタン押下に化けさせません。待っていない時は、Escで一覧を閉じる要求だけを出します]
#   処理: [
#     1: 待ちの間は、押下・離し・繰り返しの全てを消費します。繰り返し（echo）は割り当てません
#     2: 待ちの間のEscは待ちをやめるだけで、割り当てません
#     3: 待ちの間の他のキーは、その操作への割当として通知し、待ちを終えます。離しは消費します
#     4: 待ちでない時は、Escだけを一覧を閉じる要求として扱い、それ以外のキーは処理しません（Tabや矢印は通常の操作に任せます）
#   ]
#   引数: [event: 設定画面へ届いたキー入力（InputEventKey）]
#   戻り値: [result: このキーを処理して消費した場合はtrue（bool）]
# }
func handle_key(event: InputEventKey) -> bool:
	if not event.pressed:
		# 待ちを終えたキーの離しは、ボタンの押下として届かないように消費します。
		var consumed := is_waiting() or event.physical_keycode == ignored_release
		if event.physical_keycode == ignored_release:
			ignored_release = KEY_NONE
		return consumed
	if is_waiting():
		if event.echo:
			# 押しっぱなしの繰り返しは、割り当てずに待ちを続けます。
			return true
		var action := waiting_action
		cancel_wait()
		if event.physical_keycode == KEY_ESCAPE:
			show_result("キーの設定をやめました。")
		else:
			ignored_release = event.physical_keycode
			assign_requested.emit(action, event.physical_keycode)
		return true
	if event.echo or event.physical_keycode != KEY_ESCAPE:
		return false
	back_requested.emit()
	return true


# {
#   責務: [_on_reset_pressed: 既定へ戻すボタンの押下で、待ちを終えて既定へ戻す要求を出します]
#   処理: [
#     1: 待ちを終えます（マウスで押した時も待ちを残さないため）
#     2: 既定へ戻す要求を通知します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_reset_pressed() -> void:
	cancel_wait()
	reset_requested.emit()


# {
#   責務: [_on_back_pressed: もどるボタンの押下で、待ちを終えて設定画面へ戻る要求を出します（マウスでも待ちをやめられるようにするため）]
#   処理: [
#     1: 待ちを終えます
#     2: もどる要求を通知します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_back_pressed() -> void:
	cancel_wait()
	back_requested.emit()
