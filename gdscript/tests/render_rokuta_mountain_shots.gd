# {
#   責務: [render_rokuta_mountain_shots: 隔離保存先で実レンダラーを使い、ロクター山道・ロクター村・はじまりの街の画面をPNGへ保存します]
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
		print("KADOKA_ROKUTA_RENDER_RESULT=" + capture_root)
	quit(1 if failed else 0)


# {
#   責務: [_render: 隔離プロフィールで山道の入口・折返し・山小屋・北の端、村の東門と宿屋、街の宿屋を描画して保存します]
#   処理: [
#     1: 隔離保存先の指定を確かめ、フィールド画面を起動します。失敗は failed に記録して戻ります。
#     2: 山道の入口、折返し、山小屋、北の端を順に描画します。
#     3: ロクター村の東門と宿屋、はじまりの街の宿屋を描画します。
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
	_open_and_capture(scene, "rokuta_mountain", {"x": 15, "y": 34, "direction": "back"}, "mountain_entrance")
	await _capture("mountain_entrance")
	_open_and_capture(scene, "rokuta_mountain", {"x": 4, "y": 28, "direction": "front"}, "mountain_switchback")
	await _capture("mountain_switchback")
	_open_and_capture(scene, "rokuta_mountain", {"x": 10, "y": 4, "direction": "front"}, "mountain_inn")
	await _capture("mountain_inn")
	_open_and_capture(scene, "rokuta_mountain", {"x": 8, "y": 3, "direction": "front"}, "mountain_north_end")
	await _capture("mountain_north_end")
	_open_and_capture(scene, "rokuta_village", {"x": 34, "y": 12, "direction": "right"}, "village_east_gate")
	await _capture("village_east_gate")
	_open_and_capture(scene, "rokuta_village", {"x": 21, "y": 4, "direction": "front"}, "village_inn")
	await _capture("village_inn")
	_open_and_capture(scene, "starting_town", {"x": 27, "y": 21, "direction": "front"}, "starting_town_inn")
	await _capture("starting_town_inn")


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
