# {
#   責務: [run_settings_view_probe: タイトルの設定画面を実シーンでキー入力により操作し、開く・変える・保存する・やめる・既定値に戻す・壊れた設定・保存失敗・セーブ切替を検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧（PackedStringArray）
#     steps: 到達した手順の名前の一覧（PackedStringArray）。Python側で完走を照合します
#     current_step: 検査中の手順名（String）。時間切れの報告に使います
#     finished: 結果を出力済みかどうか（bool）。二重に出力しないために使います
#   ]
# }
extends SceneTree

const KeyBindings = preload("res://engine/key_bindings.gd")
const SettingsStore = preload("res://data/settings_store.gd")
const Contract = preload("res://engine/settings_contract.gd")
const TitleScene = preload("res://scenes/title.tscn")
const TIMEOUT_SECONDS := 90.0
const NOTICE := "設定を読めなかったため、はじめの設定を使っています"
var failures: PackedStringArray = []
var steps: PackedStringArray = []
var current_step := "開始前"
var finished := false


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
#   責務: [_run: コマンドライン引数の検査区分に応じて設定画面の手順を実行し、結果を出力します]
#   処理: [
#     1: 設定の保存先が絶対パスか確かめます。未設定・相対パスなら何も書かずに失敗として終わります
#     2: 区分を読み、対応する検査を実行します。区分が不明なら失敗にします
#     3: 結果を出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	# 絶対パス以外（未設定・相対パス）では設定の保存先が利用者の本物のuser://settings.jsonになるため、何も書かずに止めます。
	var configured := OS.get_environment(SettingsStore.SETTINGS_ENV)
	if not configured.is_absolute_path():
		failures.append("%s には絶対パスを指定してください（未設定または相対パスのため、利用者の設定を書き換えないよう中止しました）" % SettingsStore.SETTINGS_ENV)
		_finish()
		return
	root.size = Vector2i(960, 540)
	var arguments := OS.get_cmdline_user_args()
	var mode: String = arguments[0] if arguments.size() == 1 else ""
	match mode:
		"journey":
			await _journey()
		"cancel":
			await _cancel()
		"reset":
			await _reset()
		"broken":
			await _broken()
		"save_fail":
			await _save_fail()
		"read":
			await _read()
		"switch":
			await _switch()
		"keys_journey":
			await _keys_journey()
		"keys_cancel":
			await _keys_cancel()
		"keys_reset":
			await _keys_reset()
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
	print("KADOKA_SETTINGS_VIEW_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(payload)))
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
#   責務: [_key: キーを押して離し、入力をタイトル画面へ届けます]
#   処理: [
#     1: 押下と離しのInputEventKeyを順に送ります
#     2: それぞれ二フレーム待って処理させます
#   ]
#   引数: [keycode: 送るキー（Key）]
#   戻り値: [result: なし（void）]
# }
func _key(keycode: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(2)


# {
#   責務: [_start_title: タイトル画面のシーンを作り、現在の画面として表示します]
#   処理: [
#     1: シーンを作って根に追加し、現在の画面に設定します
#     2: 配置とフォーカスが落ち着くまで待ちます
#   ]
#   引数: []
#   戻り値: [result: 作成したタイトル画面（Variant）]
# }
func _start_title():
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	await _frames(3)
	return title


# {
#   責務: [_bus_db: マスターバスの現在のdB値を返します]
#   処理: [1: マスターバスの番号を求めてdB値を読みます]
#   引数: []
#   戻り値: [result: マスターバスのdB値（float）]
# }
func _bus_db() -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))


# {
#   責務: [_check_volume: 設定の音量と、マスターバスの実際の音量が期待どおりかを確認します]
#   処理: [
#     1: タイトルが保持する設定の音量を確認します
#     2: マスターバスのdB値が音量から変換した値と一致するかを確認します
#   ]
#   引数: [
#     title: タイトル画面（Variant）
#     volume: 期待する音量（int）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_volume(title, volume: int, message: String) -> void:
	_check(title.settings["volume"] == volume, "%s（設定の音量は%sでした）" % [message, str(title.settings["volume"])])
	_check(is_equal_approx(_bus_db(), Contract.volume_db(volume)), "%s（バスは%.2fdBでした）" % [message, _bus_db()])


