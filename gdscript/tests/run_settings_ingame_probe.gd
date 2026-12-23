# {
#   責務: [run_settings_ingame_probe: ゲーム中のフィールド画面の設定画面を実シーンでキー入力により操作し、開く・変える・保存・やめる・Esc・既定値・背面の遮断・壊れた設定・保存失敗・遊んでいる間に壊れた・消えた設定での取消しを検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧（PackedStringArray）
#     steps: 到達した手順の名前の一覧（PackedStringArray）。Python側で完走を照合します
#     current_step: 検査中の手順名（String）。時間切れの報告に使います
#     finished: 結果を出力済みかどうか（bool）。二重に出力しないために使います
#     field: 検査対象のフィールド画面（フィールド画面の値。型は付けません）
#   ]
# }
extends SceneTree

const KeyBindings = preload("res://engine/key_bindings.gd")
const SettingsStore = preload("res://data/settings_store.gd")
const SettingsSession = preload("res://application/settings_session.gd")
const Contract = preload("res://engine/settings_contract.gd")
const FieldScene = preload("res://scenes/field.tscn")
const PixelTheme = preload("res://ui/pixel_theme.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const TIMEOUT_SECONDS := 150.0
const NOTICE := "設定を読めなかったため、はじめの設定を使っています"
const SENTINEL := "検査用の結果欄"
const PROFILE := "設定画面検査"
const MENU_SETTINGS_INDEX := 4
var failures: PackedStringArray = []
var steps: PackedStringArray = []
var current_step := "開始前"
var finished := false
var field


# {
#   責務: [_initialize: 検査本体と時間切れの監視を初期化後に予約します]
#   処理: [
#     1: 検査本体を遅延実行します
#     2: 時間切れの監視を開始し、止まった時に失敗として終わらせます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()
	create_timer(TIMEOUT_SECONDS).timeout.connect(_on_timeout)


# {
#   責務: [_on_timeout: 時間切れの時に、止まった手順名を失敗として記録して終了します]
#   処理: [
#     1: 止まった手順名を失敗一覧へ入れます
#     2: 結果を出力して終了コード1で終わります
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_timeout() -> void:
	failures.append("時間切れで途中終了: " + current_step)
	_finish()


# {
#   責務: [_run: 保存先と設定の保存先を確かめ、検査区分に応じて設定画面の手順を実行し、結果を出力します]
#   処理: [
#     1: 設定と保存の保存先が絶対パスか確かめます。違えば何も書かずに失敗として終わります
#     2: 区分を読み、対応する検査を実行します。区分が不明なら失敗にします
#     3: 結果を出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	# 絶対パス以外では利用者の本物の設定やセーブを書き換えるおそれがあるため、何も書かずに止めます。
	var configured := OS.get_environment(SettingsStore.SETTINGS_ENV)
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")
	if not configured.is_absolute_path() or not save_root.is_absolute_path():
		failures.append("KADOKA_GDSCRIPT_SETTINGS_PATHとKADOKA_GDSCRIPT_SAVE_ROOTには絶対パスを指定してください（未設定のため中止しました）")
		_finish()
		return
	root.size = Vector2i(960, 540)
	PixelTheme.ensure_gamepad_actions()
	var arguments := OS.get_cmdline_user_args()
	var mode: String = arguments[0] if arguments.size() == 1 else ""
	match mode:
		"journey":
			await _journey()
		"leak":
			await _leak()
		"gamepad":
			await _gamepad()
		"save_fail":
			await _save_fail()
		"broken":
			await _broken()
		"zero_broken":
			await _zero_broken()
		"zero_deleted":
			await _zero_deleted()
		_:
			failures.append("検査区分が不明: " + mode)
	_finish()


# {
#   責務: [_finish: 手順の結果をBase64のJSONで一度だけ出力し、失敗の有無で終了コードを決めます]
#   処理: [
#     1: 出力済みなら何もしません
#     2: 到達した手順と失敗の一覧をJSONにしてBase64で出力します
#     3: 失敗がなければ0、あれば1で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _finish() -> void:
	if finished:
		return
	finished = true
	var payload := {"ok": failures.is_empty(), "steps": steps, "failures": failures}
	print("KADOKA_SETTINGS_INGAME_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(payload)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を失敗一覧へ記録します]
#   処理: [1: 条件が偽なら説明を一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append("%s: %s" % [current_step, message])


# {
#   責務: [_mark: 手順の開始を記録します]
#   処理: [1: 手順名を現在の手順として保存し、到達した一覧へ追加します]
#   引数: [name: 手順名（String）]
#   戻り値: [result: なし（void）]
# }
func _mark(name: String) -> void:
	current_step = name
	steps.append(name)


# {
#   責務: [_frames: 指定したフレーム数だけ待ち、表示とフォーカスの反映を進めます]
#   処理: [1: process_frameを指定回数待ちます]
#   引数: [count: 待つフレーム数（int）]
#   戻り値: [result: なし（void）]
# }
func _frames(count: int) -> void:
	for index in count:
		await process_frame


# {
#   責務: [_send_key: キーの押下または離しを、入力としてフィールド画面へ届けます]
#   処理: [
#     1: キーの入力イベントを作り、押下・離し・繰り返しの別を設定します
#     2: 入力を渡し、押下状態の反映を待ちません（呼出元が待ちます）
#   ]
#   引数: [
#     keycode: 送るキー（Key）
#     pressed: 押下なら true（bool）
#     echo: キーリピートの入力なら true（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _send_key(keycode: int, pressed: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)


# {
#   責務: [_tap: キーを押して離し、入力を処理させます]
#   処理: [
#     1: 押下と離しを順に送ります
#     2: それぞれ二フレーム待って処理させます
#   ]
#   引数: [keycode: 送るキー（Key）]
#   戻り値: [result: なし（void）]
# }
func _tap(keycode: int) -> void:
	for pressed in [true, false]:
		_send_key(keycode, pressed)
		await _frames(2)


# {
#   責務: [_pad_cancel: ゲームパッドのBボタン（取消）を押して離し、入力を処理させます]
#   処理: [
#     1: Bボタンの押下と離しを順に送ります
#     2: それぞれ二フレーム待って処理させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _pad_cancel() -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = JOY_BUTTON_B
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(2)


# {
#   責務: [_start_field: 検査用のセーブ名でフィールド画面を作り、現在の画面にします]
#   処理: [
#     1: フィールド画面を作り、セーブ名を画面の準備前に設定します
#     2: 現在の画面として追加し、配置が落ち着くまで待ちます
#   ]
#   引数: []
#   戻り値: [result: 作成したフィールド画面（Variant）]
# }
func _start_field():
	var instance = FieldScene.instantiate()
	instance.profile_name = PROFILE
	root.add_child(instance)
	current_scene = instance
	field = instance
	await _frames(5)
	return instance


# {
#   責務: [_open_settings: メニューをEscで開き、Tabで「せってい」へ移してEnterで設定画面を開きます]
#   処理: [
#     1: Escでメニューを開き、先頭の操作へフォーカスが来るまで待ちます
#     2: Tabで「せってい」（五番目）へ移り、そのボタンにフォーカスがあることを確かめます
#     3: Enterで開き、音量のスライダーにフォーカスが来るまで待ちます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _open_settings() -> void:
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(field.chrome.menu.visible, "Escでメニューが開く")
	for index in MENU_SETTINGS_INDEX:
		await _tap(KEY_TAB)
	_check(field.chrome.menu_actions[MENU_SETTINGS_INDEX].has_focus(), "Tabで「せってい」に移る")
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(field.settings_panel.visible, "「せってい」で設定画面が開く")
	_check(field.settings_view.volume_slider.has_focus(), "設定画面を開くと音量にフォーカスがある")


# {
#   責務: [_settings_file_bytes: 設定ファイルの内容を読みます。無ければnullを返します]
#   処理: [
#     1: 保存先の設定ファイルが無ければnullを返します
#     2: 内容のバイト列を返します
#   ]
#   引数: []
#   戻り値: [result: 内容のバイト列、無ければnull（PackedByteArray | null）]
# }
func _settings_file_bytes():
	var path := SettingsStore.configured_path()
	if not FileAccess.file_exists(path):
		return null
	return FileAccess.get_file_as_bytes(path)


# {
#   責務: [_save_state_bytes: 検査用プロフィールのstate.jsonの内容を読みます。無ければnullを返します]
#   処理: [
#     1: 保存先の検査用プロフィールのstate.jsonを探します
#     2: 無ければnullを返し、あれば内容のバイト列を返します
#   ]
#   引数: []
#   戻り値: [result: 内容のバイト列、無ければnull（PackedByteArray | null）]
# }
func _save_state_bytes():
	var path := SaveStore.configured_root().path_join(PROFILE).path_join("state.json")
	if not FileAccess.file_exists(path):
		return null
	return FileAccess.get_file_as_bytes(path)


# {
#   責務: [_read_settings: 設定ファイルを読み、JSONとして解釈します。無い・壊れている時はnullを返します]
#   処理: [
#     1: ファイルが無ければnullを返します
#     2: 文字列をJSONとして解釈し、音量を整数へ揃えて返します
#   ]
#   引数: []
#   戻り値: [result: 解釈した値（Variant）]
# }
func _read_settings():
	var path := SettingsStore.configured_path()
	if not FileAccess.file_exists(path):
		return null
	var value = JSON.parse_string(FileAccess.get_file_as_string(path))
	if value is Dictionary and value.has("volume"):
		value["volume"] = int(value["volume"])
	return value


# {
#   責務: [_bus_db: マスターバスの現在のdB値を返します]
#   処理: [1: マスターバスの番号を求めてdB値を読みます]
#   引数: []
#   戻り値: [result: マスターバスのdB値（float）]
# }
func _bus_db() -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))


