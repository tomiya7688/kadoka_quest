# {
#   責務: [field_skill_view: 探索の「とくぎ」画面です。仲間が覚えている特技と使うMPを並べ、今いる場所の仕掛けに使います。保存はplace_useへ任せます]
#   フィールド: [
#     close_requested: 閉じる操作の通知（signal）
#     place_used: 仕掛けが動いた通知。place_useの結果を渡します（signal）
#     service: 特技の一覧と使用を担当するplace_use（RefCounted）
#     skill_list: 仲間と特技の一覧（ItemList）
#     note: 使えない理由や案内の文（Label）
#     close_button: 閉じる操作（Button）
#     _rows: 一覧の行と同じ順番のplace_use.skill_rowsの行（Array）
#   ]
# }
# 設計書: docs/GDScript場所で使う道具と特技設計.md
extends PanelContainer

signal close_requested
signal place_used(result: Dictionary)
const Style = preload("res://ui/pixel_theme.gd")
const EMPTY_TEXT := "使える特技がありません。"

var service: RefCounted
var skill_list: ItemList
var note: Label
var close_button: Button
var _rows: Array = []


# {
#   責務: [_ready: 見出し・操作説明・一覧・理由の文・閉じるボタンを縦に組み立てます]
#   処理: [1: 部品を並べ、Tab移動を画面内で循環させます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	var column := Style.modal_column(self)
	var heading := Label.new()
	heading.text = "とくぎ"
	column.add_child(heading)
	var help := Label.new()
	help.text = "↑↓  えらぶ    Enter  使う    Esc  閉じる"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(help)
	skill_list = ItemList.new()
	skill_list.custom_minimum_size.y = 140
	skill_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	skill_list.item_activated.connect(_on_activated)
	column.add_child(skill_list)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	close_button = Style.button("探索へ戻る")
	close_button.pressed.connect(func(): close_requested.emit())
	column.add_child(close_button)
	Style.cycle_focus([skill_list, close_button])


# {
#   責務: [open_with: 担当を受け取り、特技の一覧を作り直します]
#   処理: [
#     1: 担当を保持し、前回の理由の文を消します
#     2: 仲間の特技を読みます。読めなければ理由を出し、一覧は空にします
#     3: 仲間・特技・使うMP・残りMPを1行ずつ並べ、倒れた仲間には「戦闘不能」を付けます
#   ]
#   引数: [target: place_use（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func open_with(target: RefCounted) -> void:
	service = target
	skill_list.clear()
	_rows = []
	note.text = ""
	var listed: Dictionary = service.skill_rows()
	if not listed["ok"]:
		note.text = "使えません: " + str(listed["message"])
		return
	_rows = listed["rows"]
	for row: Dictionary in _rows:
		var line := (
			"%s  %s  消費MP %d  （MP %d / %d）" % [row["member_name"], row["skill_name"], row["mp_cost"], row["mp"], row["max_mp"]]
		)
		if row["hp"] <= 0:
			line += "  戦闘不能"
		skill_list.add_item(line)
	if _rows.is_empty():
		note.text = EMPTY_TEXT
	else:
		skill_list.select(0)


# {
#   責務: [focus_first: 一覧があれば一覧へ、無ければ閉じるボタンへ焦点を移します]
#   処理: [1: 行の有無で焦点の行き先を選びます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func focus_first() -> void:
	if _rows.is_empty():
		close_button.grab_focus()
	else:
		skill_list.grab_focus()


# {
#   責務: [_on_activated: 選んだ仲間の特技を今いる場所で使います]
#   処理: [
#     1: 行番号から仲間と特技を引き、担当へ使用を依頼します
#     2: 動かなければ理由を出して画面に残します。一致する仕掛けが無ければ何も減りません
#     3: 動いたら結果を通知します
#   ]
#   引数: [index: 一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_activated(index: int) -> void:
	if service == null or index < 0 or index >= _rows.size():
		return
	var row: Dictionary = _rows[index]
	var result: Dictionary = service.use_skill(row["member_id"], row["skill_id"])
	if not result["ok"]:
		note.text = str(result["message"]) if not result["matched"] else "使えません: " + str(result["message"])
		return
	place_used.emit(result)
