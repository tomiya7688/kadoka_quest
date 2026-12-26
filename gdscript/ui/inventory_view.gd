# {
#   責務: [inventory_view: フィールドの所持品画面です。持っている道具の一覧・説明・並べ替え・みかんをまとめる操作・道具を仲間に使う操作を表示します。回復の保存はfield_item_use.gdへ任せます]
#   フィールド: [
#     close_requested: 閉じる操作の通知（signal）
#     item_used: 道具を使えて保存できた通知（signal）。仲間の表示を読み直すために使います
#     place_used: 場所の仕掛けが動いた通知。place_useの結果を渡します（signal）
#     place_service: 今いる場所の仕掛けを判定して動かすplace_use。無ければnull（RefCounted）
#     inventory: 所持品の読込・保存を行うInventory（RefCounted）
#     use_service: 「使う」の対象・理由・保存を担当するfield_item_use（RefCounted）
#     catalog: 道具IDごとの名前と説明（Dictionary）
#     item_list: 持っている道具の一覧（ItemList）
#     detail: 選んだ道具の名前と効果の説明（Label）
#     bundle_note: まとめるが選べない理由（Label）
#     use_note: 「使う」の結果か、使えない理由（Label）。一覧の更新では消しません
#     use_button: 「使う」操作（Button）
#     bundle_button: まとめる操作（Button）
#     sort_button: 並べ替えの切替（Button）
#     close_button: 閉じる操作（Button）
#     actions_row: 道具の一覧側の操作ボタンの行（HBoxContainer）
#     member_heading: 仲間を選ぶ画面の見出し（Label）
#     member_list: 編成中の仲間の一覧（ItemList）
#     member_back: 仲間を選ぶ画面から道具の一覧へ戻る操作（Button）
#     heading: 見出し（Label）
#     gold_label: 所持金の表示（Label）。読めない時は空文字にします
#     sort_mode: 並べ方。nameは名前順、countは個数の多い順（String）
#     _ids: 一覧の行と同じ順番の道具ID（Array）
#     _selected_id: 一覧で選んでいる道具ID。選んでいなければ空文字（String）
#     _member_mode: 仲間を選ぶ画面を表示しているか（bool）
#     _member_ids: 仲間を選ぶ一覧の行と同じ順番の個体ID（Array）
#     _use_item: 仲間を選んでいる間に使う道具ID（String）
#   ]
# }
# 設計書: docs/GDScript所持品設計.md
extends PanelContainer

