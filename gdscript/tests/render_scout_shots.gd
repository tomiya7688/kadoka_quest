# {
#   責務: [render_scout_shots: 隔離保存先で実レンダラーを使い、スカウトのコマンド、失敗、編成入り、牧場行きの画面をPNGへ保存します]
#   フィールド: [
#     capture_root: 呼出元が指定する検査成果物の保存先（String）
#     failed: 検査のどこかで失敗したかの記録（bool）
#   ]
# }
extends SceneTree

const Inventory = preload("res://application/inventory.gd")

var capture_root := ""
var failed := false


# {
#   責務: [_initialize: SceneTreeの初期化後へ描画検査を予約します]
#   処理: [1: 描画本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 描画検査を実行し、失敗の有無に応じた終了コードで終了します]
#   処理: [1: _renderの後、成功時だけ結果を出力してGodotを終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	await _render()
	if not failed:
		print("KADOKA_SCOUT_RENDER_RESULT=" + capture_root)
	quit(1 if failed else 0)


# {
#   責務: [_render: 特技と所持品のある仲間を用意し、はじまりの森のスライム戦でスカウトの各場面を撮ります]
#   処理: [
#     1: 隔離保存先の指定を確かめ、保存を作って仲間のレベルを上げ、所持品を入れます
#     2: 最初の手番を撮り、失敗の直後を撮ります
#     3: 上キーで「スカウト」へ移して決定し、編成に入った文を撮ります
#     4: 編成が4体の状態でもう一度誘い、牧場行きの文を撮ります
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _render() -> void:
	capture_root = OS.get_environment("KADOKA_UI_CAPTURE_ROOT").replace("\\", "/").trim_suffix("/")
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").replace("\\", "/").trim_suffix("/")
	# 一般のプロフィールへ書き込まないよう、成果物内の保存先だけを許可します。
	if capture_root.is_empty() or save_root != capture_root.path_join("savedata") or DisplayServer.get_name() == "headless":
		_fail("描画検査には実レンダラーとKADOKA_UI_CAPTURE_ROOT配下のsavedataを指定してください。")
		return
	if DirAccess.dir_exists_absolute(save_root):
		_fail("savedataが残っています。新しいフォルダを指定してください: " + save_root)
		return
	DirAccess.make_dir_recursive_absolute(capture_root)
	root.size = Vector2i(960, 540)
	var field: Control = load("res://scenes/field.tscn").instantiate()
	root.add_child(field)
	await process_frame
	field.set_process(false)
	if not field.open_map("greenwood") or not field.save_current_position():
		_fail("隔離プロフィールを作成できませんでした: " + field.status.text)
		return
	_raise_members(save_root.path_join(field.profile_name).path_join("monsters"))
	var inventory = Inventory.new(field.persistence.store, field.profile_name)
	if not inventory.gain("orange", 3)["ok"]:
		_fail("所持品を入れられませんでした。")
		return
	field.load_saved_position()

	var scene := await _battle(field)
	if scene == null:
		return
	await _capture("1_first_turn")
	_report_commands(scene)
	scene._roll = func() -> float: return 0.99
	await _choose_scout(scene)
	await _capture("2_failed")
	scene._roll = func() -> float: return 0.0
	await _choose_scout(scene)
	await _capture("3_joined_party")
	if field.battle_scene != null:
		_fail("1回目の成功で戦闘が終わりません。")
		return
	print("STATUS_PARTY=" + field.status.text)

	# ここまでで3体なので、もう1回誘って4体にしてから、牧場行きを撮ります。
	for index in 2:
		scene = await _battle(field)
		if scene == null:
			return
		scene._roll = func() -> float: return 0.0
		await _choose_scout(scene)
		print("STATUS_%d=%s" % [index, field.status.text])
	await _capture("4_ranch")


# {
#   責務: [_fail: 失敗を出力して記録します]
#   処理: [1: push_errorしてfailedを真にします]
#   引数: [message: 失敗の説明（String）]
#   戻り値: [result: なし（void）]
# }
func _fail(message: String) -> void:
	push_error(message)
	failed = true


# {
#   責務: [_raise_members: 保存済みの仲間をLv8にして、特技を覚えた状態にします]
#   処理: [1: 個体ファイルのlevelを書き換えます]
#   引数: [folder: 個体フォルダの親（String）]
#   戻り値: [result: なし（void）]
# }
func _raise_members(folder: String) -> void:
	for id: String in DirAccess.get_directories_at(folder):
		var path := folder.path_join(id).path_join("monster.json")
		var monster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		monster["level"] = 8
		monster["experience"] = 0
		monster["schema_version"] = 1
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(monster))
		file.close()


# {
#   責務: [_battle: スライムとの野生戦闘を始めます]
#   処理: [1: 戦闘を開始し、表示を待って戦闘画面を返します]
#   引数: [field: フィールド画面（Control）]
#   戻り値: [result: 戦闘画面。開始できなければnull（Control）]
# }
func _battle(field: Control) -> Control:
	if not field.start_wild_battle(0.0, 0.0):
		_fail("戦闘を開始できません: " + field.status.text)
		return null
	await process_frame
	await process_frame
	return field.battle_scene


# {
#   責務: [_report_commands: コマンドの名前と、欄の見える範囲に収まっているかを出力します]
#   処理: [1: 各ボタンの矩形がスクロール欄の矩形に含まれるかを調べます]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _report_commands(scene: Control) -> void:
	var area: Rect2 = scene.view.command_scroll.get_global_rect()
	for button: Button in scene.view.command_buttons:
		var rect := button.get_global_rect()
		print("COMMAND=%s rect=%s visible_in_column=%s" % [button.text, rect, area.encloses(rect)])
	print("COMMAND_AREA=%s" % area)


# {
#   責務: [_choose_scout: 上キー1回で「スカウト」へ移し、決定キーで選びます]
#   処理: [1: キーを送り、フォーカスが「スカウト」であることを確かめてから決定します]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _choose_scout(scene: Control) -> void:
	await process_frame
	await _key(KEY_UP)
	var focused := root.gui_get_focus_owner()
	if not (focused is Button and focused.text == "スカウト"):
		var names: Array = scene.view.command_buttons.map(func(button): return button.text)
		_fail("キーでスカウトへ移れません: " + str(names))
		return
	print("FOCUS=スカウト rect=%s scroll=%d" % [focused.get_global_rect(), scene.view.command_scroll.scroll_vertical])
	await _key(KEY_ENTER)


# {
#   責務: [_key: 一つのキーを押して離し、反映を待ちます]
#   処理: [1: 押下と解放を画面へ流します]
#   引数: [code: キー（Key）]
#   戻り値: [result: なし（void）]
# }
func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = pressed
		root.push_input(key)
		await process_frame
	await process_frame


# {
#   責務: [_capture: 描画の完了を待ち、現在のビューポートをPNGへ保存します]
#   処理: [1: 指定名で保存し、失敗を記録します]
#   引数: [name: 保存する画面名（String）]
#   戻り値: [result: なし（void）]
# }
func _capture(name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png(capture_root.path_join(name + ".png")) != OK:
		_fail("検査画像を保存できませんでした: " + name)