# {
#   責務: [_read_json: 設定ファイルを読み、JSONとして解釈します。無い・壊れている時はnullを返します]
#   処理: [
#     1: ファイルが無ければnullを返します
#     2: 文字列をJSONとして解釈して返します
#   ]
#   引数: [path: 設定ファイルのパス（String）]
#   戻り値: [result: 解釈した値（Variant）]
# }
func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var value = JSON.parse_string(FileAccess.get_file_as_string(path))
	# JSONの数値は小数として読まれるため、音量を整数へ揃えてから比べます（Dictionaryの比較は型も見るため）。
	if value is Dictionary and value.has("volume"):
		value["volume"] = int(value["volume"])
	return value


# {
#   責務: [_check_layout: 設定の枠が画面内にあり、ゲーム名と結果欄に重ならないことを確認します]
#   処理: [
#     1: 設定の枠の画面上の矩形を求めます
#     2: 画面内に収まり、ゲーム名と結果欄に重ならないことを確認します
#   ]
#   引数: [view: タイトル画面の表示部品（Variant）]
#   戻り値: [result: なし（void）]
# }
func _check_layout(view) -> void:
	var screen := Rect2(Vector2.ZERO, Vector2(960, 540))
	var panel: Rect2 = view.settings_panel.get_global_rect()
	_check(screen.encloses(panel), "設定の枠が960×540の画面内: %s" % str(panel))
	_check(not panel.intersects(view.logo.get_global_rect()), "設定の枠とゲーム名が重ならない")
	_check(not panel.intersects(view.message.get_global_rect()), "設定の枠と結果欄が重ならない")


# {
#   責務: [_journey: キーボードだけで設定を開き、音量と画面を変えて保存し、作り直した画面で同じ値になることを検証します]
#   処理: [
#     1: 設定が無い状態で起動し、既定値で知らせが無いことを確認します
#     2: Tabで設定へ移り、Enterで開き、左キーで音量を変え、画面を切り替えます。変えただけではファイルを作らないことを確認します
#     3: Tabで保存へ移ってEnterで保存し、タイトルへ戻ってファイルの内容を確認します
#     4: タイトルを作り直し、保存した値で始まることと、設定画面の表示を確認します
#     5: 画面をウィンドウへ変えてからEscで、音量と画面を開いた時の値へ戻し、ファイルが変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _journey() -> void:
	var path := SettingsStore.configured_path()
	_mark("起動: 設定ファイルが無い")
	var title = await _start_title()
	var view = title.view
	_check(not FileAccess.file_exists(path), "起動だけでは設定ファイルを作らない")
	_check(title.settings == Contract.defaults(), "ファイルが無い時は既定値（音量100・ウィンドウ）")
	_check(title.settings_load_error == "", "ファイルが無い時は読込失敗として扱わない")
	_check_volume(title, 100, "既定の音量は100")
	_mark("キーボードで設定を開く")
	await _key(KEY_TAB)
	_check(view.settings_button.has_focus(), "Tabでせっていボタンへ移る")
	await _key(KEY_ENTER)
	await _frames(3)
	_check(view.page == "settings" and view.settings_panel.visible, "Enterで設定画面を開く")
	_check(view.settings_view.volume_slider.has_focus(), "開いた時は音量のスライダーにフォーカス")
	_check(not view.settings_view.notice.visible, "ファイルが無い時は知らせを出さない")
	_check_layout(view)
	_mark("キーの左右で音量を変える")
	for index in 8:
		await _key(KEY_LEFT)
	_check_volume(title, 60, "左キー8回で音量60")
	_check(view.settings_view.volume_value.text == "60", "数値表示も60")
	_check(not FileAccess.file_exists(path), "変えただけでは保存しない")
	_mark("画面を全画面へ切り替える")
	await _key(KEY_TAB)
	_check(view.settings_view.screen_button.has_focus(), "Tabで画面の切替へ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(title.settings["screen"] == "fullscreen", "Enterで全画面になる")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_FULLSCREEN, "全画面の反映を頼んでいる")
	if DisplayServer.get_name() == "headless":
		_check(
			title.last_screen_result.get("reason") == "headless" and not title.last_screen_result["called"], "ヘッドレスは反映せず理由を返す"
		)
	_check(not FileAccess.file_exists(path), "画面を変えただけでは保存しない")
	_mark("キーボードで保存してもどる")
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(view.settings_view.save_button.has_focus(), "Tabで保存へ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(view.page == "home", "保存するとタイトルのホームへ戻る")
	_check(_read_json(path) == {"volume": 60, "screen": "fullscreen", "keys": KeyBindings.defaults()}, "保存された内容が音量60と全画面")
	_mark("作り直した画面で同じ値になる")
	var saved_bytes := FileAccess.get_file_as_bytes(path)
	title.queue_free()
	await _frames(3)
	title = await _start_title()
	view = title.view
	_check_volume(title, 60, "作り直した画面も音量60で始まる")
	_check(title.settings["screen"] == "fullscreen", "作り直した画面も全画面で始まる")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(view.settings_view.volume_slider.value == 60.0, "設定画面の音量の表示も60")
	_check(view.settings_view.screen_button.text == "全画面", "設定画面の画面の表示も全画面")
	_mark("Escでやめて開いた時の設定へ戻す")
	for index in 3:
		await _key(KEY_LEFT)
	_check_volume(title, 45, "左キー3回で一時的に音量45")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(2)
	_check(title.settings["screen"] == "window", "画面をウィンドウに変えている")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_WINDOWED, "ウィンドウの反映を頼んでいる")
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(view.page == "home", "Escでタイトルのホームへ戻る")
	_check_volume(title, 60, "Escで開いた時の音量60へ戻る")
	_check(title.settings == {"volume": 60, "screen": "fullscreen", "keys": KeyBindings.defaults()}, "Escで画面も開いた時の全画面へ戻る")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_FULLSCREEN, "Escで全画面の反映を頼み直す")
	_check(view.settings_view.screen_button.text == "全画面", "Escで設定画面の表示も全画面へ戻る")
	_check(FileAccess.get_file_as_bytes(path) == saved_bytes, "やめてもファイルが変わらない")
	title.queue_free()
	await _frames(2)