# {
#   責務: [_check_volume: 設定画面の表示・設定の音量・マスターバスの音量が期待どおりかを確認します]
#   処理: [
#     1: 設定の音量を確認します
#     2: マスターバスのdB値が音量から変換した値と一致するかを確認します
#   ]
#   引数: [
#     volume: 期待する音量（int）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_volume(volume: int, message: String) -> void:
	_check(
		field.settings_session.settings["volume"] == volume,
		"%s（設定の音量は%sでした）" % [message, str(field.settings_session.settings["volume"])]
	)
	_check(is_equal_approx(_bus_db(), Contract.volume_db(volume)), "%s（バスは%.2fdBでした）" % [message, _bus_db()])


# {
#   責務: [_walk_key: 歩ける向きのキーを探し、押し続けて位置が変わったものを返します。探索が動くことの対照に使います]
#   処理: [
#     1: 上・下・左・右の順に、キーを押し続けて位置を確かめます
#     2: 位置が変わったキーを返します。どれも動かなければ-1を返します
#   ]
#   引数: []
#   戻り値: [result: 歩けたキー（Key）。無ければ-1（int）]
# }
func _walk_key() -> int:
	for key in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		var before := Vector2i(field.session.x, field.session.y)
		_send_key(key, true)
		await _frames(40)
		_send_key(key, false)
		await _frames(2)
		if Vector2i(field.session.x, field.session.y) != before:
			return key
	return -1


