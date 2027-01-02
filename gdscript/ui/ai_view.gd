# {
#   責務: [ai_view: 1体のAIの設定を表示し、行動指針の切り替え・初期化・戻るの操作を通知します。計算と保存はai_editへ任せます]
#   フィールド: [
#     heading: 誰のAIかの見出し（Label）
#     body: 行動指針とAI傾向の本文（Label）
#     result_note: 変えられない理由や結果の説明（Label）
#     next_button: 行動指針を切り替える操作（Button）
#     reset_button: AIを初期化する操作（Button）
#     back_button: ステータスへ戻る操作（Button）
#     monster_id: 表示中の個体ID（String）
#     digest: 選択肢を作った時のAIのダイジェスト（String）
#   ]
# }
# 設計書: docs/GDScript個体AI変更設計.md
extends VBoxContainer

signal tactic_requested(monster_id: String, digest: String)
signal reset_requested(monster_id: String, digest: String)
signal back_requested
const Style = preload("res://ui/pixel_theme.gd")
var heading: Label
var body: Label
var result_note: Label
var next_button: Button
var reset_button: Button
var back_button: Button
var monster_id := ""
var digest := ""


# {
#   責務: [_ready: 見出し・操作説明・本文・結果・ボタンを縦に組み立てます]
#   処理: [
#     1: 部品を配置し、切り替え・初期化・戻るを通知へ接続します
#     2: Tab移動を切り替え・初期化・戻るで循環させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	heading = Label.new()
	add_child(heading)
	var help := Label.new()
	help.text = "Enter  決定    Esc  もどる"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	body = Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_constant_override("line_spacing", 6)
	add_child(body)
	result_note = Label.new()
	result_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(result_note)
	var actions := HBoxContainer.new()
	add_child(actions)
	next_button = Style.button("行動指針を切り替える")
	next_button.pressed.connect(_on_next_pressed)
	actions.add_child(next_button)
	reset_button = Style.button("AIを初期化する")
	reset_button.pressed.connect(_on_reset_pressed)
	actions.add_child(reset_button)
	back_button = Style.button("もどる")
	back_button.pressed.connect(func(): back_requested.emit())
	actions.add_child(back_button)
	Style.cycle_focus([next_button, reset_button, back_button])


# {
#   責務: [show_options: AIの設定を表示し、行動指針を切り替えるボタンへフォーカスします]
#   処理: [
#     1: 個体IDとダイジェストを控え、見出しと本文を組み立てます
#     2: 前の操作の結果の文を消し、切り替えボタンへ遅延してフォーカスします
#   ]
#   引数: [options: ai_edit.optionsの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_options(options: Dictionary) -> void:
	monster_id = str(options["monster_id"])
	digest = str(options["digest"])
	heading.text = "%sのAI" % str(options["name"])
	var lines: PackedStringArray = [
		"行動指針: %s（%s）" % [str(options["tactic_label"]), str(options["tactic"])],
		"種族のAI傾向: %s / 保存済みのAI傾向: %s" % [str(options["profile"]), str(options["ai_profile"])],
		"戦闘回数: %s回 / 行動回数: %s回" % [str(options["battles"]), str(options["actions"])],
		"行動指針を切り替えると、次の順へ進みます: バランス → 積極的 → 慎重 → 多彩 → バランス。",
		"AIを初期化すると、戦闘で覚えた判断の重みと回数が初期状態へ戻ります。名前・Lv・＋・装備はそのままです。",
	]
	body.text = "\n".join(lines)
	result_note.text = ""
	next_button.grab_focus.call_deferred()


# {
#   責務: [_on_next_pressed: 行動指針の切り替えを、表示中の個体のIDとダイジェストで通知します]
#   処理: [1: 個体IDが空なら何もせず、そうでなければ切り替えを通知します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_next_pressed() -> void:
	if monster_id.is_empty():
		return
	tactic_requested.emit(monster_id, digest)


# {
#   責務: [_on_reset_pressed: AIの初期化を、表示中の個体のIDとダイジェストで通知します]
#   処理: [1: 個体IDが空なら何もせず、そうでなければ初期化を通知します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_reset_pressed() -> void:
	if monster_id.is_empty():
		return
	reset_requested.emit(monster_id, digest)