# {
#   責務: [_cancel: 保存済みの設定で開き、Escと「やめる」ボタンのそれぞれで開いた時の設定へ戻り、ファイルが変わらないことを検証します]
#   処理: [
#     1: 保存済みの音量30で起動し、設定を開いて音量を変えます
#     2: 画面も変えてからEscで、音量30とウィンドウへ戻ることを確認します
#     3: 押下だけ（設定・音量・画面・やめる）で、同じ値へ戻ることを確認します
#     4: どちらもファイルが変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _cancel() -> void:
	var path := SettingsStore.configured_path()
	var before := FileAccess.get_file_as_bytes(path)
	_mark("キーボードで開いて変え、Escでやめる")
	var title = await _start_title()
	var view = title.view
	_check_volume(title, 30, "保存済みの音量30で起動する")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	for index in 5:
		await _key(KEY_LEFT)
	_check_volume(title, 5, "変更中は音量5まで下がる")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(2)
	_check(title.settings["screen"] == "fullscreen", "変更中は全画面になる")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_FULLSCREEN, "変更中は全画面の反映を頼んでいる")
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(view.page == "home", "Escでホームへ戻る")
	_check_volume(title, 30, "Escで音量30へ戻る")
	_check(title.settings == {"volume": 30, "screen": "window", "keys": KeyBindings.defaults()}, "Escで画面もウィンドウへ戻る")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_WINDOWED, "Escでウィンドウの反映を頼み直す")
	_check(view.settings_view.screen_button.text == "ウィンドウ", "Escで設定画面の表示もウィンドウへ戻る")
	_check(FileAccess.get_file_as_bytes(path) == before, "Escでやめてもファイルが変わらない")
	_mark("やめるボタンの押下だけでも戻る")
	view.settings_button.pressed.emit()
	await _frames(3)
	_check(view.page == "settings", "せっていボタンの押下で設定画面を開く")
	for index in 2:
		await _key(KEY_LEFT)
	_check_volume(title, 20, "変更中は音量20")
	view.settings_view.screen_button.pressed.emit()
	await _frames(2)
	_check(title.settings["screen"] == "fullscreen", "画面ボタンの押下で全画面になる")
	view.settings_view.cancel_button.pressed.emit()
	await _frames(2)
	_check(view.page == "home", "やめるボタンでホームへ戻る")
	_check_volume(title, 30, "やめるボタンで音量30へ戻る")
	_check(title.settings == {"volume": 30, "screen": "window", "keys": KeyBindings.defaults()}, "やめるボタンで画面もウィンドウへ戻る")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_WINDOWED, "やめるボタンでウィンドウの反映を頼み直す")
	_check(FileAccess.get_file_as_bytes(path) == before, "やめるボタンでもファイルが変わらない")
	title.queue_free()
	await _frames(2)


