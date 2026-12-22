# {
#   責務: [shop_view: フィールドの店の画面です。買う・売るを切り替え、道具の名前・値段・所持数・所持金と、取引の結果を表示します。計算と保存はInventoryへ任せます]
#   フィールド: [
#     close_requested: 閉じる操作の通知（signal）
#     inventory: 所持品の読込と取引を行うInventory（RefCounted）
#     shop: 店（{name, items}）（Dictionary）
#     catalog: 道具IDごとの表示名（Dictionary）
#     mode: 買うは"buy"、売るは"sell"（String）
#     item_list: 道具の一覧（ItemList）
#     detail: 選んだ道具の買値と売値（Label）
#     result_note: 取引の結果か、取引できない理由（Label）
#     mode_button: 買う・売るの切替（Button）
#     trade_button: 1個の取引（Button）
#     close_button: もどる（Button）
#     heading: 見出し（Label）
#     gold_label: 所持金の表示（Label）。読めない時は空文字にします
#     _ids: 一覧の行と同じ順番の道具ID（Array）
#   ]
# }
# 設計書: docs/GDScript店設計.md
extends PanelContainer

signal close_requested
const Style = preload("res://ui/pixel_theme.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const TOOLS_PATH := "data/items/tools.json"
var inventory: RefCounted
var shop: Dictionary = {}
var catalog: Dictionary = {}
var mode := "buy"
var item_list: ItemList
var detail: Label
var result_note: Label
var mode_button: Button
var trade_button: Button
var close_button: Button
var heading: Label
var gold_label: Label
var _ids: Array = []


# {
#   責務: [_ready: 見出し・所持金・一覧・説明・取引ボタンを縦に組み立てます]
#   処理: [
#     1: 見出し、所持金、操作説明、一覧、説明、結果の文を並べます
#     2: 買う・売るの切替、1個の取引、もどるの順にボタンを置き、Tab移動を循環させます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _ready() -> void:
	var column := Style.modal_column(self)
	heading = Label.new()
	column.add_child(heading)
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
	result_note = Label.new()
	result_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_note.add_theme_color_override("font_color", Style.MUTED)
	column.add_child(result_note)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	mode_button = Style.button("")
	mode_button.pressed.connect(toggle_mode)
	actions.add_child(mode_button)
	trade_button = Style.button("")
	trade_button.pressed.connect(trade)
	actions.add_child(trade_button)
	close_button = Style.button("もどる")
	close_button.pressed.connect(func(): close_requested.emit())
	actions.add_child(close_button)
	Style.cycle_focus([item_list, mode_button, trade_button, close_button])


# {
#   責務: [configure: 店の取引先と店データを設定し、前回の結果文を消して買う画面から始めます]
#   処理: [
#     1: 所持品の取引先と店データを保持し、モードを買うに戻し、前回の取引の結果文を消します
#     2: fruits.jsonとtools.jsonを読み、道具IDごとの表示名にまとめます。読めないファイルは無視し、IDをそのまま表示します
#   ]
#   引数: [
#     target: Inventory（RefCounted）
#     content_root: data/items/を含むコンテンツのルート（String）
#     shop_data: shop_contract.shop_ofで得た店（{name, items}）（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func configure(target: RefCounted, content_root: String, shop_data: Dictionary) -> void:
	inventory = target
	shop = shop_data
	mode = "buy"
	# 前回の店で出した「〜を買いました」などの結果文を、開き直した店に残しません。
	result_note.text = ""
	catalog = _load_names(content_root)


# {
#   責務: [_load_names: 果物と道具の表示名をIDごとに読みます]
#   処理: [
#     1: fruits.jsonを読み、果物の名前を入れます。読めなければ無視します
#     2: tools.jsonを読み、道具の名前を入れます。読めなければ無視します
#   ]
#   引数: [content_root: data/items/を含むコンテンツのルート（String）]
#   戻り値: [result: 道具IDから表示名への辞書（Dictionary）]
# }
func _load_names(content_root: String) -> Dictionary:
	var names := {}
	var fruits: Dictionary = FruitCatalog.load_file(content_root.path_join(FruitCatalog.FRUITS_PATH))
	if fruits.get("ok", false):
		for id: String in fruits["items"]:
			names[id] = fruits["items"][id]["name"]
	var tools: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_root.path_join(TOOLS_PATH)))
	if tools is Dictionary and tools.get("items") is Dictionary:
		for id: Variant in tools["items"]:
			var entry: Variant = tools["items"][id]
			if id is String and entry is Dictionary and entry.get("name") is String:
				names[id] = entry["name"]
	return names


