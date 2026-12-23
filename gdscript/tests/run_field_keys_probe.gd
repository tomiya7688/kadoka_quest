# {
#   責務: [run_field_keys_probe: 探索の画面で、設定画面のキー設定から割り当てを変え、実際のキー入力で移動・調べる・保存・読込・仲間一覧が新しいキーだけで動くことを検証します。キー待ちとEsc、設定画面の遮断、960×540の収まりも確かめます]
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
const FieldScene = preload("res://scenes/field.tscn")
const PixelTheme = preload("res://ui/pixel_theme.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const TIMEOUT_SECONDS := 150.0
const SENTINEL := "検査用の結果欄"
const PROFILE := "探索キー検査"
const PROFILE_OTHER := "探索キー検査2"
const MENU_SETTINGS_INDEX := 4
const SCREEN := Rect2(0, 0, 960, 540)
# 設定画面のキー一覧の並び（KeyBindings.ids()と同じ順）です。Tabで何番目へ移るかに使います。
const ACTION_INDEX := {
	"move_up": 0, "move_down": 1, "move_left": 2, "move_right": 3, "interact": 4, "save": 5, "load": 6, "roster": 7
}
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
#     2: 結果を出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_timeout() -> void:
	failures.append("時間切れで途中終了: " + current_step)
	_finish()


# {
#   責務: [_run: 保存先が絶対パスか確かめ、検査区分に応じた手順を実行して結果を出力します]
#   処理: [
#     1: 設定とセーブの保存先が絶対パスか確かめます。違えば何も書かずに失敗として終わります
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
		"rebind":
			await _rebind()
		"cancel":
			await _cancel()
		"actions":
			await _actions()
		"waiting_f5":
			await _waiting_f5()
		"layout":
			await _layout()
		"password_keys":
			await _password_keys()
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
	print("KADOKA_FIELD_KEYS_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(payload)))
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
#   責務: [_mark: 手順の名前を記録し、以後の失敗をその手順へ結び付けます]
#   処理: [
#     1: 検査中の手順名を更新します
#     2: 到達した手順の一覧へ追加します
#   ]
#   引数: [name: 手順の名前（String）]
#   戻り値: [result: なし（void）]
# }
func _mark(name: String) -> void:
	current_step = name
	steps.append(name)


# {
#   責務: [_frames: 描画とイベント処理を指定した回数だけ進めます]
#   処理: [
#     1: 指定した回数だけ、次のフレームを待ちます
#   ]
#   引数: [count: 待つフレーム数（int）]
#   戻り値: [result: なし（void）]
# }
func _frames(count: int) -> void:
	for index in count:
		await process_frame


# {
#   責務: [_send_key: 物理キーの押下または解放を、入力イベントとして送ります]
#   処理: [
#     1: キーボードの入力イベントを作り、キーと押下の状態を入れます
#     2: 入力として送ります
#   ]
#   引数: [
#     keycode: 送るキー（int）
#     pressed: 押下かどうか（bool）
#     echo: 繰り返しの入力かどうか（bool）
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
#   責務: [_tap: キーを一度押して離し、画面が反応するまで待ちます]
#   処理: [
#     1: 押下と解放を順に送り、その都度二フレーム待ちます
#   ]
#   引数: [keycode: 押すキー（int）]
#   戻り値: [result: なし（void）]
# }
func _tap(keycode: int) -> void:
	for pressed in [true, false]:
		_send_key(keycode, pressed)
		await _frames(2)


# {
#   責務: [_start_field: 探索の画面を、指定したプロファイルで開きます]
#   処理: [
#     1: 探索の画面を作ってプロファイル名を入れ、画面へ追加します
#     2: 描画を待って、作った画面を返します
#   ]
#   引数: [profile: プロファイル名（String）]
#   戻り値: [result: 探索の画面（フィールド画面の値）]
# }
func _start_field(profile := PROFILE):
	var instance = FieldScene.instantiate()
	instance.profile_name = profile
	root.add_child(instance)
	current_scene = instance
	field = instance
	await _frames(5)
	return instance


# {
#   責務: [_open_settings: メニューから設定画面を開き、音量にフォーカスがある状態にします]
#   処理: [
#     1: Escでメニューを開き、Tabで「せってい」へ移ってEnterで開きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _open_settings() -> void:
	await _tap(KEY_ESCAPE)
	await _frames(3)
	for index in MENU_SETTINGS_INDEX:
		await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(field.settings_panel.visible, "「せってい」で設定画面が開く")


# {
#   責務: [_open_keys_list: 設定画面の「キー設定」からキー一覧を開きます]
#   処理: [
#     1: Tabで「キー設定」へ移り、Enterで一覧を開きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _open_keys_list() -> void:
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	await _frames(3)
	var focused := get_root().gui_get_focus_owner()
	_check(
		field.settings_view.key_view.visible,
		(
			"「キー設定」で一覧が開く（フォーカス: %s、表示: %s、キー設定ボタン: %s）"
			% [
				str(focused.text if focused is Button else focused),
				str(field.settings_view.key_view.visible),
				str(field.settings_view.keys_button == focused)
			]
		)
	)


# {
#   責務: [_assign: 一覧の操作を選び、キーを押して割り当てます]
#   処理: [
#     1: 一覧の先頭からTabで操作へ移り、Enterでキー待ちにします
#     2: 押されたキーで割り当てます
#   ]
#   引数: [
#     action: 割り当てる操作ID（String）
#     keycode: 押すキー（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _assign(action: String, keycode: int) -> void:
	for index in ACTION_INDEX[action]:
		await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	_check(field.settings_view.key_view.is_waiting(), "%s でキー待ちになる" % action)
	await _tap(keycode)
	await _frames(2)


# {
#   責務: [_leave_keys_by_escape: 一覧をEscで閉じて設定画面へ戻り、Escで設定画面の取消しを行うか、保存へ進むかを選びます]
#   処理: [
#     1: Escで一覧を閉じ、設定画面のキー設定へフォーカスが戻るまで待ちます
#     2: save=真ならTabで保存へ移り、Enterで保存します。偽ならEscで取消します
#   ]
#   引数: [save: 保存するかどうか（bool）]
#   戻り値: [result: なし（void）]
# }
func _leave_keys_by_escape(save: bool) -> void:
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(field.settings_panel.visible and not field.settings_view.key_view.visible, "一覧のEscで設定画面へ戻る")
	if save:
		await _tap(KEY_TAB)
		await _tap(KEY_TAB)
		await _tap(KEY_ENTER)
	else:
		await _tap(KEY_ESCAPE)
	await _frames(3)


# {
#   責務: [_moved_by: 指定したキーを40フレーム押し続け、位置が変わったかを返します]
#   処理: [
#     1: 押す前の位置を控えます
#     2: キーを押し続けてから離し、位置を比べます
#   ]
#   引数: [keycode: 押すキー（int）]
#   戻り値: [result: 位置が変わったらtrue（bool）]
# }
func _moved_by(keycode: int) -> bool:
	var before := Vector2i(field.session.x, field.session.y)
	_send_key(keycode, true)
	await _frames(40)
	_send_key(keycode, false)
	# 一歩の移動は時間をかけて進むため、離した後に次の入力を受け付けるまで待ちます。
	await _frames(30)
	return Vector2i(field.session.x, field.session.y) != before


# {
#   責務: [_walk_arrow: 矢印キーのうち、今の位置から動けるものを一つ見つけて動かします]
#   処理: [
#     1: 上・下・左・右の順に、動くか試します
#     2: 最初に動いた矢印を返します
#   ]
#   引数: []
#   戻り値: [result: 動いた矢印キー。動けなければ-1（int）]
# }
func _walk_arrow() -> int:
	for key in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		if await _moved_by(key):
			return key
	return -1


# {
#   責務: [_settings_file: 設定ファイルを読み、中身を辞書で返します。無ければnullを返します]
#   処理: [
#     1: 設定ファイルの存在を確かめ、無ければnullを返します
#     2: JSONとして読み、辞書を返します
#   ]
#   引数: []
#   戻り値: [result: 設定の辞書。無い時はnull（Variant）]
# }
func _settings_file():
	var path := SettingsStore.configured_path()
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


# {
#   責務: [_state_file_exists: 探索の保存ファイルが、指定したプロファイルに作られているかを返します]
#   処理: [
#     1: 保存先のパスを組み立て、ファイルの有無を返します
#   ]
#   引数: [profile: プロファイル名（String）]
#   戻り値: [result: 保存ファイルがあればtrue（bool）]
# }
func _state_file_exists(profile: String) -> bool:
	return FileAccess.file_exists(SaveStore.configured_root().path_join(profile).path_join("state.json"))


# {
#   責務: [_rebind: 探索で動けた方向の移動キーを、設定画面から別のキーへ変え、保存後に新しいキーだけで動くことを確かめます。作り直した探索と、別のセーブでも同じ割当になることも確かめます]
#   処理: [
#     1: 探索を始めた地点を控え、動ける矢印を一つ動かします。その向きを記録します
#     2: 設定画面のキー設定で、その操作を新しい文字へ変えて保存します
#     3: 作り直した探索を同じ地点で始め、古い文字では動かず、新しい文字は矢印と同じ向きに動くことを確かめます
#     4: 別のセーブの探索でも同じ割当になることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _rebind() -> void:
	_mark("動ける向きの移動キーを、設定画面から変えて保存する")
	await _start_field()
	var origin := Vector2i(field.session.x, field.session.y)
	var arrow: int = await _walk_arrow()
	_check(arrow != -1, "対照: 探索の開始時に矢印で動ける")
	# 矢印の向きは、探索を始めた地点から動いた向きで決めます。
	var arrow_direction := (Vector2i(field.session.x, field.session.y) - origin).sign()
	var table := {
		KEY_UP: ["move_up", KEY_W, KEY_I, "I"],
		KEY_DOWN: ["move_down", KEY_S, KEY_K, "K"],
		KEY_LEFT: ["move_left", KEY_A, KEY_J, "J"],
		KEY_RIGHT: ["move_right", KEY_D, KEY_L, "L"],
	}
	var entry: Array = table.get(arrow, ["", KEY_NONE, KEY_NONE, ""])
	var action := str(entry[0])
	var old_key := int(entry[1])
	var new_key := int(entry[2])
	await _open_settings()
	await _open_keys_list()
	await _assign(action, new_key)
	_check(KeyBindings.label(field.settings_session.settings["keys"], action) == str(entry[3]), "割り当てた文字が設定に入る")
	await _leave_keys_by_escape(true)
	_check(not field.settings_panel.visible, "保存すると設定画面を閉じる")
	_check(KeyBindings.label(field.field_keys, action) == str(entry[3]), "保存すると探索の割当が新しくなる")
	_check(KeyBindings.label(_settings_file()["keys"], action) == str(entry[3]), "保存したファイルに新しい文字が入る")
	# 作り直した探索を同じ地点で始め、同じ地点から比べます。壁の位置で向きの違いが隠れないようにするためです。
	field.queue_free()
	await _frames(3)
	_mark("古い文字では動かず、新しい文字は矢印と同じ向きに動く")
	await _start_field()
	_check(Vector2i(field.session.x, field.session.y) == origin, "作り直した探索は最初の地点で始まる")
	var old_moved: bool = await _moved_by(old_key)
	_check(not old_moved, "古い文字（%s）では動かない" % str(entry[3]))
	var new_moved: bool = await _moved_by(new_key)
	var new_direction := (Vector2i(field.session.x, field.session.y) - origin).sign()
	_check(
		arrow_direction != Vector2i.ZERO and new_moved and new_direction == arrow_direction,
		"新しい文字は矢印と同じ向きに動く（矢印: %s、新しい文字: %s）" % [str(arrow_direction), str(new_direction)]
	)
	_check(KeyBindings.label(field.field_keys, action) == str(entry[3]), "作り直した探索も新しい割当で始まる")
	_check(field.chrome.status.text == field.chrome.status_hint(field.field_keys), "結果欄の案内も新しい文字で書かれる")
	_check(field.chrome.key_help.text.find(str(entry[3])) != -1, "メニューの説明も新しい文字で書かれる")
	_mark("作り直した探索と、別のセーブの探索でも同じ割当になる")
	field.queue_free()
	await _frames(3)
	await _start_field(PROFILE_OTHER)
	_check(KeyBindings.label(field.field_keys, action) == str(entry[3]), "別のセーブでも同じ割当で始まる")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_cancel: キーを変えたあとにEscで戻ると、割当も設定ファイルも変わらないことを確かめます。キー待ちのEscは待ちだけをやめることも確かめます]
#   処理: [
#     1: 探索を始め、設定画面のキー設定で割り当ててから、一覧をEscで閉じ、設定画面をEscでやめます
#     2: 探索の割当とファイルが変わらないことを確かめます
#     3: キー待ちのEscが待ちだけをやめ、一覧に残ることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _cancel() -> void:
	_mark("キーを変えて、やめると元へ戻る")
	await _start_field()
	var before_file = _settings_file()
	await _open_settings()
	await _open_keys_list()
	await _assign("move_up", KEY_I)
	_check(KeyBindings.label(field.settings_session.settings["keys"], "move_up") == "I", "割り当て直後は設定の表示が変わる")
	await _leave_keys_by_escape(false)
	_check(not field.settings_panel.visible, "やめる（Esc）で設定画面を閉じる")
	_check(KeyBindings.label(field.field_keys, "move_up") == "W", "やめると探索の割当は変わらない")
	_check(_settings_file() == before_file, "やめるとファイルは変わらない")
	_mark("キー待ちのEscは待ちだけをやめ、一覧に残る")
	await _open_settings()
	await _open_keys_list()
	await _tap(KEY_ENTER)
	_check(field.settings_view.key_view.is_waiting(), "Enterでキー待ちになる")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	_check(not field.settings_view.key_view.is_waiting() and field.settings_view.key_view.visible, "キー待ちのEscは待ちだけをやめる")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	await _tap(KEY_ESCAPE)
	await _frames(2)
	_check(not field.settings_panel.visible and KeyBindings.label(field.field_keys, "move_up") == "W", "残りのEscで設定をやめる")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_actions: 調べる・保存・読込・仲間一覧を新しいキーで動かし、古いキーでは動かないことを確かめます。設定画面の表示中は、割り当てたキーも背面へ渡さないことを確かめます]