signal close_requested
signal item_used
signal place_used(result: Dictionary)
const Style = preload("res://ui/pixel_theme.gd")
const Contract = preload("res://engine/inventory_contract.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const TOOLS_PATH := "data/items/tools.json"
const EQUIPMENT_PATH := "data/equipment/equipment.json"
const EQUIPMENT_HINT := "仲間のステータス画面で装備します。"
const BUNDLE_TOOL := "kago"
const BUNDLE_SOURCE := "orange"
const BUNDLE_SOURCE_COUNT := 3
const BUNDLE_RESULT := "orange_bundle"
# 薬が治す状態IDの表示名は、FruitCatalog.STATUS_NAMESを使います。
var inventory: RefCounted
var use_service: RefCounted
var place_service: RefCounted
var catalog: Dictionary = {}
var item_list: ItemList
var detail: Label
var bundle_note: Label
var use_note: Label
var use_button: Button
var bundle_button: Button
var sort_button: Button
var close_button: Button
var actions_row: HBoxContainer
var member_heading: Label
var member_list: ItemList
var member_back: Button
var heading: Label
var gold_label: Label
var sort_mode := "name"
var _ids: Array = []
var _selected_id := ""
var _member_mode := false
var _member_ids: Array = []
var _use_item := ""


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
	# 説明と使えない理由が3行になっても見出しが画面内に残る高さです。余りがあれば一覧が広がります。
	item_list.custom_minimum_size.y = 96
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
	# 「使う」の結果は一覧を読み直しても消えないよう、操作の行とは別の文として置きます。
	use_note = Label.new()
	use_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(use_note)
	actions_row = HBoxContainer.new()
	column.add_child(actions_row)
	sort_button = Style.button("")
	sort_button.pressed.connect(toggle_sort)
	actions_row.add_child(sort_button)
	use_button = Style.button("使う")
	use_button.pressed.connect(_on_use_pressed)
	actions_row.add_child(use_button)
	bundle_button = Style.button("まとめる")
	bundle_button.pressed.connect(bundle)
	actions_row.add_child(bundle_button)
	close_button = Style.button("探索へ戻る")
	close_button.pressed.connect(func(): close_requested.emit())
	actions_row.add_child(close_button)
	# 仲間を選ぶ画面は、「使う」で果物を選んだ時だけ一覧の代わりに出します。
	member_heading = Label.new()
	member_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(member_heading)
	member_list = ItemList.new()
	member_list.custom_minimum_size.y = 140
	member_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	member_list.item_activated.connect(_on_member_activated)
	column.add_child(member_list)
	member_back = Style.button("もどる")
	member_back.pressed.connect(back_from_member_choice)
	column.add_child(member_back)
	member_heading.hide()
	member_list.hide()
	member_back.hide()
	# 道具の一覧と、仲間を選ぶ画面は別々のTab順にし、背面へ抜けないようにします。
	Style.cycle_focus([item_list, sort_button, use_button, bundle_button, close_button])
	Style.cycle_focus([member_list, member_back])
	_update_sort_label()


# {
#   責務: [configure: 所持品の読込先と、道具の名前・説明の定義を設定します]
#   処理: [
#     1: 所持品を保持します
#     2: fruits.json（同じフォルダのmedicines.jsonを含む）とtools.jsonを読み、道具IDごとの名前と説明にまとめます。読めないファイルは無視し、IDをそのまま表示します
#     3: equipment.jsonを読み、装備の名前と、説明に装備の場所を足した文を入れます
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
			catalog[id] = {"name": entry["name"], "description": _description_of(entry)}
	var tools: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_root.path_join(TOOLS_PATH)))
	if tools is Dictionary and tools.get("items") is Dictionary:
		for id: Variant in tools["items"]:
			var entry: Variant = tools["items"][id]
			if id is String and entry is Dictionary and entry.get("name") is String:
				catalog[id] = {"name": entry["name"], "description": str(entry.get("description", ""))}
	var equipment: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_root.path_join(EQUIPMENT_PATH)))
	if equipment is Dictionary and equipment.get("equipment") is Array:
		for entry: Variant in equipment["equipment"]:
			if entry is Dictionary and entry.get("id") is String and entry.get("display_name") is String:
				var description := str(entry.get("description", "")) + EQUIPMENT_HINT
				catalog[entry["id"]] = {"name": entry["display_name"], "description": description}


