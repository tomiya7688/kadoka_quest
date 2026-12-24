# {
#   責務: [render_dialogue_frame: 会話枠の4つの場面を960×540の実レンダラーでPNGに保存します。自動判定はせず、目視用の成果物だけを作ります。]
#   フィールド: [shots_root: PNGを保存する先（String）]
# }
extends SceneTree

const Style = preload("res://ui/pixel_theme.gd")
const LONG_TEXT := "ここはとても長い本文です。4行に収まらない文字を読み進めるための例文を、わざと続けて書いています。"
var shots_root := ""


# {
#   責務: [_initialize: 描画の保存を、SceneTreeの初期化後へ予約します。]
#   処理: [1: 描画本体を遅延実行します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 保存先を確かめ、会話枠の4場面を順に描画してPNGを保存します。]
#   処理: [
#     1: 保存先の環境変数を読み、無ければ終了コード1で止めます。
#     2: 960×540の画面に会話枠を置き、4場面を順に描画します。
#     3: 保存を終えてGodotを終了します。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	shots_root = OS.get_environment("KADOKA_DIALOGUE_SHOTS").replace("\\", "/").trim_suffix("/")
	if shots_root.is_empty():
		push_error("KADOKA_DIALOGUE_SHOTS を指定してください。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(shots_root)
	Style.ensure_gamepad_actions()
	root.size = Vector2i(960, 540)
	var surface := Control.new()
	root.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.theme = Style.create()
	var bg := ColorRect.new()
	bg.color = Color("#2b2b2b")
	surface.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var chrome = load("res://ui/field_chrome.gd").new()
	surface.add_child(chrome)
	await process_frame
	chrome.show_dialogue("まる", "どうする？")
	chrome.dialogue_frame.reveal_all()
	await _capture("name_short")
	chrome.show_dialogue("", LONG_TEXT.repeat(2))
	chrome.dialogue_frame.reveal_all()
	await _capture("no_name_long")
	chrome.show_dialogue("まる", "どうする？", ["はなす", "たたかう", "にげる", "まもる"])
	chrome.dialogue_frame.reveal_all()
	await _capture("choices_four")
	chrome.show_dialogue("まる", LONG_TEXT)
	chrome.dialogue_frame.advance_typing(0.6)
	await _capture("typing_mid")
	surface.queue_free()
	await process_frame
	print("KADOKA_DIALOGUE_SHOTS_RESULT=" + shots_root)
	quit(0)


# {
#   責務: [_capture: 描画の完了を待ち、現在の画面をPNGへ保存します。]
#   処理: [1: 再配置と描画を待ってから、ビューポートの画素を指定名で保存します。]
#   引数: [name: 保存する場面名]
#   戻り値: [result: なし]
# }
func _capture(name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var error := image.save_png(shots_root.path_join(name + ".png"))
	if error != OK:
		push_error("画像を保存できませんでした: " + name)
		quit(1)