#   処理: [
#     1: 調べるをQへ変えて保存し、Eでは調べず、QとEnterでは調べることを確かめます
#     2: 保存をGへ変えて保存し、F5では保存されず、Gでは保存されることを確かめます
#     3: 仲間一覧をRへ変えて保存し、F6では開かず、Rでは開き、一覧の中でGを押しても保存されないことを確かめます
#     4: 設定画面を開いている間、Gを押しても保存されないことを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _actions() -> void:
	_mark("調べるを変えて保存する")
	await _start_field()
	await _open_settings()
	await _open_keys_list()
	await _assign("interact", KEY_Q)
	await _leave_keys_by_escape(true)
	field.status.text = SENTINEL
	await _tap(KEY_E)
	_check(field.status.text == SENTINEL, "古い調べるのE（Eで調べない）")
	await _tap(KEY_Q)
	_check(field.status.text != SENTINEL, "新しい調べるのQで調べる")
	field.status.text = SENTINEL
	await _tap(KEY_ENTER)
	_check(field.status.text != SENTINEL, "Enterはいつも調べる")
	_mark("保存をGへ変えて保存する")
	await _open_settings()
	await _open_keys_list()
	await _assign("save", KEY_G)
	await _leave_keys_by_escape(true)
	_check(not _state_file_exists(PROFILE), "保存の前の準備: セーブは無い")
	await _tap(KEY_F5)
	_check(not _state_file_exists(PROFILE), "古いF5では保存されない")
	await _tap(KEY_G)
	_check(_state_file_exists(PROFILE), "新しいGで保存される")
	_mark("仲間一覧をRへ変えて保存する")
	await _open_settings()
	await _open_keys_list()
	await _assign("roster", KEY_R)
	await _leave_keys_by_escape(true)
	await _tap(KEY_F6)
	_check(not field.roster_view.visible, "古いF6では仲間一覧が開かない")
	await _tap(KEY_R)
	_check(field.roster_view.visible, "新しいRで仲間一覧が開く")
	_send_key(KEY_R, true, true)
	await _frames(3)
	_check(field.roster_view.visible, "Rの押しっぱなしで閉じたり二重に開いたりしない")
	_send_key(KEY_R, false)
	await _frames(2)
	field.status.text = SENTINEL
	await _tap(KEY_G)
	_check(field.status.text == SENTINEL, "仲間一覧の中のGは探索の保存をしない")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	_check(not field.roster_view.visible, "仲間一覧はEscで閉じる")
	_mark("設定画面の表示中は、割り当てたキーも背面へ渡さない")
	await _open_settings()
	field.status.text = SENTINEL
	await _tap(KEY_G)
	_check(field.status.text == SENTINEL and field.settings_panel.visible, "設定画面の表示中のGは保存しない")
	await _tap(KEY_ESCAPE)
	await _frames(3)
	field.queue_free()
	await _frames(2)


