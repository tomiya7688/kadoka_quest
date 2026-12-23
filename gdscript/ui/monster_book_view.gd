# {
#   責務: [monster_book_view: フィールドの図鑑画面です。左に種族の一覧、右に選んだ種族の絵と説明を表示します。記録は変えず、閉じる要求を通知するだけです]
#   フィールド: [
#     close_requested: 閉じる操作の通知（signal）
#     _portrait_source: 種族IDから絵を返す関数（Callable）。未設定なら絵を出しません
#     _rows: 一覧の項目（Array）。表示の順番と同じです
#     _selected: 選んでいる一覧の位置（int）。無ければ-1です
#     heading: 見出し（Label）
#     counter: 見つけた数と全体の数（Label）
#     notice: 図鑑の理由を出す行（Label）。空文字なら何も出しません
#     list: 種族の一覧（ItemList）。未発見は「？？？」だけを出します
#     portrait: 選んだ種族の絵（TextureRect）
#     body: 選んだ種族の説明（Label）。長い時は折り返し、外側のスクロールで読みます
#     close_button: 閉じる操作（Button）
#   ]
# }
# 設計書: docs/GDScriptキャラクター図鑑設計.md
extends PanelContainer

signal close_requested
const Style = preload("res://ui/pixel_theme.gd")
const Book = preload("res://engine/monster_book.gd")
const LEVEL_LABELS := {"weak": "弱い", "strong": "強い", "immune": "無効", "absorb": "吸収"}
var _portrait_source: Callable
var _rows: Array = []
var _selected := -1
var heading: Label
var counter: Label
var notice: Label
var list: ItemList
var portrait: TextureRect
var body: Label
var close_button: Button


# {
#   責務: [_ready: 見出し・一覧・絵・説明・閉じるボタンを組み立てます]
#   処理: [
#     1: 見出し・見つけた数・理由を縦に並べます
#     2: 左に一覧、右に絵と説明を置きます。説明はスクロールで読めるようにします
#     3: 一覧の選択を説明へ接続し、Tabの移動を閉じるまで循環させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	var column := Style.modal_column(self)
	heading = Label.new()
	heading.text = "KADOKA QUEST  /  図鑑"
	column.add_child(heading)
	counter = Label.new()
	column.add_child(counter)
	notice = Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_color_override("font_color", Style.MUTED)
	column.add_child(notice)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(row)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(260, 260)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(_show_row)
	row.add_child(list)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(128, 128)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	detail.add_child(portrait)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 160)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail.add_child(scroll)
	body = Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	close_button = Style.button("閉じる  [Esc]")
	close_button.pressed.connect(func() -> void: close_requested.emit())
	column.add_child(close_button)
	var focusables: Array[Control] = [list, close_button]
	Style.cycle_focus(focusables)


# {
#   責務: [set_portrait_source: 種族IDから絵を返す関数を受け取ります]
#   処理: [1: 受け取った関数を保持します。次に一覧を表示する時から使います]
#   引数: [source: 種族IDを受け取りTextureか空を返す関数（Callable）]
#   戻り値: [result: なし（void）]
# }
func set_portrait_source(source: Callable) -> void:
	_portrait_source = source


# {
#   責務: [show_data: 図鑑の一覧と見つけた数を画面へ出し、先頭の種族を選びます]
#   処理: [
#     1: 見つけた数・全体の数と理由を出します
#     2: 一覧を作り直し、先頭の種族の説明を出します。一覧が空なら、その旨を出します
#   ]
#   引数: [data: Book.rowsと同じ形の辞書（found・total・rows・notice）（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func show_data(data: Dictionary) -> void:
	_rows = data.get("rows", [])
	counter.text = "見つけた数  %d / %d" % [int(data.get("found", 0)), int(data.get("total", 0))]
	notice.text = str(data.get("notice", ""))
	list.clear()
	_selected = -1
	for row: Dictionary in _rows:
		list.add_item(str(row.get("label", Book.UNKNOWN_LABEL)))
	if _rows.is_empty():
		body.text = "まだ種族の情報がありません。"
		portrait.texture = null
		return
	list.select(0)
	_show_row(0)


# {
#   責務: [row_count: 一覧の項目数を返します。画面の確認用です]
#   処理: [1: 保持している項目の数を返します]
#   引数: []
#   戻り値: [result: 項目数（int）]
# }
func row_count() -> int:
	return _rows.size()


# {
#   責務: [_show_row: 選んだ種族の絵と説明を出します。未発見の種族は「？？？」だけを出し、名前・絵・IDは出しません]
#   処理: [
#     1: 範囲外の位置は無視します
#     2: 未発見なら「？？？」だけを出して絵を消します
#     3: 発見済みなら絵と、名前・系統・生息地・説明を出します。戦った種族は属性の強さと弱さを、仲間にした種族はスカウトの可否も出します
#   ]
#   引数: [index: 一覧の位置（int）]
#   戻り値: [result: なし（void）]
# }
func _show_row(index: int) -> void:
	if index < 0 or index >= _rows.size():
		return
	_selected = index
	var row: Dictionary = _rows[index]
	if not row.get("seen", false):
		portrait.texture = null
		body.text = Book.UNKNOWN_LABEL
		return
	portrait.texture = _portrait_source.call(str(row.get("id", ""))) if _portrait_source.is_valid() else null
	var detail: Dictionary = row.get("detail", {})
	var places: Array = detail.get("habitats", [])
	var lines: Array[String] = [
		"名前: " + str(detail.get("name", "")),
		"系統: " + str(detail.get("family", "")),
		"生息地: " + ("、".join(places) if not places.is_empty() else "なし"),
		"",
		str(detail.get("description", "")),
	]
	if row.get("battled", false):
		lines.append("")
		lines.append("属性:")
		var resistances: Array = detail.get("resistances", [])
		if resistances.is_empty():
			lines.append("  特に強い・弱いはありません")
		for line: Dictionary in resistances:
			var level := str(line.get("level", ""))
			lines.append("  %s: %s" % [str(line.get("element", "")), LEVEL_LABELS.get(level, level)])
	if row.get("acquired", false):
		lines.append("")
		lines.append("スカウト: " + ("できる" if detail.get("scoutable", false) else "できない"))
	body.text = "\n".join(lines)
