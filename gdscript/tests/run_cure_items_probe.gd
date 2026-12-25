# {
#   責務: [run_cure_items_probe: 状態を治す道具（どくけし草など5種）の戦闘画面での使用・拒否・探索中の拒否・説明文・カタログの検査を、実Godotで行います]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: Python版で作ったプロファイルの保存先
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Inventory = preload("res://application/inventory.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Catalog = preload("res://engine/fruit_catalog.gd")
const FieldItemUse = preload("res://application/field_item_use.gd")
var failures: PackedStringArray = []
var _save_root := ""
var _content_root := ""


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を順に検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [1: 検証・説明・戦闘・探索の場面を検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_save_root = OS.get_cmdline_user_args()[0]
	_content_root = OS.get_environment("KADOKA_CONTENT_ROOT")
	_check_catalog()
	_check_descriptions()
	await _check_each_cure()
	await _check_panacea()
	await _check_refusals()
	await _check_menu_path()
	_check_field_use()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CURE_ITEMS_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_record: 指定のidとレベルのスライムの保存個体レコードを作ります]
#   処理: [1: monsterとaiを組み立てます]
#   引数: [
#     id: 個体id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": "slime",
			"name": id,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_items: 実データの果物・薬カタログを読み、戦闘と探索で使うitemsを返します]
#   処理: [1: data/items/fruits.jsonを読み、同じフォルダのmedicines.jsonとまとめて検証します]
#   引数: []
#   戻り値: [result: 検証済みitems辞書（Dictionary）。読めなければ空]
# }
func _items() -> Dictionary:
	var loaded: Dictionary = Catalog.load_file(_content_root.path_join(Catalog.FRUITS_PATH))
	return loaded.get("items", {})