# {
#   責務: [_waiting_f5: キー待ちの間はF5を含めてどのキーも届き、F5を割り当てた時に保存が走らないことを確かめます]
#   処理: [
#     1: 移動の上の操作を選んでキー待ちにし、F5を押して割り当てます
#     2: F5では保存が走らないこと、割り当てで保存の操作が古い文字の文字（W）へ移ることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _waiting_f5() -> void:
	_mark("キー待ちの間はF5も割り当てに届き、保存は走らない")
	await _start_field()
	await _open_settings()
	await _open_keys_list()
	await _tap(KEY_ENTER)
	_check(field.settings_view.key_view.is_waiting(), "キー待ちになる")
	await _tap(KEY_F5)
	_check(not field.settings_view.key_view.is_waiting(), "F5がキー待ちで割り当てに使われる")
	_check(not _state_file_exists(PROFILE), "F5の割り当てで保存は走らない")
	_check(KeyBindings.label(field.settings_session.settings["keys"], "move_up") == "F5", "移動の上がF5になる")
	_check(KeyBindings.label(field.settings_session.settings["keys"], "save") == "W", "保存は入れ替えでWへ移る")
	await _leave_keys_by_escape(true)
	_check(not _state_file_exists(PROFILE), "保存の後もF5では保存されない")
	await _tap(KEY_W)
	_check(_state_file_exists(PROFILE), "新しい保存のWで保存される")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_open_settings_then_check: 設定画面の枠と、その中の表示する部品がすべて960×540の画面内に収まることを確認します]