# {
#   責務: [_journey: 設定画面をキーボードで開き、変えて保存し、作り直した画面で同じ値になり、Escとやめるで戻ることを検証します]
#   処理: [
#     1: 設定が無い状態でフィールドを開き、メニューから設定画面を開いて既定値とファイルが無いことを確認します
#     2: 左キーで音量を変え、画面を全画面にし、まだファイルを作らないことを確認します
#     3: Tabで保存へ移ってEnterで保存し、閉じた後に結果欄が変わらないこと（Enterが探索へ漏れないこと）と、探索の操作が動くことを確認します
#     4: フィールドを作り直し、保存した値で設定画面が開くことを確認します
#     5: 音量を変えてEscで取消し、ファイルが変わらず、押しっぱなしのEscで二重に閉じないことを確認します
#     6: 既定値に戻すボタンで表示だけ既定値になり、ファイルが変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _journey() -> void:
	_mark("メニューから開く（設定ファイル無し）")
	await _start_field()
	await _open_settings()
	_check(field.settings_session.settings == Contract.defaults(), "ファイルが無い時は既定値")
	_check(not field.settings_view.notice.visible, "ファイルが無い時は知らせを出さない")
	_check(_settings_file_bytes() == null, "開いただけではファイルを作らない")
	_mark("左キーで音量を変え、全画面にする（まだ保存しない）")
	await _tap(KEY_LEFT)
	_check_volume(95, "左キーで音量95")
	await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	_check(field.settings_session.settings["screen"] == "fullscreen", "画面ボタンで全画面になる")
	_check(_settings_file_bytes() == null, "変えただけではファイルを作らない")
	_mark("保存すると閉じ、ファイルに入り、Enterが探索へ漏れない")
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	_check(field.settings_view.save_button.has_focus(), "Tabで保存へ移る")
	field.status.text = SENTINEL
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(not field.settings_panel.visible, "保存に成功すると設定画面を閉じる")
	_check(
		_read_settings() == {"volume": 95, "screen": "fullscreen", "keys": KeyBindings.defaults()},
		"保存した内容がファイルに入る: %s" % str(_read_settings())
	)
	_check(field.status.text == SENTINEL, "閉じた直後のEnterで調べるが動かない（結果欄: %s）" % field.status.text)
	_check(not field.chrome.dialogue.visible, "閉じた直後のEnterで会話が出ない")
	await _tap(KEY_E)
	_check(field.status.text != SENTINEL, "対照: 閉じた後のEで調べると結果欄が変わる")
	_mark("作り直した画面で保存した値が開く")
	field.queue_free()
	await _frames(2)
	await _start_field()
	await _open_settings()
	_check(
		field.settings_session.settings == {"volume": 95, "screen": "fullscreen", "keys": KeyBindings.defaults()},
		"作り直した画面も保存した値で開く"
	)
	_check(field.settings_view.volume_value.text == "95", "設定画面の音量の表示も95")
	_check(not field.settings_view.notice.visible, "正しく保存したファイルでは知らせを出さない")
	_mark("Escで開いた時の値へ戻し、ファイルは変えない")
	var before_bytes = _settings_file_bytes()
	await _tap(KEY_LEFT)
	_check_volume(90, "左キーで音量90")
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(not field.settings_panel.visible, "Escで設定画面を閉じる")
	_check(
		field.settings_session.settings == {"volume": 95, "screen": "fullscreen", "keys": KeyBindings.defaults()},
		"Escで開いた時の値へ戻る"
	)
	_check_volume(95, "Escで音量95へ戻る")
	_check(_settings_file_bytes() == before_bytes, "Escではファイルを変えない")
	_send_key(KEY_ESCAPE, true, true)
	await _frames(3)
	_check(not field.chrome.menu.visible and not field.settings_panel.visible, "押しっぱなしのEscで開き直さない")
	_send_key(KEY_ESCAPE, false)
	await _frames(2)
	_mark("既定値に戻すと表示だけ変わり、ファイルは変わらない")
	await _open_settings()
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	_check(field.settings_view.reset_button.has_focus(), "Tabで既定値のボタンへ移る")
	await _tap(KEY_ENTER)
	_check(field.settings_session.settings == Contract.defaults(), "既定値に戻すと既定値になる")
	_check(field.settings_view.volume_value.text == "100", "既定値に戻すと表示も100")
	_check(_settings_file_bytes() == before_bytes, "既定値に戻しただけではファイルを変えない")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	field.queue_free()
	await _frames(2)