# {
#   責務: [_description_of: 果物または薬の定義から、回復する側と治す状態だけを書いた説明文を作ります]
#   処理: [
#     1: mp_rateを持たない定義は果物として、従来どおりHPの説明を書きます
#     2: 薬は、HPとMPのうち割合が正の側を書きます。curesがあれば治す状態の名前も書きます
#     3: 回復せず状態を治すだけの薬は、「戦闘中に使うと、…を治します。」と書きます
#   ]
#   引数: [entry: 検証済みの果物・薬の定義（Dictionary）]
#   戻り値: [result: 説明文（String）]
# }
func _description_of(entry: Dictionary) -> String:
	var hp_percent := int(round(float(entry["heal_rate"]) * 100.0))
	if not entry.has("mp_rate"):
		return "食べると、最大HPの%d%%ほどを回復します（戦闘と探索で使えます）。" % hp_percent
	var mp_percent := int(round(float(entry["mp_rate"]) * 100.0))
	var parts: Array[String] = []
	if hp_percent > 0:
		parts.append("HPを最大HPの%d%%" % hp_percent)
	if mp_percent > 0:
		parts.append("MPを最大MPの%d%%" % mp_percent)
	if entry.has("cures"):
		var cure_names: Array[String] = []
		for status_id: Variant in entry["cures"]:
			cure_names.append(str(FruitCatalog.STATUS_NAMES.get(str(status_id), str(status_id))))
		var cure_text := "%sを治します" % "・".join(PackedStringArray(cure_names))
		if parts.is_empty():
			return "戦闘中に使うと、%s。" % cure_text
		return "使うと、%sほど回復し、%s（戦闘と探索で使えます）。" % ["と".join(PackedStringArray(parts)), cure_text]
	return "使うと、%sほど回復します（戦闘と探索で使えます）。" % "と".join(PackedStringArray(parts))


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
#     2: 個数が1以上の道具を、並び順に従って一覧へ並べます。装備中の仲間がいれば数を添えます
#     3: 先頭を選び、説明とまとめる操作を更新します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func refresh() -> void:
	item_list.clear()
	_ids = []
	# 一覧を作り直すまで、選んでいる道具と「使う」の有効・無効は決めません。
	_selected_id = ""
	use_button.disabled = true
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
	var counted: Dictionary = inventory.worn_counts()
	var worn: Dictionary = counted.get("worn", {})
	for id: String in _ids:
		var equipped := "（装備中 %d）" % int(worn[id]) if worn.has(id) else ""
		item_list.add_item("%s  x%d%s" % [display_name(id), int(items[id]), equipped])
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
#   責務: [_on_item_selected: 選んだ道具の名前と効果の説明を表示し、「使う」の有効・無効を決めます]
#   処理: [
#     1: 行番号から道具IDを引き、選んだ道具として覚えます
#     2: 名前と説明を表示します
#     3: 回復の道具でも今の場所の仕掛けに使う道具でもなければ、ボタンを無効にして理由を説明に足します
#   ]
#   引数: [index: 一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _ids.size():
		return
	var id: String = _ids[index]
	_selected_id = id
	var description := str(catalog.get(id, {}).get("description", ""))
	detail.text = display_name(id) + "\n" + (description if not description.is_empty() else "説明はありません。")
	var usable: bool = use_service != null and bool(use_service.can_use_kind(id))
	# カギのように場所でだけ使う道具は、仕掛けの範囲内にいる時だけ押せます。
	if not usable and place_service != null:
		usable = place_service.matches_item(id)
	use_button.disabled = not usable
	if not usable:
		detail.text += "\n「使う」は押せません。この道具は使えません。"


# {
#   責務: [configure_use: 「使う」の担当（field_item_use）と場所の仕掛けの担当を設定し、仲間を選ぶ画面と結果の文を開く前の状態へ戻します]
#   処理: [
#     1: 担当を保持します
#     2: 仲間を選ぶ画面を閉じ、前回の結果の文を消します
#   ]
#   引数: [
#     service: field_item_useの担当（RefCounted）
#     place: 今いる場所の仕掛けを担当するplace_use。省略はnull（RefCounted）
#   ]
#   戻り値: [result: なし（void）]
# }
func configure_use(service: RefCounted, place: RefCounted = null) -> void:
	use_service = service
	place_service = place
	_member_mode = false
	_show_items_section(true)
	use_note.text = ""


# {
#   責務: [_on_use_pressed: 選んだ道具を使います。まとめたみかんは全員へすぐ使い、果物は仲間を選ぶ画面へ進みます]
#   処理: [
#     1: 担当か道具が無ければ、理由を結果の文に出します
#     2: 今の場所の仕掛けに一致する道具は、仕掛けを先に動かします。動かなければ理由を出します
#     3: まとめたみかんは全員へ使い、結果を表示します
#     4: 果物は編成中の仲間の一覧（倒れた仲間には「戦闘不能」を付けます）を作り、選ぶ画面を出します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _on_use_pressed() -> void:
	if use_service == null or _selected_id.is_empty():
		use_note.text = "使う道具を選んでください。"
		return
	_use_item = _selected_id
	# 回復の道具でも、場所の仕掛けに一致すれば仕掛けを先に動かします。
	if place_service != null and place_service.matches_item(_use_item):
		var placed: Dictionary = place_service.use_item(_use_item)
		if not placed["ok"]:
			use_note.text = "使えません: " + str(placed["message"])
			return
		place_used.emit(placed)
		return
	if _use_item == BUNDLE_RESULT:
		_finish_use(use_service.use_all(_use_item))
		return
	var roster: Dictionary = use_service.members()
	if not roster["ok"]:
		use_note.text = "使えません: " + str(roster["message"])
		return
	_member_ids = []
	member_list.clear()
	for member: Dictionary in roster["members"]:
		_member_ids.append(member["id"])
		var line := (
			"%s  HP %d / %d  MP %d / %d" % [member["name"], member["hp"], member["max_hp"], member["mp"], member["max_mp"]]
		)
		# 倒れた仲間には道具を使えないので、選ぶ前に分かるようにします。
		if member["hp"] <= 0:
			line += "  戦闘不能"
		member_list.add_item(line)
	if _member_ids.is_empty():
		use_note.text = "使えません: 仲間がいません。"
		return
	_enter_member_mode()


