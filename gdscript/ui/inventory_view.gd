# {
#   責務: [inventory_view: フィールドの所持品画面です。持っている道具の一覧・説明・並べ替え・みかんをまとめる操作を表示します。道具の使用はしません]
#   フィールド: [
#     close_requested: 閉じる操作の通知（signal）
#     inventory: 所持品の読込・保存を行うInventory（RefCounted）
#     catalog: 道具IDごとの名前と説明（Dictionary）
#     item_list: 持っている道具の一覧（ItemList）
#     detail: 選んだ道具の名前と効果の説明（Label）
#     bundle_note: まとめるが選べない理由（Label）
#     bundle_button: まとめる操作（Button）
#     sort_button: 並べ替えの切替（Button）
#     close_button: 閉じる操作（Button）
#     heading: 見出し（Label）
#     gold_label: 所持金の表示（Label）。読めない時は空文字にします
#     sort_mode: 並べ方。nameは名前順、countは個数の多い順（String）
#     _ids: 一覧の行と同じ順番の道具ID（Array）
#   ]
# }
# 設計書: docs/GDScript所持品設計.md
extends PanelContainer

signal close_requested
const Style = preload("res://ui/pixel_theme.gd")
const Contract = preload("res://engine/inventory_contract.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const TOOLS_PATH := "data/items/tools.json"
const BUNDLE_TOOL := "kago"
const BUNDLE_SOURCE := "orange"
const BUNDLE_SOURCE_COUNT := 3
const BUNDLE_RESULT := "orange_bundle"
var inventory: RefCounted
var catalog: Dictionary = {}
var item_list: ItemList
var detail: Label
var bundle_note: Label
var bundle_button: Button
var sort_button: Button
var close_button: Button
var heading: Label
var gold_label: Label
var sort_mode := "name"
var _ids: Array = []


# {
#   責務: [_ready: 見出し・一覧・説明・操作ボタンを縦に組み立てます]
#   処理: [
#     1: 見出し、操作説明、一覧、説明、まとめる理由を並べます
#     2: 並べ替え・まとめる・閉じるの順にボタンを置き、Tab移動を循環させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	var column := Style.modal_column(self)
	heading = Label.new()
	heading.text = "もちもの"
	column.add_child(heading)
	# 所持金は見出しの下に出します。読めない時は空文字にします。
	gold_label = Label.new()
	column.add_child(gold_label)
	var help := Label.new()
	help.text = "↑↓  えらぶ    Enter  ボタンを押す    Esc  閉じる"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(help)
	item_list = ItemList.new()
	item_list.custom_minimum_size.y = 140
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.item_selected.connect(_on_item_selected)
	column.add_child(item_list)
	detail = Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail)
	bundle_note = Label.new()
	bundle_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bundle_note.add_theme_color_override("font_color", Style.MUTED)
	column.add_child(bundle_note)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	sort_button = Style.button("")
	sort_button.pressed.connect(toggle_sort)
	actions.add_child(sort_button)
	bundle_button = Style.button("まとめる")
	bundle_button.pressed.connect(bundle)
	actions.add_child(bundle_button)
	close_button = Style.button("探索へ戻る")
	close_button.pressed.connect(func(): close_requested.emit())
	actions.add_child(close_button)
	Style.cycle_focus([item_list, sort_button, bundle_button, close_button])
	_update_sort_label()


# {
#   責務: [configure: 所持品の読込先と、道具の名前・説明の定義を設定します]
#   処理: [
#     1: 所持品を保持します
#     2: fruits.jsonとtools.jsonを読み、道具IDごとの名前と説明にまとめます。読めないファイルは無視し、IDをそのまま表示します
#   ]
#   引数: [
#     target: Inventory（RefCounted）
#     content_root: data/items/を含むコンテンツのルート（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func configure(target: RefCounted, content_root: String) -> void:
	inventory = target
	catalog = {}
	var fruits: Dictionary = FruitCatalog.load_file(content_root.path_join(FruitCatalog.FRUITS_PATH))
	if fruits.get("ok", false):
		for id: String in fruits["items"]:
			var entry: Dictionary = fruits["items"][id]
			var percent := int(round(float(entry["heal_rate"]) * 100.0))
			catalog[id] = {"name": entry["name"], "description": "食べると、最大HPの%d%%ほどを回復します（戦闘で使えます）。" % percent}
	var tools: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_root.path_join(TOOLS_PATH)))
	if tools is Dictionary and tools.get("items") is Dictionary:
		for id: Variant in tools["items"]:
			var entry: Variant = tools["items"][id]
			if id is String and entry is Dictionary and entry.get("name") is String:
				catalog[id] = {"name": entry["name"], "description": str(entry.get("description", ""))}


# {
#   責務: [display_name: 道具IDから表示名を返します]
#   処理: [1: 定義があれば名前、なければIDを返します]
#   引数: [id: 道具ID（String）]
#   戻り値: [result: 表示名（String）]
# }
func display_name(id: String) -> String:
	return str(catalog.get(id, {}).get("name", id))


