# {
#   責務: [run_shop_probe: 店データの検査、買う・売るの計算と保存、マップの店イベントからの店画面を実Godotで検査し、結果を1行で出力します]
#   フィールド: [
#     failures: 失敗した期待動作の説明一覧（PackedStringArray）
#     checks: 確認した項目数（int）
#   ]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const ShopContract = preload("res://engine/shop_contract.gd")
var failures: PackedStringArray = []
var checks := 0


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 店データの検査、計算、保存、画面の順に検査し、結果を出力して終了コードを決めます]
#   処理: [
#     1: 店データの場所が無い（店データの欠落）検査モードなら、画面の理由表示だけを検査します
#     2: 通常モードでは、検査・計算・保存・画面の順に検査します
#     3: 結果を1行のbase64 JSONで出力し、失敗があれば終了コード1で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	if OS.get_environment("KADOKA_SHOP_PROBE_MODE") == "missing":
		await _run_missing()
	else:
		var shop := _real_shop()
		_run_contract(shop)
		_run_application(shop)
		await _run_screen()
		await _run_real_entry()
	var result := {"ok": failures.is_empty(), "failures": Array(failures), "checks": checks}
	print("KADOKA_SHOP_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件を1件検査し、偽なら失敗の説明を残します]
#   処理: [1: 検査数を増やし、条件が偽なら説明を失敗一覧へ追加します]
#   引数: [
#     condition: 期待する条件（bool）
#     label: 期待動作の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)


# {
#   責務: [_content_root: 検査に使うコンテンツのルートを返します]
#   処理: [1: KADOKA_CONTENT_ROOTがあればそれを、無ければgdscriptの親フォルダを返します]
#   引数: []
#   戻り値: [result: コンテンツのルート（String）]
# }
func _content_root() -> String:
	var configured := OS.get_environment("KADOKA_CONTENT_ROOT")
	if not configured.is_empty():
		return configured
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()


# {
#   責務: [_items_path: 検査用セーブの所持品ファイルの場所を返します]
#   処理: [1: 専用の保存先のdefaultプロファイルのitems/items.jsonを組み立てます]
#   引数: []
#   戻り値: [result: 所持品ファイルのパス（String）]
# }
func _items_path() -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default").path_join("items").path_join("items.json")


# {
#   責務: [_write_items: 検査用に所持品ファイルを指定の内容で書きます]
#   処理: [1: 専用の保存先の所持品ファイルを開き、JSONとして書きます]
#   引数: [document: 書く所持品文書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _write_items(document: Dictionary) -> void:
	var file := FileAccess.open(_items_path(), FileAccess.WRITE)
	file.store_string(JSON.stringify(document))
	file.close()


# {
#   責務: [_inventory: 専用の保存先のdefaultプロファイルの所持品を扱うInventoryを作ります]
#   処理: [1: 専用の保存先からSaveStoreを作り、Inventoryへ渡します]
#   引数: []
#   戻り値: [result: Inventory（RefCounted）]
# }
func _inventory() -> RefCounted:
	return Inventory.new(SaveStore.new(OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")), "default")


# {
#   責務: [_real_shop: 実際のdata/items/shops.jsonからgreenwoodの店を読みます]
#   処理: [1: 店データを読み、greenwoodの店を取り出します。読めなければ失敗として記録します]
#   引数: []
#   戻り値: [result: greenwoodの店（{name, items}）（Dictionary）。読めなければ空]
# }
func _real_shop() -> Dictionary:
	var catalog: Dictionary = ShopContract.load_file(_content_root().path_join(ShopContract.SHOPS_PATH))
	_check(catalog["ok"], "実データの店データを読める: " + str(catalog.get("message", "")))
	if not catalog["ok"]:
		return {}
	var found: Dictionary = ShopContract.shop_of(catalog, "greenwood")
	_check(found["ok"], "greenwoodの店がある")
	return found.get("shop", {})


# {
#   責務: [_run_contract: 店データの検査（不正な行・重複・売値超過の除外）と、計算の拒否・成功と、正規データの増えない性質を検査します]
#   処理: [
#     1: 不正な行を混ぜた店データを検査し、残る行と除かれる行を確認します
#     2: 買う・売るの成功と、拒否（金額不足・数不足・上限・売買不可）で文書が変わらないことを確認します
#     3: 正規データで、買って売ると所持金が減ること、まとめたみかんが3個分以上で売れないことを確認します
#   ]
#   引数: [shop: 実データの店（{name, items}）（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _run_contract(shop: Dictionary) -> void:
	var rows := [
		{"item_id": "a", "buy": 8, "sell": 4},
		{"item_id": "b", "buy": true},
		{"item_id": "c", "buy": "8"},
		{"item_id": "d", "buy": 8.5},
		{"item_id": "e", "buy": 10000000},
		{"item_id": "f", "buy": 0},
		{"item_id": "g"},
		{"item_id": "h", "buy": 4, "sell": 5},
		{"item_id": "a", "buy": 9},
		{"item_id": "i", "sell": 12},
		{"item_id": "j", "buy": 8.0, "sell": 4.0},
		{"item_id": "k", "buy": 9999999, "sell": 1},
		{"item_id": "m", "buy": 8, "sell": 8},
		{"item_id": "n", "buy": 8, "sell": null},
		{"item_id": "p", "sell": 1.5},
	]
	var checked: Dictionary = ShopContract.validate(
		{"schema_version": 1, "shops": {"s": {"name": "試験店", "items": rows}, "bad": {"name": "", "items": []}}}
	)
	_check(checked["ok"], "正しい形の店データを読める")
	_check(checked["shops"].keys() == ["s"], "名前が空の店は除く: %s" % [checked["shops"].keys()])
	var kept: Array = checked["shops"]["s"]["items"].keys()
	kept.sort()
	_check(kept == ["a", "i", "j", "k", "m"], "不正な行・重複・小数・売値超過を除く: %s" % [kept])
	_check(checked["shops"]["s"]["items"]["a"] == {"buy": 8, "sell": 4}, "重複の2行目は1行目を変えない")
	_check(checked["shops"]["s"]["items"]["j"] == {"buy": 8, "sell": 4}, "整数の小数表記は整数として読む")
	_check(not ShopContract.validate({"schema_version": 2, "shops": {}})["ok"], "未対応の形式は拒否する")
	_check(not ShopContract.shop_of(checked, "missing")["ok"], "存在しない店IDは拒否する")
	# 買う・売るの計算。入力の文書は変えないことも確かめる。
	var base := {
		"schema_version": 1, "items": {"apple": 0, "orange": 1}, "gold": 20, "claimed_events": {"ev": true}, "flags": {"x": 1}
	}
	var bought: Dictionary = ShopContract.buy(base, shop, "apple")
	_check(bought["ok"] and bought["gold"] == 12 and bought["count"] == 1, "買うと所持金と道具が同時に変わる")
	_check(bought["document"]["claimed_events"] == {"ev": true} and bought["document"]["flags"] == {"x": 1}, "他のキーを残す")
	_check(base["gold"] == 20 and base["items"]["apple"] == 0, "買うは入力の文書を変えない")
	var poor := base.duplicate(true)
	poor["gold"] = 7
	_check(ShopContract.buy(poor, shop, "apple").get("error") == "insufficient_gold", "所持金が足りなければ買えない")
	_check(poor["gold"] == 7 and poor["items"]["apple"] == 0, "金額不足では文書を変えない")
	_check(ShopContract.buy(base, shop, "orange_bundle").get("error") == "not_for_sale", "売るだけの道具は買えない")
	_check(ShopContract.sell(base, shop, "apple").get("error") == "insufficient", "持っていない道具は売れない")
	var sold: Dictionary = ShopContract.sell(base, shop, "orange")
	_check(sold["ok"] and sold["gold"] == 24 and sold["count"] == 0, "売ると道具が減り所持金が増える")
	var near_max := base.duplicate(true)
	near_max["gold"] = 9999997
	_check(ShopContract.sell(near_max, shop, "orange").get("error") == "gold_overflow", "上限を超える売却は断る")
	_check(near_max["gold"] == 9999997 and near_max["items"]["orange"] == 1, "上限で断った時は何も変えない")
	var over_max := base.duplicate(true)
	over_max["gold"] = 10000000
	_check(ShopContract.buy(over_max, shop, "apple").get("gold") == 9999992, "既に上限を超える所持金は買うで減らせる")
	# 正規データ: 買って売ると減る。まとめたみかんは、みかん3個の売値以上で売れない。
	for item_id: String in ["apple", "pear", "orange", "persimmon", "kago"]:
		var gold_start := {"schema_version": 1, "items": {item_id: 1}, "gold": 100}
		var bought_one: Dictionary = ShopContract.buy(gold_start, shop, item_id)
		_check(bought_one["ok"], "正規データの買う: " + item_id)
		var sold_one: Dictionary = ShopContract.sell(bought_one["document"], shop, item_id)
		_check(sold_one["ok"] and sold_one["gold"] < 100, "買って売るとお金が増えない: " + item_id)
	var rows_shop: Dictionary = shop["items"]
	_check(rows_shop["orange_bundle"]["sell"] <= 3 * rows_shop["orange"]["sell"], "まとめたみかんはみかん3個の売値以下")


# {
#   責務: [_run_application: 所持品の保存を通した買う・売るを検査し、拒否と保存失敗で所持品が変わらないことを確認します]
#   処理: [
#     1: 所持品を書き、売る・買うの成功後に読み直して所持金と道具と取得済み記録を確認します
#     2: 所持金不足の買うは書かないことを確認します
#     3: 保存の食い違い（古い読込時のdigest）で保存が失敗すると、所持品が変わらないことを確認します
#   ]
#   引数: [shop: 実データの店（{name, items}）（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _run_application(shop: Dictionary) -> void:
	_write_items({"schema_version": 1, "items": {"orange": 3, "kago": 1}, "gold": 50, "claimed_events": {"ev": true}})
	var inventory := _inventory()
	var sold: Dictionary = inventory.sell(shop, "orange")
	_check(sold["ok"] and sold["gold"] == 54 and sold["count"] == 2, "売ると保存される: %s" % [sold])
	var reread: Dictionary = _inventory().load_items()
	_check(reread["gold"] == 54 and reread["items"]["orange"] == 2, "別の読込でも同じ所持金と道具になる")
	_check(reread["document"]["claimed_events"] == {"ev": true}, "取得済み記録を残す")
	var bought: Dictionary = inventory.buy(shop, "kago")
	_check(bought["ok"] and bought["gold"] == 24 and bought["count"] == 2, "買うと保存される")
	var refused: Dictionary = inventory.buy(shop, "kago")
	_check(not refused["ok"], "所持金不足の買うは断る")
	reread = _inventory().load_items()
	_check(reread["gold"] == 24 and reread["items"]["kago"] == 2, "断った買うは保存しない")
	var loaded: Dictionary = inventory.load_items()
	var planned: Dictionary = ShopContract.buy(loaded["document"], shop, "pear")
	_check(planned["ok"], "保存の検査用に買う計算を作る")
	var saved: Dictionary = inventory.save_document(planned["document"], "stale-digest")
	_check(not saved["ok"], "読込後に変わった所持品は保存を断る")
	reread = _inventory().load_items()
	_check(reread["gold"] == 24 and reread["items"].get("pear", 0) == 0, "保存に失敗した取引は所持金も道具も変えない")


# {
#   責務: [_run_screen: マップの店イベントから店の画面を開き、キーボードで買う・売る・閉じるまで行い、開いている間は歩けないことを確認します]
#   処理: [
#     1: 所持品を書いてフィールドを開き、マップの店イベントを探します
#     2: 存在しない店IDでは開かず理由を出すことを確認します
#     3: 店のイベントで開き、一覧と所持金を確認します
#     4: 歩くキーを押しても位置が変わらないことを確認します
#     5: Tab・Enterで買い、Shift+Tabでモードを切り替えて売り、Escで閉じます
#     6: 閉じた後は歩けることと、保存結果を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_screen() -> void:
	_write_items({"schema_version": 1, "items": {"orange": 1}, "gold": 20})
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("greenwood")
	var shop_event := {}
	for event: Dictionary in field.session.world.get("events", []):
		if event.get("type") == "shop":
			shop_event = event
	_check(shop_event.get("id") == "greenwood_shop", "マップに店のイベントがある")
	var shop_view = field.shop_view
	field._handle_event({"type": "shop", "shop_id": "nope"})
	_check(not shop_view.visible and field.status.text.contains("店が見つかりません"), "存在しない店IDでは開かず理由を出す: " + field.status.text)
	field._handle_event(shop_event)
	await process_frame
	await process_frame
	_check(shop_view.visible, "店のイベントで店の画面が開く")
	_check(field.status.text == shop_event.get("text"), "開いた時は案内文を出す")
	_check(shop_view.item_list.item_count == 20, "買う一覧は買値のある20種類: %d" % shop_view.item_list.item_count)
	# しびれとり草は店に並べる（くさかぶりが落とす）。止血草は、出血の敵がまだいないため店に並べない。
	var listed_texts: String = ""
	for index in shop_view.item_list.item_count:
		listed_texts += shop_view.item_list.get_item_text(index) + "\n"
	_check(listed_texts.contains("しびれとり草") and not listed_texts.contains("止血草"), "しびれとり草は店に並び、止血草は並ばない")
	_check(shop_view.gold_label.text == "所持金: 20ゴールド", "所持金を表示する: " + shop_view.gold_label.text)
	# 開いている間は、歩くキーを押しても探索位置が変わらない。
	var start := Vector2i(field.session.x, field.session.y)
	for action: String in ["ui_right", "ui_down", "ui_left", "ui_up"]:
		Input.action_press(action)
		for frame in 12:
			await process_frame
		Input.action_release(action)
	_check(Vector2i(field.session.x, field.session.y) == start, "店の画面の間は歩けない")
	# 買う: Tabで一覧から切替、取引へ進み、Enterで先頭のりんごを1個買う。
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	_check(shop_view.trade_button.has_focus(), "Tabで取引ボタンへ移る")
	await _tap(KEY_ENTER)
	var after_buy: Dictionary = _inventory().load_items()
	_check(after_buy["gold"] == 12 and after_buy["items"]["apple"] == 1, "キーで買うと所持金とりんごが変わる")
	_check(shop_view.result_note.text.contains("りんごを買いました"), "買った結果を表示する: " + shop_view.result_note.text)
	_check(shop_view.item_list.item_count == 20, "買った後も買う一覧は変わらない")
	# 売る: Shift+Tabで切替へ戻り、Enterで売るモードにし、りんごを1個売る。
	await _tap(KEY_TAB, true)
	await _tap(KEY_ENTER)
	_check(shop_view.mode == "sell" and shop_view.item_list.item_count == 2, "売るモードでは持っている道具だけ並ぶ")
	await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	var after_sell: Dictionary = _inventory().load_items()
	_check(after_sell["gold"] == 16 and after_sell["items"]["apple"] == 0, "キーで売ると所持金が増え道具が減る")
	_check(shop_view.item_list.item_count == 1 and shop_view.item_list.get_item_text(0).begins_with("みかん"), "売った後は選び位置を保つ")
	# 閉じる: Escで店を閉じ、歩けるようになる。
	await _tap(KEY_ESCAPE)
	_check(not shop_view.visible, "Escで店を閉じる")
	# 開き直し: 前の取引の結果文を残さず、買うモードに戻っている。
	field._handle_event(shop_event)
	await process_frame
	_check(shop_view.visible and shop_view.mode == "buy", "開き直すと買うモードで開く")
	_check(shop_view.result_note.text == "", "開き直すと前の結果文を残さない: " + shop_view.result_note.text)
	await _tap(KEY_ESCAPE)
	var moved := false
	for action: String in ["ui_right", "ui_down", "ui_left", "ui_up"]:
		Input.action_press(action)
		for frame in 12:
			await process_frame
		Input.action_release(action)
		if Vector2i(field.session.x, field.session.y) != start:
			moved = true
			break
	_check(moved, "店を閉じると歩ける")


# {
#   責務: [_run_real_entry: 利用者の入力だけで店へ入る経路を確かめます。歩いて店の床に立ち、調べるキーで店が開き、閉じた後は勝手に開き直さないことを確認します]
#   処理: [
#     1: 店の隣（25,8）から、歩くキーで店の床（26,8）まで歩きます。歩いただけでは店が開かないことを確認します
#     2: 調べるキー（E）で店が開き、案内文が出ることを確認します
#     3: Escで閉じ、数フレーム待っても開き直さないことを確認します
#     4: 同じ操作で宿屋（22,8）が動くことを確認します（宿屋の隣21,8から歩いて入り、Eで回復の案内文が出る）
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_real_entry() -> void:
	_write_items({"schema_version": 1, "items": {}, "gold": 20})
	# 前の検査の画面が残ると、同じキーに両方が反応するため、先に片付けます。
	for old: Node in root.get_children():
		old.queue_free()
	await process_frame
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("greenwood", {"x": 25, "y": 8})
	await process_frame
	var shop_view = field.shop_view
	_check(Vector2i(field.session.x, field.session.y) == Vector2i(25, 8), "店の隣から始まる")
	await _walk_until(field, Vector2i(26, 8), "ui_right")
	_check(Vector2i(field.session.x, field.session.y) == Vector2i(26, 8), "歩くキーで店の床まで歩ける")
	for frame in 10:
		await process_frame
	_check(not shop_view.visible, "歩いて床に入っただけでは店は開かない")
	await _tap(KEY_E)
	_check(shop_view.visible, "床の上で調べるキー（E）を押すと店が開く")
	_check(field.status.text == "店に入った。品ぞろえを見て、買ったり売ったりできます。", "開いた時の案内文: " + field.status.text)
	await _tap(KEY_ESCAPE)
	for frame in 30:
		await process_frame
	_check(not shop_view.visible, "Escで閉じた後は勝手に開き直さない")
	# 宿屋も同じ操作で動く。宿屋の隣（21,8）から歩いて入り、Eで案内文を出す。
	field.open_map("greenwood", {"x": 21, "y": 8})
	await process_frame
	await _walk_until(field, Vector2i(22, 8), "ui_right")
	_check(Vector2i(field.session.x, field.session.y) == Vector2i(22, 8), "宿屋の床まで歩ける")
	await _tap(KEY_E)
	_check(field.status.text == "宿屋で休んだ。体力が回復した。", "宿屋も同じ操作で動く: " + field.status.text)


# {
#   責務: [_walk_until: 歩くキーを押し続け、目的のマスに着くか上限フレームに達するまで待ちます]
#   処理: [1: 指定の操作を押し、位置が一致するか上限まで毎フレーム確認して、離します]
#   引数: [
#     field: 主人公を持つフィールド（Control）
#     goal: 目的のマス（Vector2i）
#     action: 押す操作名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _walk_until(field: Control, goal: Vector2i, action: String) -> void:
	Input.action_press(action)
	for frame in 120:
		await process_frame
		if Vector2i(field.session.x, field.session.y) == goal:
			break
	Input.action_release(action)


# {
#   責務: [_run_missing: 店データが無い時に、店の画面を開かず理由を状態表示へ出すことを確認します]
#   処理: [
#     1: フィールドを開き、店のイベントを処理します
#     2: 画面が開かず、状態表示に店データの理由が出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_missing() -> void:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("greenwood")
	field._handle_event({"type": "shop", "shop_id": "greenwood", "text": "店"})
	await process_frame
	_check(not field.shop_view.visible, "店データが無い時は画面を開かない")
	_check(
		field.status.text.contains("店を開けません") and field.status.text.contains("店データがありません"), "理由を状態表示へ出す: " + field.status.text
	)


# {
#   責務: [_tap: 1つのキーを押して離し、入力を処理させます]
#   処理: [1: 押下と解放の入力イベントを順に画面へ渡し、各フレームを進めます]
#   引数: [
#     keycode: キー（Key）
#     shift: Shiftを同時に押すか（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _tap(keycode: Key, shift := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		event.shift_pressed = shift
		root.push_input(event)
		await process_frame
