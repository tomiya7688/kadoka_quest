# {
#   責務: [render_rokuta_mountain_shots: 隔離保存先で実レンダラーを使い、ロクター山道・ロクター村・はじまりの街の画面をPNGへ保存します]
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
#   責務: [_run: 隔離プロフィールで山道の入口・折返し・山小屋・北の端、村の東門と宿屋、街の宿屋を描画して保存します]
#   処理: [
#     1: 隔離保存先の指定を確かめ、フィールド画面を起動します。
#     2: 山道の入口、折返し、山小屋、北の端を順に描画します。
#     3: ロクター村の東門と宿屋、はじまりの街の宿屋を描画し、Godotを終了します。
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
	scene.open_map("rokuta_mountain", {"x": 15, "y": 34, "direction": "back"})
	await _capture("mountain_entrance")
	scene.open_map("rokuta_mountain", {"x": 4, "y": 28, "direction": "front"})
	await _capture("mountain_switchback")
	scene.open_map("rokuta_mountain", {"x": 10, "y": 4, "direction": "front"})
	await _capture("mountain_inn")
	scene.open_map("rokuta_mountain", {"x": 8, "y": 3, "direction": "front"})
	await _capture("mountain_north_end")
	scene.open_map("rokuta_village", {"x": 34, "y": 12, "direction": "right"})
	await _capture("village_east_gate")
	scene.open_map("rokuta_village", {"x": 21, "y": 4, "direction": "front"})
	await _capture("village_inn")
	scene.open_map("starting_town", {"x": 27, "y": 21, "direction": "front"})
	await _capture("starting_town_inn")
	print("KADOKA_ROKUTA_RENDER_RESULT=" + capture_root)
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