# {
#   責務: [refresh: 所持品を読み直して一覧・説明・まとめる操作を更新します]
#   処理: [
#     1: 所持品を読み、失敗なら理由を表示して一覧を空にします
#     2: 個数が1以上の道具を、並び順に従って一覧へ並べます
#     3: 先頭を選び、説明とまとめる操作を更新します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func refresh() -> void:
	item_list.clear()
	_ids = []
	var loaded: Dictionary = inventory.load_items() if inventory != null else {"ok": false, "message": "所持品を読めません。"}
	if not loaded["ok"]:
		heading.text = "もちもの"
		gold_label.text = ""
		detail.text = "所持品を読めません: " + str(loaded.get("message", ""))
		_update_bundle({})
		return
	gold_label.text = "所持金: %dゴールド" % int(loaded["gold"])
	var items: Dictionary = loaded["items"]
	for id: String in items:
		if int(items[id]) > 0:
			_ids.append(id)
	# 名前順は表示名の文字コード順、個数順は多い順で、同数なら名前順です。入手順はセーブに記録がないため作りません。
	_ids.sort_custom(func(a: String, b: String) -> bool: return display_name(a) < display_name(b))
	if sort_mode == "count":
		_ids.sort_custom(func(a: String, b: String) -> bool: return int(items[a]) > int(items[b]))
	for id: String in _ids:
		item_list.add_item("%s  x%d" % [display_name(id), int(items[id])])
	heading.text = "もちもの（%d種類）" % _ids.size()
	if _ids.is_empty():
		detail.text = "道具を持っていません。"
	else:
		item_list.select(0)
		_on_item_selected(0)
	_update_bundle(items)


# {
#   責務: [toggle_sort: 並べ方を名前順と個数順で切り替えて一覧を作り直します]
#   処理: [1: 並べ方を反転し、ボタン表示と一覧を更新します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func toggle_sort() -> void:
	sort_mode = "count" if sort_mode == "name" else "name"
	_update_sort_label()
	refresh()


# {
#   責務: [_update_sort_label: 並べ替えボタンの表示を現在の並べ方に合わせます]
#   処理: [1: 並べ方に応じた文言を設定します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _update_sort_label() -> void:
	if sort_button != null:
		sort_button.text = "ならび: 名前順" if sort_mode == "name" else "ならび: 個数順"


# {
#   責務: [_on_item_selected: 選んだ道具の名前と効果の説明を表示します]
#   処理: [1: 行番号から道具IDを引き、名前と説明を設定します]
#   引数: [index: 一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _ids.size():
		return
	var id: String = _ids[index]
	var description := str(catalog.get(id, {}).get("description", ""))
	detail.text = display_name(id) + "\n" + (description if not description.is_empty() else "説明はありません。")


# {
#   責務: [bundle_reason: みかんをまとめられない理由を返します]
#   処理: [1: カゴとみかんの個数を調べ、足りないものを説明します]
#   引数: [items: 道具IDごとの個数（Dictionary）]
#   戻り値: [result: まとめられる時は空文字、できない時は理由（String）]
# }
func bundle_reason(items: Dictionary) -> String:
	if int(items.get(BUNDLE_TOOL, 0)) < 1:
		return "カゴが必要です。"
	if int(items.get(BUNDLE_SOURCE, 0)) < BUNDLE_SOURCE_COUNT:
		return "みかんが%d個必要です（いま%d個）。" % [BUNDLE_SOURCE_COUNT, int(items.get(BUNDLE_SOURCE, 0))]
	return ""


# {
#   責務: [_update_bundle: まとめるボタンの有効・無効と理由の表示を更新します]
#   処理: [1: 理由が空のときだけボタンを有効にし、条件の説明か理由を表示します]
#   引数: [items: 道具IDごとの個数（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _update_bundle(items: Dictionary) -> void:
	var reason := bundle_reason(items)
	bundle_button.disabled = not reason.is_empty()
	if reason.is_empty():
		bundle_note.text = "カゴ1個とみかん%d個で、まとめたみかん1個になります。" % BUNDLE_SOURCE_COUNT
	else:
		bundle_note.text = "まとめられません: " + reason


# {
#   責務: [bundle: カゴ1個とみかん3個を消費し、まとめたみかん1個を1回の保存で入手します]
#   処理: [
#     1: 所持品を読み直し、足りなければ何も書かず理由を表示します
#     2: 消費2回と入手1回を同じ文書へ反映し、読込時のdigestを条件に1回で保存します
#     3: 結果を表示し、一覧を読み直します
#   ]
#   引数: []
#   戻り値: [result: まとめられた時はtrue（bool）]
# }
func bundle() -> bool:
	var loaded: Dictionary = inventory.load_items() if inventory != null else {"ok": false, "message": "所持品を読めません。"}
	if not loaded["ok"]:
		bundle_note.text = "まとめられません: " + str(loaded.get("message", ""))
		return false
	var reason := bundle_reason(loaded["items"])
	if not reason.is_empty():
		_update_bundle(loaded["items"])
		return false
	# 途中で失敗しても一部だけが保存されないよう、全ての変更を同じ文書に重ねてから保存します。
	var planned: Dictionary = Contract.consume(loaded["document"], BUNDLE_TOOL, 1)
	if planned["ok"]:
		planned = Contract.consume(planned["document"], BUNDLE_SOURCE, BUNDLE_SOURCE_COUNT)
	if planned["ok"]:
		planned = Contract.gain(planned["document"], BUNDLE_RESULT, 1)
	if planned["ok"]:
		planned = inventory.save_document(planned["document"], loaded["digest"])
	if not planned["ok"]:
		bundle_note.text = "まとめられません: " + str(planned.get("message", ""))
		return false
	refresh()
	bundle_note.text = "みかんをまとめました。" + bundle_note.text
	return true
