# {
#   責務: [render_wasuremono_field_shots: 隔離保存先で実レンダラーを使い、忘れもの原っぱの入口、落とし物の前、森の出口の画面をPNGへ保存します]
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
		print("KADOKA_WASUREMONO_RENDER_RESULT=" + capture_root)
	quit(1 if failed else 0)


# {
#   責務: [_render: 隔離プロフィールで忘れもの原っぱを6か所のカメラから、靴の前と入口と森の出口を描画して保存します]
#   処理: [
#     1: 隔離保存先の指定を確かめ、フィールド画面を起動します。失敗は failed に記録して戻ります。
#     2: 原っぱ全体を、歩けるマスに立った6か所のカメラから描画します。
#     3: 靴の北の道（7,5）から靴を見る画面、入口、森の出口を描画します。
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _render() -> void:
	capture_root = OS.get_environment("KADOKA_UI_CAPTURE_ROOT").replace("\\", "/").trim_suffix("/")
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").replace("\\", "/").trim_suffix("/")
	if capture_root.is_empty() or save_root != capture_root.path_join("savedata") or DisplayServer.get_name() == "headless":
		push_error("描画検査には実レンダラーとKADOKA_UI_CAPTURE_ROOT配下のsavedataを指定してください。")
		failed = true
		return
	DirAccess.make_dir_recursive_absolute(capture_root)
	# 原っぱ（26×18マス）は1画面に入らないため、カメラを6か所へ動かして撮ります（1マス64px）。
	root.size = Vector2i(1664, 1280)
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	if not scene.save_current_position():
		push_error("隔離プロフィールを作成できませんでした: " + scene.status.text)
		failed = true
		return
	_open_and_capture(scene, "wasuremono_field", {"x": 6, "y": 4, "direction": "front"}, "wasuremono_part_nw")
	await _capture("wasuremono_part_nw")
	_open_and_capture(scene, "wasuremono_field", {"x": 19, "y": 4, "direction": "front"}, "wasuremono_part_ne")
	await _capture("wasuremono_part_ne")
	_open_and_capture(scene, "wasuremono_field", {"x": 7, "y": 9, "direction": "front"}, "wasuremono_part_mw")
	await _capture("wasuremono_part_mw")
	_open_and_capture(scene, "wasuremono_field", {"x": 20, "y": 9, "direction": "front"}, "wasuremono_part_me")
	await _capture("wasuremono_part_me")
	_open_and_capture(scene, "wasuremono_field", {"x": 7, "y": 14, "direction": "front"}, "wasuremono_part_sw")
	await _capture("wasuremono_part_sw")
	_open_and_capture(scene, "wasuremono_field", {"x": 18, "y": 14, "direction": "front"}, "wasuremono_part_se")
	await _capture("wasuremono_part_se")
	_open_and_capture(scene, "wasuremono_field", {"x": 13, "y": 16, "direction": "front"}, "wasuremono_entrance")
	await _capture("wasuremono_entrance")
	_open_and_capture(scene, "wasuremono_field", {"x": 7, "y": 5, "direction": "back"}, "wasuremono_shoe")
	await _capture("wasuremono_shoe")
	_open_and_capture(scene, "fresh_forest", {"x": 28, "y": 1, "direction": "front"}, "fresh_forest_exit")
	await _capture("fresh_forest_exit")


# {
#   責務: [_open_and_capture: 指定の地図を開き、開けなければ失敗を記録します]
#   処理: [1: scene.open_mapで地図を開き、失敗したら理由を出して failed を立てます]
#   引数: [
#     scene: 実際の探索画面（Node）
#     map_id: 開く地図のID（String）
#     entry: 入る位置と向き（Dictionary）
#     name: 撮影名。失敗時の表示に使います（String）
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
