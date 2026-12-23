# {
#   責務: [settings_view: タイトルの設定画面を白黒の枠で表示し、音量・画面・既定値・保存・やめるの操作をシグナルで通知します。ファイルとAudioServerには触れません]
#   フィールド: [
#     notice: 設定を読めなかった時の知らせを表示するLabel。空の時は隠します（Label）
#     status: 保存の失敗など操作の結果の理由を表示するLabel。空の時は隠します（Label）
#     volume_slider: 音量を0〜100で選ぶHSlider。キーの左右で変えられます（HSlider）
#     volume_value: 音量の数値を表示するLabel（Label）
#     screen_button: 画面をウィンドウと全画面で切り替えるボタン（Button）
#     reset_button: はじめの設定（音量100・ウィンドウ）へ戻す要求のボタン（Button）
#     save_button: 設定を保存してタイトルへ戻る要求のボタン（Button）
#     cancel_button: 開いた時の設定へ戻してタイトルへ戻る要求のボタン（Button）
#     screen: 表示中の画面。window（ウィンドウ）またはfullscreen（全画面）です（String）
#     keys_enabled: キー設定の入口を出すかどうか。タイトルの設定だけが真にし、ゲーム中の設定は偽のままです（bool）
#     heading: 「せってい」の見出しLabel（Label）
#     keys_button: キー設定の一覧を開くボタン。keys_enabledが真の時だけ表示します（Button）
#     keys_row: キー設定のボタンを入れる行。keys_enabledが偽の時は隠します（HBoxContainer）
#     key_view: キー割当の一覧と、キー待ちの部品（KeySettingsView）。開いている間は設定の行を隠します
#     main_rows: 一覧を開いている間に隠す、設定の行の一覧（Array）
#     bindings: 表示中のキー割当。一覧の表示と結果の反映に使います（Dictionary）
#   ]
# }
extends VBoxContainer

const Style = preload("res://ui/pixel_theme.gd")
const KeyBindings = preload("res://engine/key_bindings.gd")
const KeySettingsView = preload("res://ui/key_settings_view.gd")
const KEY_STEP := 5
signal volume_changed(volume: int)
signal screen_changed(screen: String)
signal reset_requested
signal save_requested
signal cancel_requested
signal key_assign_requested(action: String, keycode: int)
signal keys_reset_requested
var keys_enabled := false
var heading: Label
var notice: Label
var status: Label
var volume_slider: HSlider
var volume_value: Label
var screen_button: Button
var reset_button: Button
var save_button: Button
var cancel_button: Button
var keys_button: Button
var keys_row: HBoxContainer
var key_view: KeySettingsView
var main_rows: Array[Control] = []
var bindings: Dictionary = {}
var screen := "window"