# {
#   責務: [_leak: 設定画面の表示中は、保存・読込・図鑑・探索の移動・時間の進みが止まり、背面へ漏れないことを検証します]
#   処理: [
#     1: 歩ける向きで位置を変え、F5で保存してから、もう一度位置を変えます（対照のため）
#     2: 設定画面を開き、F5・F9・F6・移動キー・時間の進みが背面に作用しないことを確認します
#     3: 結果欄の変化が無いこと（調べるが動かない）と、閉じた後は移動できることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _leak() -> void:
	_mark("設定画面の表示中、背面の保存・読込・移動が動かない")
	await _start_field()
	var key := await _walk_key()
	_check(key != -1, "対照: 設定画面を開く前は移動キーで歩ける")
	await _tap(KEY_F5)
	var saved_bytes = _save_state_bytes()
	_check(saved_bytes != null, "F5で保存できる")
	var saved_position := Vector2i(field.session.x, field.session.y)
	key = await _walk_key()
	var moved_from := Vector2i(field.session.x, field.session.y)
	_check(key != -1 and moved_from != saved_position, "対照: 保存の後に位置を変えられる（F9で戻る位置の確認）")
	await _open_settings()
	_check(field.settings_panel.visible, "設定画面が開いている")
	# F9を先に確かめます。F5を先に押すと、背面で保存されてしまい、F9が戻す位置の対照が崩れるためです。
	await _tap(KEY_F9)
	_check(Vector2i(field.session.x, field.session.y) == moved_from, "設定画面の表示中のF9で位置が戻らない")
	await _tap(KEY_F5)
	_check(_save_state_bytes() == saved_bytes, "設定画面の表示中のF5で保存されない")
	await _tap(KEY_F6)
	_check(not field.roster_view.visible, "設定画面の表示中のF6で台帳が開かない")
	var clock_before: float = field.session.clock_ms
	field.status.text = SENTINEL
	_send_key(key, true)
	await _frames(40)
	_send_key(key, false)
	await _frames(2)
	_check(Vector2i(field.session.x, field.session.y) == moved_from, "設定画面の表示中に移動キーで動かない")
	_check(field.session.clock_ms == clock_before, "設定画面の表示中は住民の時間が進まない")
	await _tap(KEY_E)
	_check(field.status.text == SENTINEL, "設定画面の表示中のEで調べない")
	_check(field.settings_panel.visible, "F5・F9・F6・移動・Eで設定画面は閉じない")
	_mark("閉じた後は探索が動く")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	_check(not field.settings_panel.visible, "Escで閉じる")
	key = await _walk_key()
	_check(key != -1, "閉じた後は移動キーで歩ける")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_gamepad: ゲームパッドのBボタンで設定画面を取消し、開いた時の値へ戻すことを検証します]
