# {
#   責務: [rename_view: 1体の名前を入力し、決定・戻るの操作を通知します。検査と保存はname_editへ任せます]
#   フィールド: [
#     heading: 誰の名前かの見出し（Label）
#     input: 名前の入力欄（LineEdit）
#     note: 変えられない理由や結果の説明（Label）
#     decide_button: 名前にする操作（Button）
#     back_button: ステータスへ戻る操作（Button）
#     monster_id: 表示中の個体ID（String）
#     digest: 名前を読んだ時の個体のダイジェスト（String）
#   ]
# }
# 設計書: docs/GDScript個体名変更設計.md
extends VBoxContainer

signal chosen(monster_id: String, name: String, digest: String)
signal back_requested
const Style = preload("res://ui/pixel_theme.gd")
var heading: Label
var input: LineEdit
var note: Label
var decide_button: Button
var back_button: Button
var monster_id := ""
var digest := ""


# {
#   責務: [_ready: 見出し・入力欄・結果・ボタンを縦に組み立てます]
#   処理: [
#     1: 部品を配置し、決定と戻るを通知へ接続します
#     2: Tab移動を入力欄・決定・戻るで循環させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	heading = Label.new()
	add_child(heading)
	var help := Label.new()
	help.text = "名前を入力して Enter で決定    Esc  もどる"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	input = LineEdit.new()
	input.keep_editing_on_text_submit = true
	input.text_submitted.connect(func(_text: String): _on_decide_pressed())
	add_child(input)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(note)
	var actions := HBoxContainer.new()
	add_child(actions)
	decide_button = Style.button("この名前にする")
	decide_button.pressed.connect(_on_decide_pressed)
	actions.add_child(decide_button)
	back_button = Style.button("もどる")
	back_button.pressed.connect(func(): back_requested.emit())
	actions.add_child(back_button)
	Style.cycle_focus([input, decide_button, back_button])


# {
#   責務: [show_options: 今の名前を入力欄へ入れ、選んだ状態で入力できるようにします]
#   処理: [
#     1: 個体IDとダイジェストを控え、見出しを設定します
#     2: 今の名前を入れ、全体を選んでから入力欄へフォーカスします
#     3: 入力欄に上限（max_length）は設けません。前後の空白込みで切ると有効な名前が短く保存されるため、超過は決定時にname_editが理由つきで拒否します
#   ]
#   引数: [options: name_edit.optionsの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_options(options: Dictionary) -> void:
	monster_id = str(options["monster_id"])
	digest = str(options["digest"])
	heading.text = "%sの名前（%d文字まで）" % [str(options["name"]), int(options["max_length"])]
	input.text = str(options["name"])
	input.select_all()
	note.text = ""
	input.grab_focus.call_deferred()


# {
#   責務: [_on_decide_pressed: 入力中の名前を、表示中の個体のIDとダイジェストで通知します]
#   処理: [1: 個体IDが空なら何もせず、そうでなければ入力をそのまま通知します（検査は保存側で行います）]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_decide_pressed() -> void:
	if monster_id.is_empty():
		return
	chosen.emit(monster_id, input.text, digest)
