# {
#   責務: [title_view: タイトル画面の「つづきから・はじめから・せってい・おわる」とセーブ選択・セーブ名入力・設定を白黒の枠で表示し、利用者の選択をシグナルで返します。保存やセーブ名の検査は行いません]
#   フィールド: [
#     logo: ゲーム名を48pxで表示するLabel
#     home: つづきから・はじめから・せってい・おわるを並べる最初の操作枠
#     profiles: 保存済みセーブの一覧と決定ボタンを持つ操作枠
#     new_game: 新しいセーブ名を入力する操作枠
#     settings_panel: 音量・画面などの設定を表示する操作枠
#     settings_view: 設定画面の部品（SettingsView）
#     message: 選択結果や拒否理由を補助色で表示するLabel
#     continue_button: セーブ一覧を開くボタン。セーブがない場合は無効です
#     new_button: セーブ名入力を開くボタン
#     settings_button: 設定画面を開くボタン
#     quit_button: ゲームの終了を要求するボタン
#     profile_list: 保存済みセーブ名を選ぶItemList
#     name_input: 新しいセーブ名を入力するLineEdit
#     start_button: 一覧で選んだセーブで冒険を再開するボタン
#     create_button: 入力したセーブ名で新しい冒険を始めるボタン
#     recovery: 壊れたセーブを直前の記録から再開するかを確認する操作枠
#     recovery_text: 壊れたセーブの名前、置き換わった日時の前に保存した記録であること、戻る範囲を表示するLabel
#     recover_button: 直前の記録から再開を要求するボタン
#     recovery_back: 復旧の確認を取り消して一覧へ戻るボタン。最初のフォーカス先です
#     recovery_name: 復旧の確認中のセーブ名（String）
#     page: 表示中の操作枠の名前。home・profiles・new・recovery・settingsのいずれかです
#     backdrop: 夜の丘の背景（TitleBackdrop）。最初の子として全面に置き、クリックとフォーカスを受け取りません
#     images: 種族の絵を読む窓口（ContentImages）。背景のキャラクターに使います。nullなら絵を描きません
#   ]
# }
extends Control

const Style = preload("res://ui/pixel_theme.gd")
const SettingsView = preload("res://ui/settings_view.gd")
const TitleBackdrop = preload("res://ui/title_backdrop.gd")
signal continue_requested(name: String)
signal new_requested(name: String)
signal recover_requested(name: String)
signal quit_requested
signal settings_requested
signal settings_volume_changed(volume: int)
signal settings_screen_changed(screen: String)
signal settings_save_requested
signal settings_cancel_requested
signal settings_reset_requested
signal settings_key_assign_requested(action: String, keycode: int)
signal settings_keys_reset_requested
var logo: Label
var home: PanelContainer
var profiles: PanelContainer
var new_game: PanelContainer
var settings_panel: PanelContainer
var settings_view: SettingsView
var recovery: PanelContainer
var message: Label
var continue_button: Button
var new_button: Button
var settings_button: Button
var quit_button: Button
var profile_list: ItemList
var name_input: LineEdit
var start_button: Button
var create_button: Button
var recovery_text: Label
var recover_button: Button
var recovery_back: Button
var recovery_name := ""
var page := "home"
var backdrop: Control
var images: RefCounted


