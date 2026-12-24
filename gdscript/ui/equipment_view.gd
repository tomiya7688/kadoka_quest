# {
#   責務: [equipment_view: 1体の装備の選択肢を一覧にし、決める・戻るの操作を通知します。計算と保存はequipment_serviceへ任せます]
#   フィールド: [
#     heading: 誰の装備かの見出し（Label）
#     item_list: 選択肢の一覧（ItemList）
#     detail: 選んだ装備の説明と能力値の変化（Label）
#     result_note: 付け替えられない理由や失敗の説明（Label）
#     decide_button: 決める操作（Button）
#     back_button: ステータスへ戻る操作（Button）
#     monster_id: 表示中の個体ID（String）
#     digest: 選択肢を作った時の個体のダイジェスト（String）
#     _choices: 一覧の行と同じ順番の選択肢（Array）
#   ]
# }
# 設計書: docs/GDScript装備変更設計.md
extends VBoxContainer

signal chosen(monster_id: String, equipment_id: String, digest: String)
signal back_requested
const Style = preload("res://ui/pixel_theme.gd")
var heading: Label
var item_list: ItemList
var detail: Label
var result_note: Label
var decide_button: Button
var back_button: Button
var monster_id := ""
var digest := ""
var _choices: Array = []


# {
#   責務: [_ready: 見出し・操作説明・一覧・説明・ボタンを縦に組み立てます]
#   処理: [
#     1: 部品を配置し、決定と戻るを通知へ接続します
#     2: Tab移動を一覧・決める・戻るで循環させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	heading = Label.new()
	add_child(heading)
	var help := Label.new()
	help.text = "↑↓  えらぶ    Enter  決める    Esc  もどる"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	item_list = ItemList.new()
	item_list.custom_minimum_size.y = 140
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.item_selected.connect(_on_item_selected)
	item_list.item_activated.connect(_on_item_activated)
	add_child(item_list)
	detail = Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(detail)
	result_note = Label.new()
	result_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(result_note)
	var actions := HBoxContainer.new()
	add_child(actions)
	decide_button = Style.button("これにする")
	decide_button.pressed.connect(_on_decide_pressed)
	actions.add_child(decide_button)
	back_button = Style.button("もどる")
	back_button.pressed.connect(func(): back_requested.emit())
	actions.add_child(back_button)
	Style.cycle_focus([item_list, decide_button, back_button])


# {
#   責務: [show_options: 選択肢を一覧にし、今の装備の行を選んで一覧へフォーカスします]
#   処理: [
#     1: 行ごとに名前と、装備中または選べない理由を並べます。選べない行は薄い色にします
#     2: 今の装備の行（無ければ先頭）を選びます
#   ]
#   引数: [options: equipment_service.optionsの成功結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_options(options: Dictionary) -> void:
	monster_id = options["monster_id"]
	digest = options["digest"]
	_choices = options["choices"]
	heading.text = "%sの装備" % options["name"]
	result_note.text = ""
	item_list.clear()
	var picked := 0
	for index in _choices.size():
		var row: Dictionary = _choices[index]
		var text: String = row["name"]
		if not row["reason"].is_empty():
			text += "  （%s）" % row["reason"]
		item_list.add_item(text)
		if not row["reason"].is_empty():
			item_list.set_item_custom_fg_color(index, Style.MUTED)
		if row["current"]:
			picked = index
	item_list.select(picked)
	_on_item_selected(picked)
	item_list.grab_focus.call_deferred()


# {
#   責務: [_on_item_selected: 選んだ行の説明と能力値の変化を表示し、決めるの有効・無効を更新します]
#   処理: [
#     1: 説明と変化を改行でつなぎ、理由がある行は決められないようにします
#     2: 変化が無い行は、前後とも計算できた時だけ「変わりません」、計算できない時は「計算できません」と出します
#   ]
#   引数: [index: 一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _choices.size():
		return
	var row: Dictionary = _choices[index]
	var lines := PackedStringArray()
	if not row["description"].is_empty():
		lines.append(row["description"])
	if not row["changes"].is_empty():
		lines.append("  ".join(PackedStringArray(row["changes"])))
	elif row["reason"].is_empty():
		lines.append("能力値は変わりません。" if row["changes_known"] else "能力値の変化は計算できません。")
	detail.text = "\n".join(lines)
	decide_button.disabled = not row["reason"].is_empty()
	result_note.text = ""


# {
#   責務: [_on_item_activated: 行の決定を通知します。選べない行は理由を表示します]
#   処理: [1: 理由があれば表示し、なければ個体ID・装備ID・ダイジェストを通知します]
#   引数: [index: 一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_item_activated(index: int) -> void:
	if index < 0 or index >= _choices.size():
		return
	var row: Dictionary = _choices[index]
	if not row["reason"].is_empty():
		result_note.text = "えらべません: " + str(row["reason"])
		return
	chosen.emit(monster_id, row["id"], digest)


# {
#   責務: [_on_decide_pressed: 決めるボタンで、選んでいる行を決定します]
#   処理: [1: 選んでいる行があれば決定の処理へ渡します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_decide_pressed() -> void:
	var picked := item_list.get_selected_items()
	if not picked.is_empty():
		_on_item_activated(picked[0])
