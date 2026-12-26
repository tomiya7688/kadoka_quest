# {
#   責務: [render_place_use_shots: 隔離保存先で実レンダラーを使い、メニュー、とくぎ画面、花だん、岩の宝箱の画面をPNGへ保存します]
#   フィールド: [
#     capture_root: 呼出元が指定する検査成果物の保存先（String）
#     failed: 検査のどこかで失敗したかの記録（bool）
#   ]
# }
extends SceneTree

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
#   責務: [_run: 描画検査を実行し、失敗の有無に応じて終了コードを1回だけ決めて終了します]
#   処理: [
#     1: _render で隔離プロフィールの描画を行い、失敗を failed に記録します。
#     2: 成功時だけ結果を出力し、failed が真なら終了コード1、偽なら0でGodotを終了します。
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	await _render()
	if not failed:
		print("KADOKA_PLACE_USE_RENDER_RESULT=" + capture_root)
	quit(1 if failed else 0)


# {
#   責務: [_render: 仲間と持ち物を用意し、花だんと宝箱の前後、メニュー、とくぎ画面を描画して保存します]
#   処理: [
#     1: 隔離保存先の指定を確かめ、保存が残っていれば消さずに失敗にします。フィールド画面を起動して保存を作ります
#     2: 花だんの前、メニュー、宝箱の前、とくぎ画面の順に撮ります
#     3: ボールスライムをLv2にして特技を使い、結果と空の宝箱を撮ります
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _render() -> void:
	capture_root = OS.get_environment("KADOKA_UI_CAPTURE_ROOT").replace("\\", "/").trim_suffix("/")
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").replace("\\", "/").trim_suffix("/")
	# 一般のプロフィールへ書き込まないよう、成果物内の保存先だけを許可します。
	if capture_root.is_empty() or save_root != capture_root.path_join("savedata") or DisplayServer.get_name() == "headless":
		push_error("描画検査には実レンダラーとKADOKA_UI_CAPTURE_ROOT配下のsavedataを指定してください。")
		failed = true
		return
	# 前回の記録が残ると開ける前の絵が撮れないため、新しい保存先だけを使います。
	if DirAccess.dir_exists_absolute(save_root):
		push_error("savedataが残っています。新しいフォルダを指定してください: " + save_root)
		failed = true
		return
	DirAccess.make_dir_recursive_absolute(capture_root)
	root.size = Vector2i(960, 540)
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	if not scene.save_current_position():
		push_error("隔離プロフィールを作成できませんでした: " + scene.status.text)
		failed = true
		return
	_open_and_capture(scene, "rokuta_village", {"x": 19, "y": 7, "direction": "left"}, "flower_bed")
	await _capture("flower_bed")
	scene.chrome.toggle_menu()
	await _capture("menu")
	scene.chrome.close_menu()
	_open_and_capture(scene, "rokuta_mountain", {"x": 6, "y": 4, "direction": "left"}, "rock_chest")
	await _capture("rock_chest")
	scene.open_skills()
	await _capture("skills_starter")
	scene.skill_view.hide()
	_raise_slime(save_root)
	scene.open_skills()
	scene.skill_view.focus_first()
	await _capture("skills")
	# 一覧の先頭（ころがる）を決定キーで選び、本物の操作で仕掛けを動かします。
	await process_frame
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ENTER
		key.physical_keycode = KEY_ENTER
		key.pressed = pressed
		root.push_input(key)
		await process_frame
	await process_frame
	if scene.skill_view.visible:
		push_error("特技の仕掛けが動きませんでした: " + scene.skill_view.note.text)
		failed = true
	scene.chrome.dialogue_frame.reveal_all()
	await _capture("rock_result")


# {
#   責務: [_raise_slime: 保存済みのボールスライムをLv2にします]
#   処理: [1: 仲間の個体ファイルを調べ、ボールスライムのlevelを2にして書き戻します。無ければ失敗にします]
#   引数: [save_root: 撮影用の保存先（String）]
#   戻り値: [result: なし（void）]
# }
func _raise_slime(save_root: String) -> void:
	var folder := save_root.path_join("default/monsters")
	var raised := false
	for id: String in DirAccess.get_directories_at(folder):
		var path := folder.path_join(id).path_join("monster.json")
		var monster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if monster["species_id"] != "ball_slime":
			continue
		monster["level"] = 2
		monster["experience"] = 0
		monster["schema_version"] = 1
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(monster))
		file.close()
		raised = true
	if not raised:
		push_error("ボールスライムの保存がありません。")
		failed = true


# {
#   責務: [_open_and_capture: 地図を開き、戻り値が偽なら失敗として記録します]
#   処理: [1: scene.open_map を呼び、戻り値が偽なら push_error して failed を真にします。描画はこの関数の後で呼出元が行います。]
#   引数: [
#     scene: フィールド画面（Node）
#     map_id: 開く地図のID（String）
#     entry: 入場位置（Dictionary）
#     name: 検査画面の名前（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _open_and_capture(scene: Node, map_id: String, entry: Dictionary, name: String) -> void:
	if not scene.open_map(map_id, entry):
		push_error("地図を開けませんでした: " + map_id + " (" + name + ")")
		failed = true


# {
#   責務: [_capture: 再配置と描画の完了を待ち、現在のビューポートをPNGへ保存します]
#   処理: [1: 描画の完了を待ち、指定名で保存します。保存に失敗したら failed を真にします。]
#   引数: [name: 保存する画面名（String）]
#   戻り値: [result: なし（void）]
# }
func _capture(name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var error := image.save_png(capture_root.path_join(name + ".png"))
	if error != OK:
		push_error("検査画像を保存できませんでした: " + name)
		failed = true