# {
#   責務: [display_name: 道具IDから表示名を返します]
#   処理: [1: 定義があれば名前、なければIDを返します]
#   引数: [id: 道具ID（String）]
#   戻り値: [result: 表示名（String）]
# }
func display_name(id: String) -> String:
	return str(catalog.get(id, id))


# {
#   責務: [refresh: 所持品を読み直し、買う・売るのモードに合う道具の一覧と所持金を更新します]
#   処理: [
#     1: 選んでいた位置と道具を覚えてから、一覧を作り直します
#     2: 読めない時は理由を表示し、取引を止めます
#     3: 買うモードは店の買値がある道具、売るモードは売値があり1個以上持つ道具を並べます
#     4: 同じ道具が残っていればそれを選び、無ければ近い位置を選びます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func refresh() -> void:
	var picked := item_list.get_selected_items()
	var previous_index := picked[0] if not picked.is_empty() else 0
	var previous_id: String = _ids[previous_index] if previous_index < _ids.size() else ""
	item_list.clear()
	_ids = []
	heading.text = "%s（%s）" % [shop.get("name", "店"), "買う" if mode == "buy" else "売る"]
	mode_button.text = "売るにする" if mode == "buy" else "買うにする"
	trade_button.text = "1個買う" if mode == "buy" else "1個売る"
	var loaded: Dictionary = inventory.load_items() if inventory != null else {"ok": false, "message": "所持品を読めません。"}
	if not loaded["ok"]:
		gold_label.text = ""
		detail.text = "所持品を読めません: " + str(loaded.get("message", ""))
		trade_button.disabled = true
		return
	gold_label.text = "所持金: %dゴールド" % int(loaded["gold"])
	var items: Dictionary = loaded["items"]
	var rows: Dictionary = shop.get("items", {})
	for item_id: String in rows:
		var row: Dictionary = rows[item_id]
		var count := int(items.get(item_id, 0))
		if mode == "buy":
			if not row.has("buy"):
				continue
			item_list.add_item("%s  %dゴールド  持ち%d" % [display_name(item_id), int(row["buy"]), count])
		else:
			if not row.has("sell") or count < 1:
				continue
			item_list.add_item("%s  %dゴールド  持ち%d" % [display_name(item_id), int(row["sell"]), count])
		_ids.append(item_id)
	trade_button.disabled = _ids.is_empty()
	if _ids.is_empty():
		detail.text = "売れる道具を持っていません。" if mode == "sell" else "この店で買える道具はありません。"
		return
	var index := _ids.find(previous_id)
	if index < 0:
		index = clampi(previous_index, 0, _ids.size() - 1)
	item_list.select(index)
	_on_item_selected(index)


# {
#   責務: [toggle_mode: 買うと売るを切り替えて一覧を作り直します]
#   処理: [1: モードを反転し、前の取引の結果の文を消して一覧を更新します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func toggle_mode() -> void:
	mode = "sell" if mode == "buy" else "buy"
	result_note.text = ""
	refresh()


# {
#   責務: [_on_item_selected: 選んだ道具の買値と売値を表示します]
#   処理: [1: 行番号から道具IDを引き、店にある値段を説明文にします]
#   引数: [index: 一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _ids.size():
		return
	var item_id: String = _ids[index]
	var row: Dictionary = shop["items"][item_id]
	var prices := PackedStringArray()
	if row.has("buy"):
		prices.append("買値 %dゴールド" % int(row["buy"]))
	if row.has("sell"):
		prices.append("売値 %dゴールド" % int(row["sell"]))
	detail.text = "%s  %s" % [display_name(item_id), " / ".join(prices)]


# {
#   責務: [trade: 選んだ道具を1個買うか売り、結果を表示して一覧を更新します]
#   処理: [
#     1: 道具が選ばれていなければ理由を表示して終えます
#     2: 買うか売るかを実行し、拒否された時は理由を表示します。何も変わりません
#     3: 成功したら一覧と所持金を読み直し、結果の文を表示します
#   ]
#   引数: []
#   戻り値: [result: 取引できた時はtrue（bool）]
# }
func trade() -> bool:
	var picked := item_list.get_selected_items()
	if picked.is_empty() or inventory == null:
		result_note.text = "取引する道具を選んでください。"
		return false
	var item_id: String = _ids[picked[0]]
	var result: Dictionary = inventory.buy(shop, item_id) if mode == "buy" else inventory.sell(shop, item_id)
	if not result["ok"]:
		result_note.text = "取引できません: " + str(result.get("message", ""))
		return false
	var price := int(result["price"])
	var message := ("%sを買いました。-%dゴールド" if mode == "buy" else "%sを売りました。+%dゴールド") % [display_name(item_id), price]
	refresh()
	result_note.text = message
	return true