# {
#   責務: [_ready: 見出し・知らせ・音量・画面・三つの操作ボタンを並べ、操作を通知するシグナルを接続します]
#   処理: [
#     1: 見出し・知らせ・結果欄を縦に並べ、知らせと結果欄は空の時に隠します
#     2: 音量の行（見出し・スライダー・数値）と画面の行を作ります
#     3: キー設定の入口を、keys_enabledが真の時だけ作ります（ゲーム中の設定には出しません）
#     4: 既定値へ戻す・保存してもどる・やめるのボタンを一列に並べ、フォーカスの循環を作ります
#     5: キー割当の一覧を、設定の行の下に隠して置きます。一覧の要求を、この部品の要求へ中継します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	heading = Label.new()
	heading.text = "せってい"
	add_child(heading)
	notice = _message_label()
	add_child(notice)
	var volume_row := _volume_row()
	add_child(volume_row)
	var screen_row := _screen_row()
	add_child(screen_row)
	for control in [heading, notice, volume_row, screen_row]:
		main_rows.append(control)
	# 行は常に作って木へ入れ、入口が無い時は隠します。木へ入らないボタンは解放されず残るため、行ごと扱います。
	keys_button = Style.button("キー設定")
	keys_button.pressed.connect(open_keys)
	keys_row = HBoxContainer.new()
	keys_row.add_child(keys_button)
	keys_row.visible = keys_enabled
	add_child(keys_row)
	var row := HBoxContainer.new()
	add_child(row)
	reset_button = Style.button("はじめの設定に戻す")
	reset_button.pressed.connect(reset_requested.emit)
	save_button = Style.button("保存してもどる")
	save_button.pressed.connect(save_requested.emit)
	cancel_button = Style.button("やめる  [Esc]")
	cancel_button.pressed.connect(cancel_requested.emit)
	for button in [reset_button, save_button, cancel_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	main_rows.append(row)
	key_view = KeySettingsView.new()
	key_view.assign_requested.connect(key_assign_requested.emit)
	key_view.reset_requested.connect(keys_reset_requested.emit)
	key_view.back_requested.connect(close_keys)
	add_child(key_view)
	status = _message_label()
	add_child(status)
	main_rows.append(status)
	var controls: Array[Control] = [volume_slider, screen_button]
	if keys_enabled:
		controls.append(keys_button)
	controls.append_array([reset_button, save_button, cancel_button])
	Style.cycle_focus(controls)


# {
#   責務: [_message_label: 知らせと結果欄に使う、補助色で折り返す空の文字欄を作ります]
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
#   責務: [_volume_row: 音量の見出し・0〜100のスライダー・数値を一行に並べます]
#   処理: [
#     1: 見出しとスライダーを作り、スライダーの値の変化を音量の通知へ接続します
#     2: 枠の色を白黒テーマに合わせ、数値を右に置きます
#   ]
#   引数: []
#   戻り値: [result: 作成した一行のHBoxContainer]
# }
func _volume_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "音量"
	row.add_child(label)
	volume_slider = HSlider.new()
	volume_slider.min_value = 0
	volume_slider.max_value = 100
	volume_slider.step = 1
	volume_slider.custom_minimum_size = Vector2(300, 16)
	volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_slider.add_theme_stylebox_override("slider", Style.frame(Style.MUTED, 1, 2))
	volume_slider.add_theme_stylebox_override("grabber_area", Style.frame(Style.PAPER, 1, 2))
	volume_slider.add_theme_stylebox_override("grabber_area_highlight", Style.frame(Style.PAPER, 1, 2))
	volume_slider.value_changed.connect(_on_volume_changed)
	row.add_child(volume_slider)
	volume_value = Label.new()
	volume_value.custom_minimum_size = Vector2(48, 0)
	volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(volume_value)
	return row


# {
#   責務: [_screen_row: 画面の見出しと、ウィンドウと全画面を切り替えるボタンを一行に並べます]
#   処理: [
#     1: 見出しと切替ボタンを作ります
#     2: 切替ボタンの押下を画面の切替処理へ接続します
#   ]
#   引数: []
#   戻り値: [result: 作成した一行のHBoxContainer]
# }
func _screen_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "画面"
	row.add_child(label)
	screen_button = Style.button("ウィンドウ")
	screen_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen_button.pressed.connect(_on_screen_pressed)
	row.add_child(screen_button)
	return row


# {
#   責務: [show_settings: 呼出元が渡した設定を、音量・画面の表示へ反映します。通知は出しません]
#   処理: [
#     1: 音量のスライダーと数値を、通知を出さずに設定値へ合わせます
#     2: 画面の表示名を設定値へ合わせます
#   ]
#   引数: [settings: 表示する設定（Dictionary）]
#   戻り値: [result: なし]
# }
func show_settings(settings: Dictionary) -> void:
	var volume := int(settings.get("volume", 100))
	# 取消や既定値では通知を出さず、表示だけを戻します（通知で反映を二重に行わないため）。
	volume_slider.set_value_no_signal(volume)
	volume_value.text = str(volume)
	screen = str(settings.get("screen", "window"))
	_refresh_screen_text()
	bindings = settings.get("keys", KeyBindings.defaults())
	key_view.show_bindings(bindings)


# {
#   責務: [show_notice: 設定を読めなかった時の知らせを表示します。空文字なら隠します]
#   処理: [1: 文字を設定し、空かどうかで表示を切り替えます]
#   引数: [text: 表示する知らせ（String）]
#   戻り値: [result: なし]
# }
func show_notice(text: String) -> void:
	notice.text = text
	notice.visible = not text.is_empty()


# {
#   責務: [show_status: 保存の失敗などの理由を結果欄に表示します。空文字なら隠します]
#   処理: [1: 文字を設定し、空かどうかで表示を切り替えます]
#   引数: [text: 表示する理由（String）]
#   戻り値: [result: なし]
# }
func show_status(text: String) -> void:
	status.text = text
	status.visible = not text.is_empty()


# {
#   責務: [focus_first: 設定画面を開いた時の最初のフォーカスを音量のスライダーに置きます]
#   処理: [1: 次のフレームでスライダーへフォーカスを移します（表示の切替の後に行うため）]
#   引数: []
#   戻り値: [result: なし]
# }
func focus_first() -> void:
	volume_slider.grab_focus.call_deferred()


# {
#   責務: [handle_key: キー設定の一覧を開いている時は一覧へ渡し、それ以外ではスライダーにフォーカスがある時の左右キーを、音量の変更として処理します]
#   処理: [
#     1: 一覧を開いている時は、一覧のキー待ち・Escの処理へ渡し、その結果を返します
#     2: スライダーにフォーカスが無い時や左右以外のキーは処理しません
#     3: 左は音量を下げ、右は上げます。0〜100の範囲に収め、変更をスライダーへ反映します（通知はvalue_changedから出ます）
#   ]
#   引数: [event: 設定画面へ届いたキー入力（InputEventKey）]
#   戻り値: [result: このキーを処理した場合はtrue（bool）]
# }
func handle_key(event: InputEventKey) -> bool:
	if key_view.visible:
		return key_view.handle_key(event)
	if not event.pressed or not volume_slider.has_focus():
		return false
	var step := 0
	if event.physical_keycode == KEY_LEFT:
		step = -KEY_STEP
	elif event.physical_keycode == KEY_RIGHT:
		step = KEY_STEP
	else:
		return false
	# 押し続けによる繰り返しも、範囲の端で止まるように収めます。
	volume_slider.value = clampf(volume_slider.value + step, volume_slider.min_value, volume_slider.max_value)
	return true


# {
#   責務: [open_keys: キー設定の一覧を開き、設定の行を隠して今の割当を表示します。キーの入口を持つ設定画面だけで使います]
#   処理: [
#     1: 設定の行を隠します
#     2: 今の割当を一覧へ反映し、一覧を表示して先頭の操作へフォーカスを置きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func open_keys() -> void:
	for row in main_rows:
		row.visible = false
	keys_row.visible = false
	key_view.show_bindings(bindings)
	key_view.visible = true
	key_view.focus_first()


# {
#   責務: [close_keys: キー設定の一覧を閉じて、設定の行を元に戻します。キー待ちがあれば終えますが、割当は変えません]
#   処理: [
#     1: 一覧を隠し、待ちを終えます
#     2: 設定の行を表示し、知らせと結果欄は中身がある時だけ出します
#     3: キー設定のボタンへフォーカスを戻します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func close_keys() -> void:
	key_view.cancel_wait()
	key_view.visible = false
	for row in main_rows:
		row.visible = true
	keys_row.visible = keys_enabled
	notice.visible = not notice.text.is_empty()
	status.visible = not status.text.is_empty()
	keys_button.grab_focus.call_deferred()


# {
#   責務: [show_keys_result: キーの割当を変えた後に、一覧の表示と結果の文を更新します]
#   処理: [
#     1: 受け取った割当を保持し、一覧の文字へ反映します
#     2: 結果の文（入れ替え・拒否の理由など）を一覧の結果欄に出します
#   ]
#   引数: [
#     new_bindings: 変更後の割当（Dictionary）
#     message: 利用者へ見せる結果の文（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func show_keys_result(new_bindings: Dictionary, message: String) -> void:
	bindings = new_bindings
	key_view.show_bindings(bindings)
	key_view.show_result(message)


# {
#   責務: [_on_volume_changed: スライダーの値の変化を、0〜100の整数の音量通知として送ります]
#   処理: [
#     1: 値を整数へ直して数値表示を更新します
#     2: 音量の変更を通知します（ファイルやAudioServerには触れません）
#   ]
#   引数: [value: スライダーの新しい値（float）]
#   戻り値: [result: なし]
# }
func _on_volume_changed(value: float) -> void:
	var volume := int(value)
	volume_value.text = str(volume)
	volume_changed.emit(volume)


# {
#   責務: [_on_screen_pressed: 画面の切替ボタンの押下で、ウィンドウと全画面を入れ替えて通知します]
#   処理: [
#     1: 現在の画面の反対を選びます
#     2: 表示名を更新し、画面の変更を通知します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_screen_pressed() -> void:
	screen = "fullscreen" if screen == "window" else "window"
	_refresh_screen_text()
	screen_changed.emit(screen)


# {
#   責務: [_refresh_screen_text: 画面の切替ボタンの文字を、現在の画面の名前へ合わせます]
#   処理: [1: window は「ウィンドウ」、fullscreen は「全画面」として表示します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_screen_text() -> void:
	screen_button.text = "全画面" if screen == "fullscreen" else "ウィンドウ"