# {
#   責務: [_ready: 夜の丘の背景を最初の子として全面に置き、ゲーム名・五つの操作枠（ホーム・セーブ一覧・セーブ名入力・復旧・設定）・結果欄を960×540の基準画面へ配置し、最初の操作枠を表示します]
#   処理: [
#     1: 背景を最初の子として置き、種族の絵を渡します
#     2: 画面全体へ広げ、ゲーム名と補助の見出しを上部中央へ置きます
#     3: 最初の操作枠・セーブ一覧・セーブ名入力・復旧・設定の枠を同じ位置へ作ります
#     4: 結果欄を下部へ置き、最初の操作枠を表示します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 背景は全面の最初の子にし、後から置く題字・パネル・結果欄がその上に重なるようにします。
	backdrop = TitleBackdrop.new()
	add_child(backdrop)
	backdrop.setup(images)
	# ゲーム名は16pxの字形の3倍で描き、ドット絵と同じ格子に揃えます。
	logo = Label.new()
	logo.text = "KADOKA QUEST"
	logo.add_theme_font_size_override("font_size", 48)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 題字の影は同じ文字を右下へ3px（格子1つ分）ずらして描き、暗い色で1段の影にします。
	logo.add_theme_color_override("font_shadow_color", Color("#000000"))
	logo.add_theme_constant_override("shadow_offset_x", 3)
	logo.add_theme_constant_override("shadow_offset_y", 3)
	add_child(logo)
	logo.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	logo.offset_left = -300
	logo.offset_right = 300
	logo.offset_top = 64
	logo.offset_bottom = 128
	var subtitle := Label.new()
	subtitle.text = "かどかクエスト"
	subtitle.add_theme_color_override("font_color", Style.MUTED)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(subtitle)
	subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	subtitle.offset_left = -300
	subtitle.offset_right = 300
	subtitle.offset_top = 132
	subtitle.offset_bottom = 156
	_build_home()
	_build_profiles()
	_build_new_game()
	_build_recovery()
	_build_settings()
	# 結果欄は操作説明と拒否理由だけを表示し、保存先のパスなど開発用情報は出しません。
	message = Label.new()
	message.add_theme_color_override("font_color", Style.MUTED)
	# 結果欄は丘の上にも重なるため、黒い1格子の縁取りで文字を読めるようにします。
	message.add_theme_color_override("font_outline_color", Style.INK)
	message.add_theme_constant_override("outline_size", 3)
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(message)
	message.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	message.offset_left = 40
	message.offset_right = -40
	message.offset_top = -64
	message.offset_bottom = -16
	open_page("home")


# {
#   責務: [_build_home: つづきから・はじめから・せってい・おわるの四つのボタンを持つ最初の操作枠を作ります]
#   処理: [
#     1: 中央の枠へ四つのボタンを縦に並べ、押下時の画面切替と終了要求を接続します
#     2: フォーカスの循環は、押せるボタンだけで作ります
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_home() -> void:
	home = _centered_panel(360, 0)
	var column := VBoxContainer.new()
	home.add_child(column)
	continue_button = Style.button("つづきから")
	continue_button.pressed.connect(func(): open_page("profiles"))
	new_button = Style.button("はじめから")
	new_button.pressed.connect(func(): open_page("new"))
	settings_button = Style.button("せってい")
	settings_button.pressed.connect(func(): settings_requested.emit())
	quit_button = Style.button("おわる")
	quit_button.pressed.connect(func(): quit_requested.emit())
	for button in [continue_button, new_button, settings_button, quit_button]:
		column.add_child(button)
	_cycle_home()


# {
#   責務: [_cycle_home: 最初の操作枠のうち押せるボタンだけで、Tabと矢印のフォーカス循環を作り直します]
#   処理: [
#     1: 無効なボタン（セーブが無い時のつづきから）を循環から外します
#     2: 残ったボタンを順番どおりに循環させます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _cycle_home() -> void:
	# 押せないボタン（セーブが無い時のつづきから）を循環に入れると、Tabでフォーカスが止まるため外します。
	var controls: Array[Control] = []
	for button: Button in [continue_button, new_button, settings_button, quit_button]:
		if not button.disabled:
			controls.append(button)
	Style.cycle_focus(controls)