#   処理: [
#     1: 設定画面の枠が画面内にあることを確かめます
#     2: 枠の中の表示中の部品のうち、画面からはみ出すものを一覧にして、空であることを確かめます
#   ]
#   引数: [label: 確かめている場面の名前（String）]
#   戻り値: [result: なし（void）]
# }
func _open_settings_then_check(label: String) -> void:
	_check(
		SCREEN.encloses(field.settings_panel.get_global_rect()),
		"%sの枠が画面に収まる: %s" % [label, str(field.settings_panel.get_global_rect())]
	)
	var outside := _outside_controls(field.settings_panel)
	_check(outside.is_empty(), "%sの中の表示が画面外: %s" % [label, str(outside)])


# {
#   責務: [_outside_controls: 指定した部品の下にある表示中の部品のうち、画面からはみ出すものの名前を一覧にします]
#   処理: [
#     1: 表示中で大きさのあるコントロールを順に調べ、画面に収まらないものを集めます
#     2: 集めた一覧を返します
#   ]
#   引数: [node: 調べる親の部品（Node）]
#   戻り値: [result: はみ出した部品の名前と矩形の一覧（PackedStringArray）]
# }
func _outside_controls(node: Node) -> PackedStringArray:
	var found: PackedStringArray = []
	for child in node.get_children():
		if child is Control and child.is_visible_in_tree() and child.size.x > 0 and child.size.y > 0:
			if not SCREEN.encloses(child.get_global_rect()):
				found.append("%s%s" % [child.name, str(child.get_global_rect())])
		found.append_array(_outside_controls(child))
	return found