# {
#   責務: [_enter_member_mode: 仲間を選ぶ画面を出し、道具の一覧と説明を隠します]
#   処理: [
#     1: 先頭の仲間を選び、見出しに使う道具を出します
#     2: 道具の一覧側を隠し、仲間の一覧と「もどる」を出します
#     3: 仲間の一覧へフォーカスを移します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _enter_member_mode() -> void:
	_member_mode = true
	member_list.select(0)
	member_heading.text = "%sを使う仲間をえらびます。Enterで決め、Escで道具にもどります。" % display_name(_use_item)
	_show_items_section(false)
	member_list.grab_focus.call_deferred()


# {
#   責務: [back_from_member_choice: 仲間を選ぶ画面を閉じて道具の一覧へ戻します。選ぶ画面を出していなければ何もしません]
#   処理: [
#     1: 仲間を選ぶ画面を出していなければ偽を返します
#     2: 道具の一覧を出し直し、一覧へフォーカスを移して真を返します
#   ]
#   引数: []
#   戻り値: [result: 仲間を選ぶ画面を閉じた時は真、出していなかった時は偽（bool）]
# }
func back_from_member_choice() -> bool:
	if not _member_mode:
		return false
	_member_mode = false
	_show_items_section(true)
	item_list.grab_focus.call_deferred()
	return true


# {
#   責務: [_show_items_section: 道具の一覧の部品と、仲間を選ぶ部品の表示を切り替えます]
#   処理: [1: 道具の一覧側を表示するなら仲間側を隠し、仲間側を表示するなら道具側を隠します]
#   引数: [items_visible: 道具の一覧側を表示するか（bool）]
#   戻り値: [result: なし（void）]
# }
func _show_items_section(items_visible: bool) -> void:
	item_list.visible = items_visible
	detail.visible = items_visible
	bundle_note.visible = items_visible
	actions_row.visible = items_visible
	member_heading.visible = not items_visible
	member_list.visible = not items_visible
	member_back.visible = not items_visible


# {
#   責務: [_on_member_activated: 選んだ仲間に道具を使います。成功したら道具の一覧へ戻り、失敗なら仲間を選ぶ画面に残して理由を出します]
#   処理: [
#     1: 行番号から個体IDを引き、担当へ1体への使用を依頼します
#     2: 失敗なら理由を結果の文に出し、仲間を選ぶ画面に残します
#     3: 成功なら道具の一覧へ戻り、結果を表示します
#   ]
#   引数: [index: 仲間の一覧の行番号（int）]
#   戻り値: [result: なし（void）]
# }
func _on_member_activated(index: int) -> void:
	if not _member_mode or index < 0 or index >= _member_ids.size():
		return
	var result: Dictionary = use_service.use_on(_use_item, _member_ids[index])
	if not result["ok"]:
		use_note.text = "使えません: " + str(result["message"])
		return
	_member_mode = false
	_show_items_section(true)
	# 隠れた仲間の一覧にフォーカスが残ると、キーで操作できなくなるため道具の一覧へ戻します。
	item_list.grab_focus.call_deferred()
	_finish_use(result)


# {
#   責務: [_finish_use: 使った結果を表示し、成功なら一覧を読み直して仲間の表示の更新を通知します]
#   処理: [
#     1: 失敗なら理由を結果の文に出し、一覧は変えません
#     2: 成功なら結果の文を出し、一覧を読み直して item_used を通知します
#   ]
#   引数: [result: field_item_useの結果（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _finish_use(result: Dictionary) -> void:
	if not result["ok"]:
		use_note.text = "使えません: " + str(result["message"])
		return
	use_note.text = str(result["message"])
	refresh()
	item_used.emit()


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