#   処理: [
#     1: メニューから設定画面を開き、左キーで音量を変えます
#     2: Bボタンを押して、設定画面が閉じて開いた時の音量へ戻ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _gamepad() -> void:
	_mark("Bボタンで取消し、開いた時の値へ戻す")
	await _start_field()
	await _open_settings()
	await _tap(KEY_LEFT)
	_check_volume(95, "左キーで音量95")
	await _pad_cancel()
	await _frames(3)
	_check(not field.settings_panel.visible, "Bボタンで設定画面を閉じる")
	_check_volume(100, "Bボタンで開いた時の音量100へ戻る")
	_check(_settings_file_bytes() == null, "Bボタンではファイルを作らない")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_save_fail: 保存に失敗した時に設定画面へ残って理由を出し、やめると戻ることを検証します]
#   処理: [
#     1: 存在しないフォルダの下の設定ファイルで起動し、音量を変えて保存を押します
#     2: 画面が閉じず、理由が結果欄に出て、ファイルが作られないことを確認します
#     3: やめるで開いた時の値へ戻ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _save_fail() -> void:
	_mark("保存に失敗すると設定画面に残る")
	await _start_field()
	await _open_settings()
	await _tap(KEY_LEFT)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	_check(field.settings_view.save_button.has_focus(), "Tabで保存へ移る")
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(field.settings_panel.visible, "保存に失敗したら設定画面に残る")
	_check(
		field.settings_view.status.visible and field.settings_view.status.text.contains("保存先のフォルダに書き込めません"),
		"失敗の理由を出す: %s" % field.settings_view.status.text
	)
	_check(_settings_file_bytes() == null, "失敗したファイルは作られない")
	_check_volume(95, "保存に失敗しても画面の値は変えない")
	_mark("やめると開いた時の値へ戻る")
	await _tap(KEY_TAB)
	_check(field.settings_view.cancel_button.has_focus(), "Tabでやめるへ移る")
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(not field.settings_panel.visible, "やめるで設定画面を閉じる")
	_check_volume(100, "やめると音量100へ戻る")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_broken: 壊れた設定で起動し、設定画面で知らせを出し、保存した時だけ正しい内容に置き換わることを検証します]
#   処理: [
#     1: 壊れたJSONの設定ファイルでフィールドを開き、設定画面を開いて知らせを確認します
#     2: 開いただけでは壊れたファイルを変えないことと、Escで閉じられることを確認します
#     3: 保存すると知らせが消え、ファイルが正しい内容になることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _broken() -> void:
	_mark("壊れた設定で知らせを出す")
	await _start_field()
	var before := FileAccess.get_file_as_bytes(SettingsStore.configured_path())
	await _open_settings()
	_check(field.settings_view.notice.visible and field.settings_view.notice.text == NOTICE, "壊れた設定を開くと知らせを出す")
	_check(FileAccess.get_file_as_bytes(SettingsStore.configured_path()) == before, "開いただけでは壊れたファイルを書き換えない")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	_mark("保存すると知らせが消え、正しい内容になる")
	await _open_settings()
	_check(field.settings_view.notice.visible, "もう一度開いても知らせが出る")
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(not field.settings_panel.visible, "保存に成功したら閉じる")
	_check(_read_settings() == {"volume": 100, "screen": "window", "keys": KeyBindings.defaults()}, "壊れていたファイルが正しい内容で置き換わる")
	field.queue_free()
	await _frames(2)
	await _start_field()
	await _open_settings()
	_check(not field.settings_view.notice.visible, "保存後に開くと知らせは出ない")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_write_settings_text: 設定ファイルへ指定の文字列をそのまま書きます。壊れた設定や、音量0の設定を作るために使います]