# {
#   責務: [_write_keys_file: 設定ファイルへ、指定した割当を上書きした既定の割当を書きます]
#   処理: [
#     1: 既定の割当を作り、指定の操作だけ差し替えます
#     2: 設定ファイルへ、音量と画面の既定値と一緒に書きます
#   ]
#   引数: [overrides: 差し替える操作IDと、割り当てるキー名の辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _write_keys_file(overrides: Dictionary) -> void:
	var keys := KeyBindings.defaults()
	for action in overrides:
		keys[action] = overrides[action]
	var path := SettingsStore.configured_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"volume": 100, "screen": "window", "keys": keys}))
	file.close()


# {
#   責務: [_password_keys: 割り当てた操作キーを、パスワード入力の中で押しても探索の操作にならず、仮名の文字として入るかを確かめます]
#   処理: [
#     1: 保存・仲間一覧・調べる・上を、G・R・T・Iへ割り当てた設定を書き、探索を開いてパスワード入力を開きます
#     2: 割り当てたキーを押し、保存・仲間一覧・調べる・移動が起きないことを確かめます
#     3: 同じキーで仮名を入力し、文字として入ることを確かめます。最後にEscで閉じ、閉じた後は割り当てたキーが探索で保存に使えることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _password_keys() -> void:
	_mark("割り当てたキーはパスワード入力の中で探索の操作にならず、仮名として入る")
	_write_keys_file({"save": "G", "roster": "R", "interact": "T", "move_up": "I"})
	await _start_field()
	field.open_password_input()
	await _frames(3)
	_check(field.password_session.active, "パスワード入力が開く")
	var start := Vector2i(field.session.x, field.session.y)
	for keycode in [KEY_G, KEY_R, KEY_T, KEY_I]:
		field.status.text = SENTINEL
		await _tap(keycode)
		var label := OS.get_keycode_string(keycode)
		_check(not _state_file_exists(PROFILE), "パスワード入力中の%sで保存されない" % label)
		_check(not field.roster_view.visible, "パスワード入力中の%sで仲間一覧が開かない" % label)
		_check(field.status.text == SENTINEL, "パスワード入力中の%sで調べない・結果欄が変わらない" % label)
		_check(Vector2i(field.session.x, field.session.y) == start, "パスワード入力中の%sで移動しない" % label)
		_check(field.password_session.active, "パスワード入力中の%sで入力が閉じない" % label)
	_check(field.password_session.input_text == "", "英字は仮名の入力として入らない（%s）" % field.password_session.input_text)
	# 仮名は、割り当てたキーと同じ物理キーでも文字として入ることを確かめます。
	for pair in [[KEY_G, "か"], [KEY_I, "い"]]:
		var event := InputEventKey.new()
		event.keycode = pair[0]
		event.physical_keycode = pair[0]
		event.unicode = (pair[1] as String).unicode_at(0)
		event.pressed = true
		Input.parse_input_event(event)
		await _frames(2)
		event.pressed = false
		Input.parse_input_event(event)
		await _frames(2)
	_check(field.password_session.input_text == "かい", "割り当てたキーで仮名（かい）が入る（%s）" % field.password_session.input_text)
	_check(not _state_file_exists(PROFILE), "仮名の入力で保存されない")
	_mark("Escで閉じた後は、割り当てたキーが探索で使える")
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(not field.password_session.active, "Escでパスワード入力を閉じる")
	await _tap(KEY_G)
	_check(_state_file_exists(PROFILE), "閉じた後のGで保存される")
	field.queue_free()
	await _frames(2)