# {
#   責務: [_reset: 保存済みの設定から「はじめの設定に戻す」を押し、既定値に戻すがファイルは変わらないことを検証します]
#   処理: [
#     1: 音量30・全画面の設定で起動し、設定画面をキーボードで開きます
#     2: Tabで既定値へ戻すボタンへ移り、Enterで押します
#     3: 音量100・ウィンドウに戻り、設定画面のまま、ファイルが変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _reset() -> void:
	var path := SettingsStore.configured_path()
	var before := FileAccess.get_file_as_bytes(path)
	_mark("はじめの設定に戻す")
	var title = await _start_title()
	var view = title.view
	_check(title.settings == {"volume": 30, "screen": "fullscreen", "keys": KeyBindings.defaults()}, "保存済みの設定で起動する")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(view.settings_view.reset_button.has_focus(), "Tabではじめの設定に戻すへ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(title.settings == Contract.defaults(), "既定値（音量100・ウィンドウ）へ戻る")
	_check_volume(title, 100, "既定の音量100を反映する")
	_check(view.settings_view.volume_value.text == "100", "数値表示も100")
	_check(view.settings_view.screen_button.text == "ウィンドウ", "画面の表示もウィンドウ")
	_check(view.page == "settings", "既定値に戻しても設定画面に残る")
	_check(title.last_screen_result.get("requested") == DisplayServer.WINDOW_MODE_WINDOWED, "ウィンドウの反映を頼んでいる")
	_check(FileAccess.get_file_as_bytes(path) == before, "既定値に戻しただけではファイルが変わらない")
	title.queue_free()
	await _frames(2)


# {
#   責務: [_broken: 壊れた設定ファイルで起動し、設定画面で知らせを出し、保存するまでファイルを変えず、保存後に知らせが消えることを検証します]
#   処理: [
#     1: 壊れたJSONの設定で起動し、既定値と読込失敗の理由を確認します
#     2: 設定画面を開いて知らせが出ること、開くだけでは書き換えないことを確認します
#     3: Escで戻り、再度開いても知らせが出ることを確認します
#     4: 保存して、ファイルが正しい既定値になり、知らせが消えることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _broken() -> void:
	var path := SettingsStore.configured_path()
	var before := FileAccess.get_file_as_bytes(path)
	_mark("壊れた設定ファイルで起動する")
	var title = await _start_title()
	var view = title.view
	_check(title.settings == Contract.defaults(), "壊れた設定は既定値で起動する")
	_check(title.settings_load_error == "invalid_json", "読込失敗の理由を覚える: %s" % title.settings_load_error)
	_check_volume(title, 100, "既定の音量で起動する")
	_mark("設定画面で知らせを出す")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(view.settings_view.notice.visible and view.settings_view.notice.text == NOTICE, "壊れた設定を開くと知らせを出す")
	_check(FileAccess.get_file_as_bytes(path) == before, "開いただけでは壊れたファイルを書き換えない")
	_check_layout(view)
	await _key(KEY_ESCAPE)
	await _frames(2)
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(view.settings_view.notice.visible, "もう一度開いても知らせが出る")
	_mark("保存すると知らせが消え、正しい内容になる")
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(view.settings_view.save_button.has_focus(), "Tabで保存へ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(view.page == "home", "保存できたらホームへ戻る")
	_check(_read_json(path) == {"volume": 100, "screen": "window", "keys": KeyBindings.defaults()}, "壊れていたファイルが正しい内容で置き換わる")
	_check(title.settings_load_error == "", "保存後は読込失敗の理由を消す")
	title.queue_free()
	await _frames(2)


# {
#   責務: [_save_fail: 保存先に書けない時は設定画面に残って理由を出し、やめるで元の設定へ戻ることを検証します]
#   処理: [
#     1: 存在しないフォルダの下を保存先にして起動し、音量を変えます
#     2: 保存すると設定画面に残り、理由が出ること、ファイルが作られないことを確認します
#     3: やめるで音量100へ戻ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _save_fail() -> void:
	var path := SettingsStore.configured_path()
	_mark("保存に失敗すると設定画面に残る")
	var title = await _start_title()
	var view = title.view
	_check(not view.settings_view.notice.visible, "ファイルが無い時は知らせを出さない")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	await _key(KEY_LEFT)
	_check_volume(title, 95, "左キーで音量95")
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(view.page == "settings", "保存に失敗したら設定画面に残る")
	_check(
		view.settings_view.status.visible and view.settings_view.status.text.contains("保存先のフォルダに書き込めません"),
		"失敗の理由を出す: %s" % view.settings_view.status.text
	)
	_check(not FileAccess.file_exists(path), "失敗したファイルは作られない")
	_check(title.settings["volume"] == 95, "保存に失敗しても画面の値は変えない")
	_check_layout(view)
	_mark("やめると元の設定へ戻る")
	await _key(KEY_TAB)
	_check(view.settings_view.cancel_button.has_focus(), "Tabでやめるへ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(view.page == "home", "やめるでホームへ戻る")
	_check_volume(title, 100, "やめると音量100へ戻る")
	title.queue_free()
	await _frames(2)


# {
#   責務: [_read: 別プロセスで保存された設定を読み、設定画面にも同じ値を表示することを検証します]
#   処理: [
#     1: 保存済みの音量60・全画面で起動し、設定を読み込んだことを確認します
#     2: 設定画面をキーボードで開き、音量と画面の表示を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _read() -> void:
	_mark("次の起動で保存した設定を読む")
	var title = await _start_title()
	var view = title.view
	_check(
		title.settings == {"volume": 60, "screen": "fullscreen", "keys": KeyBindings.defaults()},
		"次の起動で保存した設定を読む: %s" % str(title.settings)
	)
	_check_volume(title, 60, "次の起動で音量60を反映する")
	_check(title.settings_load_error == "", "正しいファイルは知らせを出さない")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(view.settings_view.volume_slider.value == 60.0, "設定画面の音量も60")
	_check(view.settings_view.screen_button.text == "全画面", "設定画面の画面も全画面")
	title.queue_free()
	await _frames(2)


# {
#   責務: [_switch: セーブ名を環境変数で指定して起動しても、設定の音量がフィールドへの切替の前に反映されることを検証します]
#   処理: [
#     1: 起動してフィールドへ切り替わるまで待ちます
#     2: タイトルが解放され、マスターバスが保存済みの音量30になっていることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _switch() -> void:
	_mark("セーブを切り替えても設定が変わらない")
	var title = TitleScene.instantiate()
	root.add_child(title)
	current_scene = title
	for index in 120:
		await process_frame
		if not is_instance_valid(title):
			break
	_check(not is_instance_valid(title), "セーブ名の指定でタイトルからフィールドへ切り替わる")
	_check(is_equal_approx(_bus_db(), Contract.volume_db(30)), "切替の前に保存済みの音量30を反映する（%.2fdB）" % _bus_db())


# {
#   責務: [_write_settings_file: 検査用の設定ファイルを、指定した内容のJSONで書きます]
#   処理: [
#     1: 設定ファイルを書き込み用に開き、JSONの文字列を書いて閉じます
#   ]
#   引数: [value: 書く設定（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _write_settings_file(value: Dictionary) -> void:
	var handle := FileAccess.open(SettingsStore.configured_path(), FileAccess.WRITE)
	handle.store_string(JSON.stringify(value))
	handle.close()


# {
#   責務: [_key_echo: 押しっぱなしの繰り返し（echo）のキー入力を送ります。割り当てに使われないことを確かめるためです]
#   処理: [
#     1: echoを真にした押下のInputEventKeyを送ります
#     2: 二フレーム待って処理させます
#   ]
#   引数: [keycode: 送るキー（Key）]
#   戻り値: [result: なし（void）]
# }
func _key_echo(keycode: int) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	event.echo = true
	Input.parse_input_event(event)
	await _frames(2)


# {
#   責務: [_open_key_list: タイトルの「はじめから」の画面から、キーボードだけで設定を開き、キー設定の一覧を表示します]
#   処理: [
#     1: Tabで「せってい」へ移り、Enterで設定を開きます
#     2: Tabで画面とキー設定へ移り、Enterで一覧を開きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _open_key_list() -> void:
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(2)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _frames(3)


# {
#   責務: [_focused_action: キー設定の一覧のうち、フォーカスのある操作のIDを返します]
#   処理: [
#     1: 操作の並びを順にたどり、フォーカスのあるボタンのIDを返します
#   ]
#   引数: [view: タイトル画面の表示部品（Variant）]
#   戻り値: [result: 操作ID。フォーカスが無ければ空文字（String）]
# }
func _focused_action(view) -> String:
	for id in KeyBindings.ids():
		if view.settings_view.key_view.action_buttons[id].has_focus():
			return id
	return ""


# {
#   責務: [_keys_journey: キーボードだけでキーを割り当て、入れ替え・使えないキー・キー待ちのEsc・繰り返しを確かめ、保存して作り直した画面で同じキーで動くことを検証します]
#   処理: [
#     1: 一覧を開き、待ちの間の矢印は拒否としてフォーカスを動かさないことを確認します
#     2: 割り当て・入れ替え・Tabの拒否・Escの待ちやめ・繰り返しの無視を確認します
#     3: 一覧のEscで設定へ戻り、保存してから作り直した画面で同じキーになることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _keys_journey() -> void:
	var path := SettingsStore.configured_path()
	_mark("キーボードでキーを割り当てる")
	var title = await _start_title()
	var view = title.view
	await _open_key_list()
	var key_view = view.settings_view.key_view
	_check(key_view.visible, "Enterでキー設定の一覧を開く")
	_check(_focused_action(view) == "move_up", "一覧を開くと先頭の操作へフォーカス")
	_check_layout(view)
	await _key(KEY_ENTER)
	_check(key_view.is_waiting() and key_view.prompt.visible, "Enterで上へ動くのキー待ちになる")
	_check_layout(view)
	await _key(KEY_DOWN)
	_check(_focused_action(view) == "move_up", "待ちの間の矢印はフォーカスを動かさない")
	_check(not key_view.is_waiting() and "使えません" in key_view.status.text, "使えない矢印は理由を出して待ちを終える: %s" % key_view.status.text)
	_check(title.settings["keys"]["move_up"] == "W", "使えないキーでは割り当てない")
	await _key(KEY_ENTER)
	await _key(KEY_I)
	_check(title.settings["keys"]["move_up"] == "I", "次に押したキーを割り当てる")
	_check(key_view.action_buttons["move_up"].text == "上へ動く  I", "一覧の表示もIへ変わる")
	_check_layout(view)
	_check(not FileAccess.file_exists(path), "割り当てただけでは保存しない")
	_mark("重なるキーは入れ替える")
	await _key(KEY_TAB)
	_check(_focused_action(view) == "move_down", "Tabで下へ動くへ移る")
	await _key(KEY_ENTER)
	await _key(KEY_I)
	_check(title.settings["keys"]["move_up"] == "S" and title.settings["keys"]["move_down"] == "I", "重なったIは下へ動くへ入り、上へ動くは元のSへ")
	_check("入れ替えました" in key_view.status.text, "入れ替えを文で知らせる: %s" % key_view.status.text)
	_mark("使えないキーは割り当てず、Tabを化けさせない")
	await _key(KEY_TAB)
	_check(_focused_action(view) == "move_left", "Tabで左へ動くへ移る")
	await _key(KEY_ENTER)
	await _key(KEY_TAB)
	_check(_focused_action(view) == "move_left", "キー待ちのTabはフォーカスを動かさない")
	_check(title.settings["keys"]["move_left"] == "A" and not key_view.is_waiting(), "Tabは割り当てず、待ちを終える")
	_mark("キー待ちのEscは待ちをやめるだけ")
	await _key(KEY_TAB)
	await _key(KEY_ENTER)
	await _key(KEY_ESCAPE)
	_check(not key_view.is_waiting() and key_view.visible and view.page == "settings", "Escは待ちだけをやめ、一覧に残る")
	_check(title.settings["keys"]["move_right"] == "D", "Escでは割り当てない")
	_mark("長押しの繰り返しは割り当てない")
	await _key(KEY_ENTER)
	await _key_echo(KEY_K)
	_check(key_view.is_waiting() and title.settings["keys"]["move_right"] == "D", "繰り返しのキーでは待ちを続け、割り当てない")
	await _key(KEY_K)
	_check(title.settings["keys"]["move_right"] == "K", "押し直したKを割り当てる")
	_mark("一覧のEscで設定へ戻る")
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(not key_view.visible and view.page == "settings", "一覧のEscは設定へ戻るだけ")
	_check(view.settings_view.volume_slider.visible and title.settings["volume"] == 100, "設定の行が戻り、音量は変わらない")
	_check_layout(view)
	_mark("キーを保存し、作り直した画面でも同じキーで動く")
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(view.settings_view.save_button.has_focus(), "一覧を閉じた後のTabで保存へ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(view.page == "home", "保存するとホームへ戻る")
	var expected := {
		"move_up": "S",
		"move_down": "I",
		"move_left": "A",
		"move_right": "K",
		"interact": "E",
		"save": "F5",
		"load": "F9",
		"roster": "F6",
	}
	_check(
		_read_json(path) == {"volume": 100, "screen": "window", "keys": expected},
		"保存されたファイルに割り当てが入る: %s" % str(_read_json(path))
	)
	title.queue_free()
	await _frames(3)
	title = await _start_title()
	_check(title.settings["keys"] == expected, "作り直した画面も保存したキーで始まる")
	_check(KeyBindings.action_for(title.settings["keys"], KEY_S) == "move_up", "保存したSで上へ動く")
	_check(KeyBindings.action_for(title.settings["keys"], KEY_W) == "", "古いWは外れている")


# {
#   責務: [_keys_cancel: キーを変えてEscで一覧を閉じ、Escでやめると割り当てもファイルも元に戻ることと、やめるボタンともどるボタンの押下でも戻ることを検証します]
#   処理: [
#     1: 音量30の保存済み設定を用意し、キーを変えてEscで一覧とやめるを使い、元の割り当てとファイルを確かめます
#     2: 一覧を開き直し、待ちの最中にもどるボタンを押すと待ちが終わり、やめるボタンで元へ戻ることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _keys_cancel() -> void:
	var path := SettingsStore.configured_path()
	_write_settings_file({"volume": 30, "screen": "window"})
	var before := FileAccess.get_file_as_bytes(path)
	_mark("キーを変えてEscで一覧を閉じ、Escでやめると元へ戻る")
	var title = await _start_title()
	var view = title.view
	await _open_key_list()
	var key_view = view.settings_view.key_view
	await _key(KEY_ENTER)
	await _key(KEY_I)
	_check(title.settings["keys"]["move_up"] == "I", "割り当てた内容は画面に反映される")
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(view.page == "settings" and not key_view.visible, "一覧のEscは設定へ戻るだけ")
	_check(title.settings["keys"]["move_up"] == "I", "設定へ戻っても割り当ては残る（保存前）")
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(view.page == "home", "設定のEscでホームへ戻る")
	_check(title.settings["keys"] == KeyBindings.defaults(), "やめると割り当てが開いた時の既定へ戻る")
	_check(title.settings["volume"] == 30, "やめると音量も開いた時の30へ戻る")
	_check(FileAccess.get_file_as_bytes(path) == before, "やめてもファイルは変わらない")
	_mark("やめるボタンとマウス相当の「もどる」でも戻る")
	await _open_key_list()
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(_focused_action(view) == "move_right", "Tabで右へ動くへ移る")
	await _key(KEY_ENTER)
	_check(key_view.is_waiting(), "右へ動くのキー待ちに入る")
	# マウスでもどるを押した時と同じ要求を、ボタンの押下として送ります。
	key_view.back_button.pressed.emit()
	await _frames(2)
	_check(not key_view.is_waiting() and not key_view.visible, "もどるボタンで待ちも一覧も終わる")
	_check(title.settings["keys"]["move_right"] == "D", "もどるでは割り当てない")
	await _frames(2)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(view.settings_view.cancel_button.has_focus(), "Tabでやめるへ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(view.page == "home" and title.settings["keys"] == KeyBindings.defaults(), "やめるボタンで割り当てが元へ戻る")
	_check(FileAccess.get_file_as_bytes(path) == before, "やめるボタンでもファイルは変わらない")


# {
#   責務: [_keys_reset: はじめの設定に戻すはキーを残し、キーをはじめに戻すは保存せずに既定へ戻すことを検証し、やめると開いた時の設定へ戻ることを確かめます]
#   処理: [
#     1: 音量30の保存済み設定でキーを変え、はじめの設定に戻すを押してキーが残ることを確かめます
#     2: キーをはじめに戻すで既定へ戻り、音量は変わらず、ファイルも変わらないことを確かめます
#     3: やめると音量とキーが開いた時の値へ戻ることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _keys_reset() -> void:
	var path := SettingsStore.configured_path()
	_write_settings_file({"volume": 30, "screen": "window"})
	var before := FileAccess.get_file_as_bytes(path)
	_mark("はじめの設定に戻すは、キーを残す")
	var title = await _start_title()
	var view = title.view
	await _open_key_list()
	await _key(KEY_ENTER)
	await _key(KEY_I)
	await _key(KEY_ESCAPE)
	await _frames(2)
	await _key(KEY_TAB)
	_check(view.settings_view.reset_button.has_focus(), "Tabではじめの設定に戻すへ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(title.settings["volume"] == 100 and title.settings["screen"] == "window", "はじめの設定に戻すは音量と画面を既定へ戻す")
	_check(title.settings["keys"]["move_up"] == "I", "はじめの設定に戻すはキーを残す")
	_check(FileAccess.get_file_as_bytes(path) == before, "はじめの設定に戻すはファイルを変えない")
	_mark("キーをはじめに戻す")
	for index in 5:
		await _key(KEY_TAB)
	_check(view.settings_view.keys_button.has_focus(), "Tabでキー設定へ戻る")
	await _key(KEY_ENTER)
	await _frames(2)
	for index in 8:
		await _key(KEY_TAB)
	_check(view.settings_view.key_view.reset_button.has_focus(), "一覧の中でキーをはじめに戻すへ移る")
	await _key(KEY_ENTER)
	await _frames(2)
	_check(title.settings["keys"] == KeyBindings.defaults(), "キーをはじめに戻すと既定の割り当てになる")
	_check(title.settings["volume"] == 100, "キーをはじめに戻しても音量は変わらない")
	_check(FileAccess.get_file_as_bytes(path) == before, "キーをはじめに戻すだけではファイルを変えない")
	_mark("やめると、開いた時の設定へ戻る")
	await _key(KEY_ESCAPE)
	await _frames(2)
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(view.page == "home", "やめるでホームへ戻る")
	_check(title.settings["volume"] == 30 and title.settings["keys"] == KeyBindings.defaults(), "やめると開いた時の音量30と既定のキーへ戻る")
	_check(FileAccess.get_file_as_bytes(path) == before, "やめてもファイルは変わらない")
