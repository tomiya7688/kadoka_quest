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
#     body: 選んだ種族の説明（Label）。長い時は折り返し、scrollの中で読みます
#     scroll: 説明を囲むスクロール欄（ScrollContainer）。一覧にフォーカスがある時はPageUp・PageDownで動かします
#     close_button: 閉じる操作（Button）
#   ]
# }
# 設計書: docs/GDScriptキャラクター図鑑設計.md
extends PanelContainer

signal close_requested
const Style = preload("res://ui/pixel_theme.gd")
const Book = preload("res://engine/monster_book.gd")
const LEVEL_LABELS := {"weak": "弱い", "strong": "強い", "immune": "無効", "absorb": "吸収"}
# 強い・弱いの行を並べる順番です。表に無い種類は、この後ろに並べます。
const LEVEL_ORDER := ["strong", "weak", "immune", "absorb"]
# 属性と系統の表示名です。表に無いIDは、そのままIDを表示します（MODの追加分のため）。
const ELEMENT_LABELS := {
	"fire": "火",
	"water": "水",
	"earth": "土",
	"ice": "氷",
	"wind": "風",
	"thunder": "雷",
	"light": "光",
	"dark": "闇",
	"mental": "精神",
	"poison": "毒",
	"paralysis": "まひ",
}
const FAMILY_LABELS := {
	"slime": "スライム", "ghost": "おばけ", "round_ghost": "丸いおばけ", "human": "人間", "plant": "植物", "beast": "動物", "fire": "炎"
}
# 状態異常の表示名です。Python版の表（battle_renderer.py）と同じ名前にします。表に無いIDは、そのままIDを表示します。
const STATUS_LABELS := {"bleeding": "出血", "poison": "毒", "sleep": "眠り", "paralysis": "まひ"}
var _portrait_source: Callable
var _rows: Array = []
var _selected := -1
var heading: Label
var counter: Label
var notice: Label
var list: ItemList
var portrait: TextureRect
var body: Label
var scroll: ScrollContainer
var close_button: Button


# {
#   責務: [_ready: 見出し・一覧・絵・説明・閉じるボタンを組み立てます]
#   処理: [
#     1: 見出し・見つけた数・理由を縦に並べます
#     2: 左に一覧、右に絵（左上）と説明を置きます。説明はスクロールで読めるようにします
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
	list.custom_minimum_size = Vector2(240, 200)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(_show_row)
	row.add_child(list)
	# 絵は説明の横に小さく置き、名前・系統・生息地・説明を縦の高さに収めます。
	var detail := HBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(96, 96)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	detail.add_child(portrait)
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	# 理由が無い時は行を取らないよう、お知らせを隠します。
	notice.visible = not notice.text.is_empty()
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
#   責務: [_label_of: IDを表示名へ変えます。表に無いIDは、そのままIDを返します]
#   処理: [
#     1: 表にIDがあれば、表示名を返します
#     2: 表に無ければ、IDをそのまま返します
#   ]
#   引数: [
#     table: IDから表示名への辞書（Dictionary）
#     id: 表示したいID（String）
#   ]
#   戻り値: [result: 表示する文字（String）]
# }
static func _label_of(table: Dictionary, id: String) -> String:
	return str(table.get(id, id))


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
		"系統: " + _label_of(FAMILY_LABELS, str(detail.get("family", ""))),
		"生息地: " + ("、".join(places) if not places.is_empty() else "なし"),
		"",
		str(detail.get("description", "")),
	]
	if row.get("battled", false):
		lines.append("")
		var resistances: Array = detail.get("resistances", [])
		var statuses: Array = detail.get("status_resistances", [])
		if resistances.is_empty() and statuses.is_empty():
			lines.append("特に強い・弱いはありません")
		for text: String in _resistance_text(resistances, ELEMENT_LABELS, ""):
			lines.append(text)
		for text: String in _resistance_text(statuses, STATUS_LABELS, "状態・"):
			lines.append(text)
	if row.get("acquired", false):
		lines.append("")
		lines.append("スカウト: " + ("できる" if detail.get("scoutable", false) else "できない"))
	body.text = "\n".join(lines)
	# 別の種族を選んだら、説明欄は先頭へ戻します。
	scroll.scroll_vertical = 0


# {
#   責務: [_resistance_text: 属性または状態異常の強さ・弱さなどを、種類ごとに1行へまとめた文の配列にします]
#   処理: [
#     1: 表示名を、種類（強い・弱い・無効・吸収）ごとに集めます。表に無いIDは、そのままのIDを使います
#     2: 種類の順に、「強い: 火、氷」のような1行にします。前置きがあれば先頭に付けます。表に無い種類は最後に並べます
#   ]
#   引数: [
#     resistances: elementとlevelを持つ辞書の配列（Array）
#     labels: IDから表示名への辞書（Dictionary）
#     prefix: 行の前に付ける文字（String）。属性は空、状態異常は「状態・」です
#   ]
#   戻り値: [result: 1種類1行の文の配列（Array）]
# }
static func _resistance_text(resistances: Array, labels: Dictionary, prefix: String) -> Array:
	var groups := {}
	for line: Dictionary in resistances:
		var level := str(line.get("level", ""))
		if not groups.has(level):
			groups[level] = []
		groups[level].append(_label_of(labels, str(line.get("element", ""))))
	var levels: Array = LEVEL_ORDER.duplicate()
	for level in groups.keys():
		if not level in levels:
			levels.append(level)
	var texts: Array = []
	for level in levels:
		if groups.has(level):
			texts.append("%s%s: %s" % [prefix, LEVEL_LABELS.get(level, level), "、".join(groups[level])])
	return texts


# {
#   責務: [_input: 一覧にフォーカスがある時のPageUp・PageDownで、説明欄を一画面ぶん動かします]
#   処理: [
#     1: 図鑑が表示中で一覧にフォーカスがあり、PageUpかPageDownの押下（繰り返しを除く）の時だけ処理します
#     2: 説明欄の表示高さの8割だけ上下にずらし、範囲の中に収めて入力を消費します
#   ]
#   引数: [event: 入力イベント（InputEvent）]
#   戻り値: [result: なし（void）]
# }
func _input(event: InputEvent) -> void:
	if not visible or not list.has_focus():
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var direction := 0
	if event.physical_keycode == KEY_PAGEDOWN:
		direction = 1
	elif event.physical_keycode == KEY_PAGEUP:
		direction = -1
	else:
		return
	var bar := scroll.get_v_scroll_bar()
	var page := int(0.8 * scroll.size.y)
	scroll.scroll_vertical = clampi(scroll.scroll_vertical + direction * page, 0, maxi(0, int(bar.max_value - bar.page)))
	get_viewport().set_input_as_handled()