# {
#   責務: [_layout: 960×540の画面で、メニュー・設定画面・キー一覧・キー待ちの表示が画面の中に収まることを確かめます]
#   処理: [
#     1: メニューを開き、説明文を含むメニューが画面に収まることを確かめます
#     2: 設定画面を開き、キー一覧とキー待ちの状態でも部品が画面に収まることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _layout() -> void:
	_mark("メニューと説明文が960×540に収まる")
	await _start_field()
	await _tap(KEY_ESCAPE)
	await _frames(3)
	_check(SCREEN.encloses(field.chrome.menu.get_global_rect()), "メニューが画面に収まる: %s" % str(field.chrome.menu.get_global_rect()))
	_check(
		SCREEN.encloses(field.chrome.key_help.get_global_rect()),
		"説明文が画面に収まる: %s" % str(field.chrome.key_help.get_global_rect())
	)
	_mark("設定画面とキー一覧とキー待ちの表示が960×540に収まる")
	# 設定画面は前面に出る枠なので、背面の探索の結果欄に重なるのは正しい動きです。確かめるのは、設定画面の中の部品がすべて画面内にあることです。
	# メニューを閉じずに、開いたままTabで「せってい」へ移って設定画面を開きます。閉じてから開くと、閉じたメニューのボタンにフォーカスが残るためです。
	for index in MENU_SETTINGS_INDEX:
		await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	await _frames(3)
	_check(field.settings_panel.visible, "「せってい」で設定画面が開く")
	_open_settings_then_check("設定画面")
	await _open_keys_list()
	_open_settings_then_check("キー一覧")
	await _tap(KEY_ENTER)
	_open_settings_then_check("キー待ち")
	field.queue_free()
	await _frames(2)
	_mark("閉じて開き直した後も、設定画面のフォーカスは設定画面の中にある")
	await _start_field()
	await _tap(KEY_ESCAPE)
	await _frames(3)
	await _tap(KEY_ESCAPE)
	await _frames(10)
	# メニューを閉じた後のEnterは、どの画面も開きません（閉じたメニューのボタンへ残ったフォーカスで動かないことの確認です）。
	await _tap(KEY_ENTER)
	_check(
		not field.chrome.menu.visible and not field.settings_panel.visible and not field.roster_view.visible,
		"閉じた後のEnterで何も開かない"
	)
	await _tap(KEY_ESCAPE)
	await _frames(3)
	for index in MENU_SETTINGS_INDEX:
		await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	await _frames(3)
	var focused := root.gui_get_focus_owner()
	_check(
		field.settings_panel.visible and focused != null and field.settings_panel.is_ancestor_of(focused),
		"設定画面を開いたフォーカスは設定画面の中にある（%s）" % str(focused)
	)
	field.queue_free()
	await _frames(2)
