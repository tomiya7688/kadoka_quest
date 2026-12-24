# {
#   責務: [render_orchard_shots: 隔離保存先で実レンダラーを使い、こもれび果樹園とロクター村の門の画面をPNGへ保存します]
#   フィールド: [capture_root: 呼出元が指定する検査成果物の保存先（String）]
# }
extends SceneTree

var capture_root := ""


# {
#   責務: [_initialize: SceneTreeの初期化後へ描画検査を予約します]
#   処理: [1: 描画本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 隔離プロフィールで果樹園の入口・木の列・ベンチ・村の南の門を描画して保存します]
#   処理: [
#     1: 隔離保存先の指定を確かめ、フィールド画面を起動します。
#     2: 果樹園の入口、木の列、ベンチの付近を順に描画します。
#     3: ロクター村の南の門を描画し、Godotを終了します。
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	capture_root = OS.get_environment("KADOKA_UI_CAPTURE_ROOT").replace("\\", "/").trim_suffix("/")
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").replace("\\", "/").trim_suffix("/")
	# 一般のプロフィールへ書き込まないよう、成果物内の保存先だけを許可します。
	if capture_root.is_empty() or save_root != capture_root.path_join("savedata") or DisplayServer.get_name() == "headless":
		push_error("描画検査には実レンダラーとKADOKA_UI_CAPTURE_ROOT配下のsavedataを指定してください。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(capture_root)
	root.size = Vector2i(960, 540)
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	if not scene.save_current_position():
		push_error("隔離プロフィールを作成できませんでした: " + scene.status.text)
		quit(1)
		return
	scene.open_map("komorebi_orchard", {"x": 12, "y": 2, "direction": "back"})
	await _capture("orchard_entrance")
	scene.open_map("komorebi_orchard", {"x": 5, "y": 8, "direction": "right"})
	await _capture("orchard_trees")
	scene.open_map("komorebi_orchard", {"x": 18, "y": 13, "direction": "front"})
	await _capture("orchard_bench")
	scene.open_map("rokuta_village", {"x": 14, "y": 21, "direction": "front"})
	await _capture("village_gate")
	print("KADOKA_ORCHARD_RENDER_RESULT=" + capture_root)
	quit(0)


# {
#   責務: [_capture: 再配置と描画の完了を待ち、現在のビューポートをPNGへ保存します]
#   処理: [1: 描画の完了を待ち、指定名で保存します]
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
		quit(1)