# {
#   責務: [_check_catalog: 実データの5種の定義と、不正なcuresの拒否を検査します]
#   処理: [
#     1: 実データの薬が5種とも読め、治す状態が設計どおりであることを確認します
#     2: 不正なcures（未知ID、重複、空、型違い、HP・MPも治す状態も無い薬）を拒否することを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_catalog() -> void:
	var items := _items()
	var expected := {
		"antidote_herb": ["poison"],
		"wake_herb": ["sleep"],
		"numb_herb": ["paralysis"],
		"styptic_herb": ["bleeding"],
		"panacea": ["poison", "sleep", "paralysis", "bleeding"],
	}
	for item_id: String in expected:
		_check(items.has(item_id), "実データに道具がある: " + item_id)
		_check(Catalog.cures_for(items, item_id) == expected[item_id], "治す状態が設計どおり: " + item_id)
		_check(Catalog.is_cure_only(items, item_id), "治すだけの道具: " + item_id)
	_check(not Catalog.is_cure_only(items, "herb"), "やくそうは治すだけの道具ではない")
	_check(Catalog.cures_for(items, "herb").is_empty(), "やくそうは治す状態を持たない")
	var base := {"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0}
	var bad_cures: Array = [
		{"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": ["lock"]},
		{"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": ["poison", "poison"]},
		{"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": []},
		{"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": "poison"},
		{"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": [1]},
		{"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": null},
	]
	for index in bad_cures.size():
		var document := {"schema_version": 1, "items": {"a": bad_cures[index]}}
		_check(not Catalog.validate_medicines(document).get("ok", true), "不正なcures%dを拒否する" % index)
	_check(not Catalog.validate_medicines({"schema_version": 1, "items": {"a": base}}).get("ok", true), "HPもMPも治す状態も無い薬は拒否")
	var good := {"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0, "cures": ["bleeding"]}}}
	var accepted: Dictionary = Catalog.validate_medicines(good)
	_check(accepted.get("ok", false), "HPとMPが0でも治す状態があれば受理する")
	_check(accepted.get("items", {}).get("a", {}).get("cures", []) == ["bleeding"], "受理した薬はcuresを返す")
	# 状態一覧の判定: 解除できる候補だけを、道具の順に返します。
	_check(Catalog.cure_targets(items, "panacea", ["poison", "bleeding"]) == ["poison", "bleeding"], "万能薬は持つ状態だけを返す")
	_check(Catalog.cure_targets(items, "antidote_herb", ["sleep"]).is_empty(), "関係ない状態では候補が無い")
	_check(Catalog.cure_targets(items, "antidote_herb", [{"id": "poison", "removable": false}]).is_empty(), "解除不可の毒は候補にしない")


# {
#   責務: [_check_descriptions: 薬の説明文が「HP0%回復」にならず、治す状態の名前を書くことを検査します]
#   処理: [
#     1: 持ち物の説明を作る画面を、実データのcontent_rootで設定します
#     2: 治すだけの薬と、やくそうの説明文を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_descriptions() -> void:
	var view: Control = load("res://ui/inventory_view.gd").new()
	view.configure(null, _content_root)
	var catalog: Dictionary = view.catalog
	_check(
		catalog.get("antidote_herb", {}).get("description", "") == "戦闘中に使うと、毒を治します。",
		"どくけし草の説明: " + str(catalog.get("antidote_herb"))
	)
	_check(
		catalog.get("panacea", {}).get("description", "") == "戦闘中に使うと、毒・眠り・まひ・出血を治します。",
		"万能薬の説明: " + str(catalog.get("panacea"))
	)
	_check(not str(catalog.get("panacea", {}).get("description", "")).contains("0%"), "薬の説明に0%が出ない")
	_check(str(catalog.get("herb", {}).get("description", "")).contains("HPを最大HPの35%"), "やくそうの説明はHPの割合のまま")
	view.queue_free()


# {
#   責務: [_open: 指定の味方の状態で戦闘を開始し、戦闘画面を所持品つきで開きます]
#   処理: [
#     1: 味方a2（行動者）・a1（対象）・敵e1の順のSessionを、指定の状態で開始します
#     2: 戦闘画面へ実データの果物カタログと所持品を渡して開始します。判定値は0.9で、ねむりは目覚めません
#   ]
#   引数: [
#     profile: 保存先のプロファイル名（String）
#     statuses: 味方a1の初期状態（Array）。空配列なら状態なし
#     with_status: 状態を設定した戦闘として開始するか（bool）
#     a1_down: a1を戦闘不能にするか（bool）
#     actor_statuses: 行動者a2の初期状態（Array）
#   ]
#   戻り値: [result: sceneとsessionとinventoryを持つ辞書（Dictionary）]
# }
func _open(
	profile: String, statuses: Array, with_status: bool = true, a1_down: bool = false, actor_statuses: Array = []
) -> Dictionary:
	var session := SessionApplication.new(Repository.new(_content_root))
	var order := [{"side": "allies", "id": "a2"}, {"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var allies := [_record("a1", 20), _record("a2", 20)]
	var enemies := [_record("e1", 1)]
	var started: Dictionary
	if with_status:
		started = session.start_with_statuses(
			allies, enemies, order, {"allies": {"a1": statuses, "a2": actor_statuses}, "enemies": {"e1": []}}
		)
	else:
		started = session.start(allies, enemies, order)
	_check(started["ok"], "戦闘を開始できる: " + str(started.get("reason", "")))
	if a1_down:
		session._session.take_damage({"side": "allies", "id": "a1"}, _max_hp(session, "a1") * 10)
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	var inventory = Inventory.new(SaveStore.new(_save_root), profile)
	scene.set_fruit_catalog(_items())
	var entered: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend",
		func() -> float: return 0.9,
		inventory
	)
	_check(entered["ok"], "所持品つきで戦闘画面を開始できる")
	await process_frame
	await process_frame
	return {"scene": scene, "session": session, "inventory": inventory}


# {
#   責務: [_stock: 所持品へ道具を指定の個数だけ入れます]
#   処理: [1: 指定の道具ごとに個数を足し、失敗があれば検査の失敗として記録します]
#   引数: [
#     inventory: 所持品（RefCounted）
#     counts: 道具IDと個数の辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _stock(inventory: RefCounted, counts: Dictionary) -> void:
	for item_id: String in counts:
		var gained: Dictionary = inventory.gain(item_id, counts[item_id])
		_check(gained.get("ok", false), "所持品に入れる: " + item_id)


# {
#   責務: [_count: 所持品の指定した道具の個数を返します]
#   処理: [1: 所持品を読み込み、指定した道具の数を返します]
#   引数: [
#     inventory: 所持品（RefCounted）
#     item_id: 道具のID（String）
#   ]
#   戻り値: [result: 個数（int）。読めなければ-1]
# }
func _count(inventory: RefCounted, item_id: String) -> int:
	var loaded: Dictionary = inventory.load_items()
	return int(loaded["items"].get(item_id, 0)) if loaded["ok"] else -1


# {
#   責務: [_hp: 指定した味方の現在HPを返します]
#   処理: [1: snapshotの味方からidが一致するものを探します]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     id: 味方のid（String）
#   ]
#   戻り値: [result: 現在HP（int）。見つからなければ-1]
# }
func _hp(session: RefCounted, id: String) -> int:
	for member: Dictionary in session.snapshot()["teams"]["allies"]:
		if member["identity"]["id"] == id:
			return int(member["hp"])
	return -1


# {
#   責務: [_max_hp: 指定した味方の最大HPを返します]
#   処理: [1: snapshotの味方からidが一致するものを探します]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     id: 味方のid（String）
#   ]
#   戻り値: [result: 最大HP（int）。見つからなければ-1]
# }
func _max_hp(session: RefCounted, id: String) -> int:
	for member: Dictionary in session.snapshot()["teams"]["allies"]:
		if member["identity"]["id"] == id:
			return int(member["stats"]["hp"])
	return -1


# {
#   責務: [_effects: 味方の現在の状態のIDを、一覧の順に返します]
#   処理: [1: 状態一覧を読み、文字列か辞書のidを並べます]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     id: 味方のid（String）
#   ]
#   戻り値: [result: 状態IDの配列（Array）]
# }
func _effects(session: RefCounted, id: String) -> Array:
	var status: Dictionary = session.status({"side": "allies", "id": id})
	var ids: Array = []
	for effect: Variant in status["snapshot"]["status_effects"]:
		ids.append(effect if effect is String else effect["id"])
	return ids


# {
#   責務: [_check_each_cure: 5種の道具が、対象の正しい状態だけを治すことを戦闘画面で検査します]
#   処理: [
#     1: 毒・眠り・まひ・出血の各1種を持つ味方a1へ、対応する道具を使います
#     2: 治った状態だけが消え、他の状態が残り、道具が1個減り、治った文がログに出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_each_cure() -> void:
	var cases := [
		["antidote_herb", [{"id": "poison", "display_name": "毒"}, {"id": "bleeding", "display_name": "出血"}], "poison", "毒"],
		["wake_herb", [{"id": "sleep", "display_name": "眠り"}, {"id": "poison", "display_name": "毒"}], "sleep", "眠り"],
		["numb_herb", [{"id": "paralysis", "display_name": "まひ"}, {"id": "poison", "display_name": "毒"}], "paralysis", "まひ"],
		# 出血は表示名を持たないIDのまま届く場合を確かめ、ログは日本語名の「出血」になります。
		["styptic_herb", ["bleeding", {"id": "poison", "display_name": "毒"}], "bleeding", "出血"],
	]
	for case: Array in cases:
		var opened: Dictionary = await _open("cure", case[1])
		var scene: Control = opened["scene"]
		var session: RefCounted = opened["session"]
		var inventory: RefCounted = opened["inventory"]
		_stock(inventory, {case[0]: 1})
		var hp_before := _hp(session, "a1")
		var used: Dictionary = scene.use_fruit(case[0], "a1")
		_check(used["ok"] and used["executed"], "%sを使える: %s" % [case[0], str(used)])
		var remaining: Array = []
		for effect: Variant in case[1]:
			var effect_id: String = effect if effect is String else effect["id"]
			if effect_id != case[2]:
				remaining.append(effect_id)
		_check(_effects(session, "a1") == remaining, "%sは%sだけ治す: %s" % [case[0], case[2], str(_effects(session, "a1"))])
		_check(_count(inventory, case[0]) == 0, "%sが1個減る" % case[0])
		_check(_hp(session, "a1") == hp_before, "%sはHPを変えない" % case[0])
		_check(scene.log_lines.has("a1の%sが治った。" % case[3]), "治った文を出す: %s" % str(scene.log_lines))
		scene.queue_free()
		await process_frame


# {
#   責務: [_check_panacea: 万能薬が4種すべてを治し、解除できない状態は残すことを戦闘画面で検査します]
#   処理: [
#     1: 毒2つ・眠り・まひ・出血と解除不可の状態を持つ味方a1へ万能薬を使います
#     2: 解除できる状態が全て消え、解除不可の状態だけが残り、1個だけ減ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_panacea() -> void:
	var opened: Dictionary = await _open(
		"cure",
		[
			{"id": "poison", "display_name": "毒"},
			{"id": "poison", "display_name": "毒"},
			{"id": "sleep", "display_name": "眠り"},
			{"id": "paralysis", "display_name": "まひ"},
			{"id": "bleeding", "display_name": "出血"},
			{"id": "lock", "display_name": "封印", "removable": false},
		]
	)
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var inventory: RefCounted = opened["inventory"]
	_stock(inventory, {"panacea": 2})
	var used: Dictionary = scene.use_fruit("panacea", "a1")
	_check(used["ok"] and used["executed"], "万能薬を使える: " + str(used))
	_check(_effects(session, "a1") == ["lock"], "解除できる状態は全て消え、解除不可の状態は残る: " + str(_effects(session, "a1")))
	_check(_count(inventory, "panacea") == 1, "万能薬は1個だけ減る")
	var cured_lines := 0
	for line: String in scene.log_lines:
		if line.ends_with("が治った。"):
			cured_lines += 1
	# 毒が2つあるため、解除できる5件（毒2・眠り・まひ・出血）をそれぞれ1行ずつ出します。
	_check(cured_lines == 5, "治った状態を1つずつ5行出す: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_refusals: 治せる状態が無い・戦闘不能・状態未設定・眠っている使用者では、何も消費せず手番も変えないことを検査します]
#   処理: [
#     1: 状態の無い味方、違う状態だけの味方、状態未設定の戦闘、戦闘不能の対象でそれぞれ拒否を確認します
#     2: 拒否では道具と戦闘が変わらず、理由の文が「治す状態がありません。」になることを確認します
#     3: 眠っている行動者は、道具を使えないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_refusals() -> void:
	var clean: Dictionary = await _open("cure", [])
	var scene: Control = clean["scene"]
	var session: RefCounted = clean["session"]
	_stock(clean["inventory"], {"antidote_herb": 1})
	var stock_before := _count(clean["inventory"], "antidote_herb")
	var before: Dictionary = session.snapshot()
	var refused: Dictionary = scene.use_fruit("antidote_herb", "a1")
	_check(not refused["ok"] and refused.get("reason") == "no_effect", "治す状態が無い味方は拒否: " + str(refused))
	_check(scene.log_lines.has("どくけし草は使えません。治す状態がありません。"), "理由の文を出す: " + str(scene.log_lines))
	_check(_count(clean["inventory"], "antidote_herb") == stock_before, "拒否では道具が減らない")
	_check(session.snapshot() == before, "拒否では戦闘を変えない")
	scene.queue_free()
	await process_frame

	var wrong: Dictionary = await _open("cure", [{"id": "sleep", "display_name": "眠り"}])
	scene = wrong["scene"]
	session = wrong["session"]
	_stock(wrong["inventory"], {"antidote_herb": 1})
	var wrong_before := _count(wrong["inventory"], "antidote_herb")
	refused = scene.use_fruit("antidote_herb", "a1")
	_check(not refused["ok"] and refused.get("reason") == "no_effect", "別の状態だけの味方は拒否: " + str(refused))
	_check(_effects(session, "a1") == ["sleep"], "別の状態は残る")
	_check(_count(wrong["inventory"], "antidote_herb") == wrong_before, "別の状態の拒否では道具が減らない")
	scene.queue_free()
	await process_frame

	var unset: Dictionary = await _open("cure", [], false)
	scene = unset["scene"]
	_stock(unset["inventory"], {"antidote_herb": 1})
	var unset_before := _count(unset["inventory"], "antidote_herb")
	refused = scene.use_fruit("antidote_herb", "a1")
	_check(not refused["ok"] and refused.get("reason") == "no_effect", "状態を設定していない戦闘では拒否: " + str(refused))
	_check(_count(unset["inventory"], "antidote_herb") == unset_before, "状態未設定の拒否では道具が減らない")
	scene.queue_free()
	await process_frame

	var dead: Dictionary = await _open("cure", [{"id": "poison", "display_name": "毒"}], true, true)
	scene = dead["scene"]
	_stock(dead["inventory"], {"antidote_herb": 1})
	var dead_before := _count(dead["inventory"], "antidote_herb")
	refused = scene.use_fruit("antidote_herb", "a1")
	_check(not refused["ok"] and refused.get("reason") == "target_dead", "戦闘不能の対象は拒否: " + str(refused))
	_check(_count(dead["inventory"], "antidote_herb") == dead_before, "戦闘不能の拒否では道具が減らない")
	scene.queue_free()
	await process_frame

	# 眠っている仲間は番が来ても動けないため、画面は番を渡さず、目覚めない（判定0.9）ままです。
	var sleeping: Dictionary = await _open(
		"cure", [{"id": "poison", "display_name": "毒"}], true, false, [{"id": "sleep", "display_name": "眠り"}]
	)
	scene = sleeping["scene"]
	session = sleeping["session"]
	var pending: Variant = session.snapshot()["pending"]
	_check(pending != null and pending["ticket"]["actor"]["id"] != "a2", "眠っている仲間a2には番が来ない: " + str(pending))
	_check(_effects(session, "a2") == ["sleep"], "眠っている仲間は目覚めない")
	scene.queue_free()
	await process_frame


# {
#   責務: [_press: 指定位置のコマンドを押し、画面の反映を待ちます]
#   処理: [1: ボタンのpressedを送り、二フレーム待ちます]
#   引数: [
#     scene: 戦闘画面（Control）
#     index: 押すボタンの位置（int）。範囲外なら何もしません
#   ]
#   戻り値: [result: なし（void）]
# }
func _press(scene: Control, index: int) -> void:
	if index < 0 or index >= scene.view.command_buttons.size():
		return
	(scene.view.command_buttons[index] as Button).pressed.emit()
	await process_frame
	await process_frame


# {
#   責務: [_labels: 画面に出ている項目名の並びを返します]
#   処理: [1: コマンドボタンの文字を集めます]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: 項目名の並び（Array）]
# }
func _labels(scene: Control) -> Array:
	return scene.view.command_buttons.map(func(button): return button.text)


# {
#   責務: [_index_of: 項目名に指定の文字を含む最初の位置を返します]
#   処理: [1: 並びを順に見て、含むものの位置を返します]
#   引数: [
#     labels: 項目名の並び（Array）
#     text: 探す文字（String）
#   ]
#   戻り値: [result: 位置（int）。無ければ-1]
# }
func _index_of(labels: Array, text: String) -> int:
	for index in labels.size():
		if str(labels[index]).contains(text):
			return index
	return -1


# {
#   責務: [_check_menu_path: 「どうぐ」から治す道具を選び、対象を選ぶ経路で毒が治ることを検査します]
#   処理: [
#     1: 行動者a2・毒のa1で戦闘を開始し、どうぐの一覧に治す道具が出ることを確認します
#     2: どくけし草→a1と選び、毒が消え、道具が1個減り、治った文が出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_menu_path() -> void:
	var opened: Dictionary = await _open("cure", [{"id": "poison", "display_name": "毒"}])
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var inventory: RefCounted = opened["inventory"]
	_stock(inventory, {"antidote_herb": 1})
	var before := _count(inventory, "antidote_herb")
	await _press(scene, _index_of(_labels(scene), "どうぐ"))
	var items := _labels(scene)
	_check(_index_of(items, "どくけし草") >= 0, "どうぐの一覧に治す道具が出る: " + str(items))
	await _press(scene, _index_of(_labels(scene), "どくけし草"))
	var targets := _labels(scene)
	_check(_index_of(targets, "a1") >= 0, "対象の一覧にa1が出る: " + str(targets))
	await _press(scene, _index_of(_labels(scene), "a1"))
	_check(_effects(session, "a1").is_empty(), "メニューから使うと毒が治る: " + str(_effects(session, "a1")))
	_check(_count(inventory, "antidote_herb") == before - 1, "メニューから使うと道具が1個減る")
	_check(scene.log_lines.has("a1の毒が治った。"), "メニューからの治った文: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_field_use: 探索中に治すだけの道具を使うと、理由を返して数を減らさないことを検査します]
#   処理: [
#     1: 所持品に道具を入れ、探索の使用処理へ実データのカタログを渡します
#     2: 使用が拒否され、理由が「戦闘中に使う道具です。」で、数が変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_field_use() -> void:
	var inventory = Inventory.new(SaveStore.new(_save_root), "cure")
	_stock(inventory, {"antidote_herb": 1})
	var before := _count(inventory, "antidote_herb")
	var service := FieldItemUse.new(Repository.new(_content_root), null, inventory, _items())
	var used: Dictionary = service.use_on("antidote_herb", "a1")
	_check(not used.get("ok", true), "探索中に治すだけの道具は拒否: " + str(used))
	_check(str(used.get("message", "")) == "戦闘中に使う道具です。", "探索中の理由の文: " + str(used))
	_check(_count(inventory, "antidote_herb") == before, "探索中の拒否では数が減らない")
	_check(service.reason_for("panacea", {"panacea": 1}) == "戦闘中に使う道具です。", "持ち物の理由も戦闘中の文")