#   処理: [
#     1: 設定の保存先を開いて書込みます。開けなければ理由を失敗として記録します
#     2: 指定の文字列を書いて閉じます
#   ]
#   引数: [text: 設定ファイルへ書く文字列（String）]
#   戻り値: [result: なし（void）]
# }
func _write_settings_text(text: String) -> void:
	var file := FileAccess.open(SettingsStore.configured_path(), FileAccess.WRITE)
	_check(file != null, "検査用の設定ファイルを書ける")
	if file != null:
		file.store_string(text)
		file.close()


# {
#   責務: [_zero_broken: 音量0で遊んでいる間に設定ファイルが壊れた場合、設定画面を開いて取消すと開く前の音量0へ戻り、壊れたファイルを変えないことを検証します]
#   処理: [
#     1: 音量0の設定を書き、タイトルと同じ経路（SettingsSession.load_and_apply）で反映してからフィールドを開きます
#     2: 設定ファイルを壊してから設定画面を開き、知らせと既定値の100を確認します
#     3: Escで取消し、音量0へ戻ることと、壊れたファイルのバイト列が変わらないことを確認します
#     4: もう一度開いてEscで取消しても、音量0へ戻ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _zero_broken() -> void:
	_mark("音量0で遊んだ後に壊れた設定を開き、取消すと0へ戻る")
	_write_settings_text(JSON.stringify({"volume": 0, "screen": "window"}))
	SettingsSession.new().load_and_apply(SettingsStore.configured_path())
	await _start_field()
	# フィールドの設定はまだ読まれていないため、確かめるのは反映済みのマスターバスの音量だけです。
	_check(is_equal_approx(_bus_db(), Contract.volume_db(0)), "遊んでいる間のバスは音量0（%.2fdB）" % _bus_db())
	_write_settings_text("{ broken")
	var broken_bytes := FileAccess.get_file_as_bytes(SettingsStore.configured_path())
	await _open_settings()
	_check(field.settings_view.notice.visible and field.settings_view.notice.text == NOTICE, "壊れた設定を開くと知らせを出す")
	_check(field.settings_view.volume_value.text == "100", "壊れた設定を開くと画面の音量は既定値の100")
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(not field.settings_panel.visible, "Escで設定画面を閉じる")
	_check_volume(0, "Escで開く前の音量0へ戻る")
	_check(FileAccess.get_file_as_bytes(SettingsStore.configured_path()) == broken_bytes, "取消しでは壊れたファイルを書き換えない")
	_mark("もう一度開いてEscでも音量0へ戻る")
	await _open_settings()
	_check(field.settings_view.notice.visible, "もう一度開いても知らせが出る")
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(not field.settings_panel.visible, "もう一度開いてEscで設定画面を閉じる")
	_check_volume(0, "もう一度開いてEscでも音量0へ戻る")
	_check(FileAccess.get_file_as_bytes(SettingsStore.configured_path()) == broken_bytes, "もう一度取消してもファイルを書き換えない")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_zero_deleted: 音量0で遊んでいる間に設定ファイルが消えた場合、設定画面を開いて取消すと開く前の音量0へ戻り、ファイルを作らないことを検証します]
#   処理: [
#     1: 音量0の設定を書き、タイトルと同じ経路で反映してからフィールドを開きます
#     2: 設定ファイルを消してから設定画面を開き、初回起動と同じく知らせが出ないことを確認します
#     3: Escで取消し、音量0へ戻ることと、ファイルが作られないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _zero_deleted() -> void:
	_mark("音量0で遊んだ後に設定ファイルが消えても、取消すと0へ戻る")
	_write_settings_text(JSON.stringify({"volume": 0, "screen": "window"}))
	SettingsSession.new().load_and_apply(SettingsStore.configured_path())
	await _start_field()
	# フィールドの設定はまだ読まれていないため、確かめるのは反映済みのマスターバスの音量だけです。
	_check(is_equal_approx(_bus_db(), Contract.volume_db(0)), "遊んでいる間のバスは音量0（%.2fdB）" % _bus_db())
	DirAccess.remove_absolute(SettingsStore.configured_path())
	_check(_settings_file_bytes() == null, "設定ファイルを消せた")
	await _open_settings()
	_check(not field.settings_view.notice.visible, "ファイルが無い時は知らせを出さない")
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(not field.settings_panel.visible, "Escで設定画面を閉じる")
	_check_volume(0, "ファイルが消えた後もEscで音量0へ戻る")
	_check(_settings_file_bytes() == null, "取消しではファイルを作らない")
	field.queue_free()
	await _frames(2)