# {
#   責務: [_build_profiles: 保存済みセーブの一覧と「この冒険をはじめる・もどる」を持つ操作枠を作ります]
#   処理: [
#     1: 見出し・セーブ一覧・二つのボタンを縦に並べます
#     2: 一覧のダブルクリックまたはEnterと決定ボタンを、選択中のセーブでの開始要求へ接続します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_profiles() -> void:
	profiles = _centered_panel(520, 260)
	var column := VBoxContainer.new()
	profiles.add_child(column)
	var heading := Label.new()
	heading.text = "つづける冒険を選んでください"
	column.add_child(heading)
	profile_list = ItemList.new()
	profile_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile_list.item_activated.connect(func(_index: int): request_continue())
	column.add_child(profile_list)
	var row := HBoxContainer.new()
	column.add_child(row)
	start_button = Style.button("この冒険をはじめる")
	start_button.pressed.connect(request_continue)
	var back := Style.button("もどる  [Esc]")
	back.pressed.connect(func(): open_page("home"))
	for button in [start_button, back]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	Style.cycle_focus([profile_list, start_button, back])


# {
#   責務: [_build_new_game: 新しいセーブ名の入力欄と「はじめる・もどる」を持つ操作枠を作ります]
#   処理: [
#     1: 見出し・名前入力欄・二つのボタンを縦に並べます
#     2: 入力欄のEnterと決定ボタンを、入力したセーブ名での新規開始要求へ接続します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_new_game() -> void:
	new_game = _centered_panel(520, 0)
	var column := VBoxContainer.new()
	new_game.add_child(column)
	var heading := Label.new()
	heading.text = "新しい冒険のセーブ名を入力してください"
	column.add_child(heading)
	name_input = LineEdit.new()
	name_input.placeholder_text = "セーブ名（40文字まで）"
	name_input.max_length = 40
	name_input.text_submitted.connect(func(_text: String): request_new())
	column.add_child(name_input)
	var row := HBoxContainer.new()
	column.add_child(row)
	create_button = Style.button("はじめる")
	create_button.pressed.connect(request_new)
	var back := Style.button("もどる  [Esc]")
	back.pressed.connect(func(): open_page("home"))
	for button in [create_button, back]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	Style.cycle_focus([name_input, create_button, back])


