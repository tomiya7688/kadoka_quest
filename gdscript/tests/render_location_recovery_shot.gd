# {
#   責務: [render_location_recovery_shot: 壁の中の保存位置を読んだ直後の本物のフィールド画面を1枚PNGへ保存し、表示された文言を報告します]
#   フィールド: [
#     capture_root: 画像の保存先（String）
#   ]
# }
extends SceneTree
## 壁の中の保存位置を読んだ直後の本物のフィールド画面を1枚PNGへ保存し、表示された文言を報告します。

const FIELD_SCENE := "res://scenes/field.tscn"
const STATUS_PREFIX := "KADOKA_LOCATION_SHOT_STATUS="
const NOTICE := "通れなくなった位置のため、近くのマスへ移しました。"


# {
#   責務: [_initialize: 描画の準備が済んでから、撮影の処理を1回だけ呼び出します]
#   処理: [1: 撮影の処理を遅延して呼び出します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 本物の描画で画面を開き、PNGを保存して、知らせが出たかで終了コードを決めます]
#   処理: [
#     1: 保存先を確かめ、フィールド画面を開いて2フレーム待ちます
#     2: 描画された画面をPNGへ保存し、表示された文言をbase64で出力します
#     3: 保存に成功し、知らせが文言に含まれる時だけ終了コード0で終えます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var capture_root := OS.get_environment("KADOKA_UI_CAPTURE_ROOT").replace("\\", "/").trim_suffix("/")
	if capture_root.is_empty() or DisplayServer.get_name() == "headless":
		push_error("撮影には実レンダラーとKADOKA_UI_CAPTURE_ROOTの指定が必要です。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(capture_root)
	root.size = Vector2i(960, 540)
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var saved := image.save_png(capture_root.path_join("location_recovery_start.png"))
	var status: String = field.status.text
	print(STATUS_PREFIX + Marshalls.utf8_to_base64(status))
	quit(0 if saved == OK and status.contains(NOTICE) else 1)