# {
#   責務: [_build_recovery: 壊れたセーブの説明と「この記録から再開する・もどる」を持つ復旧の操作枠を作ります]
#   処理: [
#     1: 説明の折返し表示と、再開・もどるの二つのボタンを縦に並べます
#     2: 再開ボタンは確認中のセーブ名で復旧要求を通知し、もどるは一覧へ戻します。最初のフォーカスはもどるに置きます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_recovery() -> void:
	recovery = _centered_panel(520, 0)
	var column := VBoxContainer.new()
	recovery.add_child(column)
	recovery_text = Label.new()
	recovery_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(recovery_text)
	var row := HBoxContainer.new()
	column.add_child(row)
	recover_button = Style.button("この記録から再開する")
	recover_button.pressed.connect(func(): recover_requested.emit(recovery_name))
	recovery_back = Style.button("もどる  [Esc]")
	recovery_back.pressed.connect(func(): open_page("profiles"))
	for button in [recovery_back, recover_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	Style.cycle_focus([recovery_back, recover_button])


# {
#   責務: [_build_settings: 設定画面を中央の枠に作り、設定部品の通知を設定画面の要求シグナルへ中継します]
#   処理: [
#     1: 幅520の枠を作り、キー設定の入口を持つ設定部品を入れます（タイトルだけが入口を出します）
#     2: 音量・画面の変更、保存・既定値・やめ、キー割当の変更と既定への要求を、同じ名前の要求シグナルへ接続します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_settings() -> void:
	settings_panel = _centered_panel(520, 0)
	settings_view = SettingsView.new()
	# 入口は部品が作られる前に決めます。ゲーム中の設定は別の接続を後で行うため、ここでは出しません。
	settings_view.keys_enabled = true
	settings_panel.add_child(settings_view)
	# 設定部品の通知はタイトル画面の要求として外へ渡します。部品はファイルや音声に直接触れないためです。
	settings_view.volume_changed.connect(settings_volume_changed.emit)
	settings_view.screen_changed.connect(settings_screen_changed.emit)
	settings_view.save_requested.connect(settings_save_requested.emit)
	settings_view.cancel_requested.connect(settings_cancel_requested.emit)
	settings_view.reset_requested.connect(settings_reset_requested.emit)
	settings_view.key_assign_requested.connect(settings_key_assign_requested.emit)
	settings_view.keys_reset_requested.connect(settings_keys_reset_requested.emit)


# {
#   責務: [_centered_panel: ゲーム名の下へ、指定した幅の黒地白枠の操作枠を中央揃えで作ります]
#   処理: [1: PanelContainerを中央基準で配置し、高さ0の指定では内容に合わせて下へ伸ばします]
#   引数: [
#     width: 操作枠の幅の画素数
#     height: 操作枠の高さの画素数。0の場合は中身の最小の高さに合わせます
#   ]
#   戻り値: [result: 親へ追加済みで非表示の操作枠（PanelContainer）]
# }
func _centered_panel(width: int, height: int) -> PanelContainer:
	# 枠の上端を見出しの下へ固定し、高さの違う三枠でもゲーム名と重ならないようにします。
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.offset_left = -width / 2
	panel.offset_right = width / 2
	panel.offset_top = 188
	panel.offset_bottom = 188 + height
	panel.hide()
	return panel


# {
#   責務: [show_profiles: 呼出元が読んだセーブ名を一覧へ表示し、セーブがない場合は「つづきから」を無効にします]
#   処理: [
#     1: セーブ名を一覧へ入れ直し、先頭を選択します
#     2: セーブの有無で「つづきから」の有効状態を切り替え、フォーカスの循環と表示中の枠のフォーカスを選び直します
#   ]
#   引数: [names: 保存先から読んだセーブ名の一覧（Array）]
#   戻り値: [result: なし]
# }
func show_profiles(names: Array) -> void:
	profile_list.clear()
	for name in names:
		profile_list.add_item(str(name))
	if profile_list.item_count > 0:
		profile_list.select(0)
	# 開けるセーブがないときは、押しても空の一覧になる操作を選ばせません。
	continue_button.disabled = profile_list.item_count == 0
	continue_button.focus_mode = Control.FOCUS_NONE if continue_button.disabled else Control.FOCUS_ALL
	_cycle_home()
	open_page(page)


# {
#   責務: [show_recovery: 壊れたセーブの名前と、次の保存で置き換わった日時より前に保存した記録があることを復旧の操作枠へ表示し、その枠を開きます]
#   処理: [
#     1: 確認中のセーブ名を保持し、戻る範囲と置き換わった日時を含む説明文を設定します
#     2: 復旧の操作枠を表示し、最初のフォーカスをもどるへ置きます
#   ]
#   引数: [
#     name: 壊れたセーブの名前（String）
#     replaced_text: 世代が次の保存で置き換わった時刻を表示用に整えた文字列（String）
#   ]
#   戻り値: [result: なし]
# }
func show_recovery(name: String, replaced_text: String) -> void:
	recovery_name = name
	recovery_text.text = (
		"「%s」のセーブが壊れていて開けません。\n%sより前に保存した記録から再開できます。\n戻るのは現在地・パーティ・進行です。所持品と仲間の記録は、今のままです。" % [name, replaced_text]
	)
	open_page("recovery")


# {
#   責務: [show_message: 選択結果やセーブ名の拒否理由を結果欄へ表示します]
#   処理: [1: 与えられた説明文を結果欄へ設定します]
#   引数: [text: 利用者へ表示する説明文]
#   戻り値: [result: なし]
# }
func show_message(text: String) -> void:
	message.text = text


# {
#   責務: [open_page: home・profiles・new・recovery・settingsのうち指定した操作枠だけを表示し、その枠の最初の操作へフォーカスを移します]
#   処理: [
#     1: 指定外の操作枠を隠し、指定した枠を表示します
#     2: 枠ごとの最初の操作へフォーカスし、操作説明を結果欄へ表示します
#   ]
#   引数: [name: 表示する操作枠の名前。home・profiles・new・recovery・settingsのいずれかです]
#   戻り値: [result: なし]
# }
func open_page(name: String) -> void:
	page = name
	home.visible = name == "home"
	profiles.visible = name == "profiles"
	new_game.visible = name == "new"
	recovery.visible = name == "recovery"
	settings_panel.visible = name == "settings"
	match name:
		"recovery":
			# 壊れたセーブは既定で戻る側を選び、誤って再開を押さないようにします。
			recovery_back.grab_focus.call_deferred()
			show_message("矢印 / Tab で選び、Enter で決定してください。Esc でもどります。")
		"home":
			# セーブがなければ「はじめから」を最初の選択にし、無効なボタンへフォーカスを置きません。
			var first: Button = new_button if continue_button.disabled else continue_button
			first.grab_focus.call_deferred()
			show_message("矢印 / Tab で選び、Enter で決定してください。")
		"profiles":
			profile_list.grab_focus.call_deferred()
			show_message("矢印で冒険を選び、Enter で再開してください。Esc でもどります。")
		"new":
			name_input.clear()
			name_input.grab_focus.call_deferred()
			show_message("セーブ名を入力して Enter を押してください。Esc でもどります。")
		"settings":
			settings_view.focus_first()
			show_message("矢印で音量を変え、Tab で選び、Enter で決定してください。Esc でやめます。")


# {
#   責務: [request_continue: 一覧で選択中のセーブ名で冒険の再開を要求します]
#   処理: [1: 選択がない場合は理由を表示し、選択がある場合だけセーブ名を通知します]
#   引数: []
#   戻り値: [result: なし]
# }
func request_continue() -> void:
	var selected := profile_list.get_selected_items()
	if selected.is_empty():
		show_message("つづける冒険を選んでください。")
		return
	continue_requested.emit(profile_list.get_item_text(selected[0]))


# {
#   責務: [request_new: 入力欄のセーブ名で新しい冒険の開始を要求します。名前の検査は呼出元が行います]
#   処理: [1: 入力欄の文字列をそのまま通知します]
#   引数: []
#   戻り値: [result: なし]
# }
func request_new() -> void:
	# 前後の空白も含めて通知し、保存先の名前検査で理由付きの拒否を表示させます。
	new_requested.emit(name_input.text)


# {
#   責務: [handle_key: タイトル画面のキー入力を処理します。Escは復旧の確認からセーブ一覧へ、設定画面からは「やめる」と同じ要求へ、その他の操作枠からは最初の操作枠へ戻します]
#   処理: [
#     1: 設定画面では、Escを「やめる」の要求にし、左右キーは音量の変更へ渡します
#     2: 最初の操作枠を表示中なら何もしません
#     3: 復旧の確認を表示中ならセーブ一覧へ、それ以外の操作枠ならhomeへ切り替えます
#   ]
#   引数: [event: タイトル画面へ届いたキー入力（InputEventKey）]
#   戻り値: [result: このキーをタイトル画面で処理した場合はtrue]
# }
func handle_key(event: InputEventKey) -> bool:
	if page == "settings":
		# 先に設定部品へ渡します。キー一覧を開いている時やキー待ちの時は、Escもそこで処理されるため、やめるにはなりません。
		if settings_view.handle_key(event):
			return true
		# 設定を元に戻すのは申込み先（アプリケーション）の仕事なので、ここではやめるの要求だけを出します。
		if event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
			settings_cancel_requested.emit()
			return true
		return false
	if not event.pressed or event.echo or event.physical_keycode != KEY_ESCAPE or page == "home":
		return false
	# 壊れたセーブの確認は一覧から開いたものなので、Escも一覧へ戻します。
	open_page("profiles" if page == "recovery" else "home")
	return true
