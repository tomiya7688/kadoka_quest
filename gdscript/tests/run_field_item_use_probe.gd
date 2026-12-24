# {
#   責務: [run_field_item_use_probe: フィールドの「使う」を実Godotで検査し、回復量・保存の順番・失敗時の戻し・所持品画面の操作を確認します]
#   フィールド: [
#     failures: 失敗した期待動作の説明一覧（PackedStringArray）
#     checks: 確認した項目数（int）
#     field: 検査用のフィールド画面（Control）
#     service: 検査対象のfield_item_use（RefCounted）
#   ]
# }
# 設計書: docs/GDScript所持品設計.md
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const FieldItemUse = preload("res://application/field_item_use.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
const FruitCatalog = preload("res://engine/fruit_catalog.gd")
var failures: PackedStringArray = []
var checks := 0
var field
var service


# {
#   責務: [FlakyPersistence: 保存の呼出しの何回目かを指定して失敗させる、field_persistenceの検査用の代わりです]
#   フィールド: [
#     inner: 本物のfield_persistence（RefCounted）
#     calls: save_party_resourcesの呼出し回数（int）
#     failing_calls: 失敗させる呼出し回数の一覧（Array）
#   ]
# }
class FlakyPersistence:
	extends RefCounted
	var inner: RefCounted
	var calls := 0
	var failing_calls: Array = []

	# {
	#   責務: [_init: 本物の保存先を受け取り、読むだけは本物へ渡します]
	#   処理: [1: 本物のfield_persistenceを保持します]
	#   引数: [target: 本物のfield_persistence（RefCounted）]
	#   戻り値: [result: なし（void）]
	# }
	func _init(target: RefCounted) -> void:
		inner = target

	# {
	#   責務: [read_owned_roster: 仲間の読込を本物へ渡します]
	#   処理: [1: 本物のread_owned_rosterの結果を返します]
	#   引数: []
	#   戻り値: [result: 所有個体一覧の結果（Dictionary）]
	# }
	func read_owned_roster() -> Dictionary:
		return inner.read_owned_roster()

	# {
	#   責務: [save_party_resources: 指定の回数目だけ失敗させ、それ以外は本物の保存へ渡します]
	#   処理: [
	#     1: 呼出し回数を数えます
	#     2: 失敗させる回数に当たれば、保存せずに失敗を返します
	#     3: それ以外は本物の保存を実行します
	#   ]
	#   引数: [updates: 個体idからHP・MPまたはnullへの辞書（Dictionary）]
	#   戻り値: [result: 保存結果（Dictionary）]
	# }
	func save_party_resources(updates: Dictionary) -> Dictionary:
		calls += 1
		if calls in failing_calls:
			return {"ok": false, "message": "保存に失敗（検査）"}
		return inner.save_party_resources(updates)


# {
#   責務: [FlakyInventory: 道具の消費だけを失敗させられる、Inventoryの検査用の代わりです]
#   フィールド: [
#     inner: 本物のInventory（RefCounted）
#     fail_consume: 消費を失敗させるか（bool）
#   ]
# }
class FlakyInventory:
	extends RefCounted
	var inner: RefCounted
	var fail_consume := false

	# {
	#   責務: [_init: 本物の所持品を受け取ります]
	#   処理: [1: 本物のInventoryを保持します]
	#   引数: [target: 本物のInventory（RefCounted）]
	#   戻り値: [result: なし（void）]
	# }
	func _init(target: RefCounted) -> void:
		inner = target

	# {
	#   責務: [load_items: 所持品の読込を本物へ渡します]
	#   処理: [1: 本物のload_itemsの結果を返します]
	#   引数: []
	#   戻り値: [result: 所持品の読込結果（Dictionary）]
	# }
	func load_items() -> Dictionary:
		return inner.load_items()

	# {
	#   責務: [consume: 指定時だけ消費を失敗させ、それ以外は本物の消費へ渡します]
	#   処理: [
	#     1: 消費の失敗が指定されていれば、減らさずに失敗を返します
	#     2: それ以外は本物の消費を実行します
	#   ]
	#   引数: [
	#     item_id: 道具ID（String）
	#     amount: 減らす数（Variant）
	#   ]
	#   戻り値: [result: 消費結果（Dictionary）]
	# }
	func consume(item_id: String, amount: Variant = 1) -> Dictionary:
		if fail_consume:
			return {"ok": false, "message": "消費に失敗（検査）"}
		return inner.consume(item_id, amount)


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 回復量、保存の順番、失敗時の戻し、画面の操作を順に検査し、結果を出力して終了します]
#   処理: [
#     1: フィールド画面を開き、所持品の担当と果物の定義を用意します
#     2: 戦闘と同じ最大HPになるかを確認します
#     3: 回復量・好物・上限・まとめたみかんを、保存の読み直しで確認します
#     4: 使えない場合と、戦闘不能の仲間には何も書かないことを確認します
#     5: 保存と消費の失敗で、元に戻ることを確認します
#     6: 所持品画面を、メニューとキーから操作して確認します
#     7: 結果をbase64のJSONで出力します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	field = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("greenwood")
	await process_frame
	var inventory := Inventory.new(field.persistence.store, field.persistence.profile_name)
	var fruits: Dictionary = FruitCatalog.load_file(field.repository.root.path_join(FruitCatalog.FRUITS_PATH))
	_check(fruits.get("ok", false), "果物の定義を読める")
	service = FieldItemUse.new(field.repository, field.persistence, inventory, fruits["items"])
	await _check_max_matches_battle()
	await _check_heal_and_save()
	await _check_refusals()
	await _check_fallen()
	await _check_save_and_consume_failures()
	await _check_screen()
	print(
		(
			"KADOKA_FIELD_ITEM_USE_RESULT="
			+ Marshalls.utf8_to_base64(
				JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures), "checks": checks})
			)
		)
	)
	quit(0)


# {
#   責務: [_check_max_matches_battle: 仲間の最大HPが、戦闘に出た時の味方の最大HPと同じことを確認します]
#   処理: [
#     1: 別のフィールドで野生戦闘を開始し、味方の最大HP・最大MPを取り出します
#     2: 使う操作が求める最大HP・最大MPと比べます
#     3: 検査用の画面を捨てます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_max_matches_battle() -> void:
	var battle_field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(battle_field)
	await process_frame
	battle_field.open_map("greenwood")
	await process_frame
	var opened: bool = battle_field.start_wild_battle(0.0, 0.0)
	_check(opened, "検査用の戦闘を開始できる")
	var allies: Array = battle_field.battle_scene._session.snapshot()["teams"]["allies"]
	var members: Array = service.members()["members"]
	_check(members.size() == allies.size() and members.size() == 2, "仲間の数が戦闘の味方と同じ")
	for member: Dictionary in members:
		for ally: Dictionary in allies:
			if ally["identity"]["id"] == member["id"]:
				_check(
					member["max_hp"] == ally["stats"]["hp"] and member["max_mp"] == ally["stats"]["mp"],
					"最大HP・MPが戦闘と同じ: %s" % member["id"]
				)
	battle_field.queue_free()
	await process_frame


# {
#   責務: [_check_heal_and_save: 回復量・好物の補正・上限・まとめたみかんを、保存を読み直して確認します]
#   処理: [
#     1: 通常の果物を、HPの減った仲間1体へ使い、回復量・MP・道具の減りを確認します
#     2: 好物の仲間へ使い、好物の割合で回復することを確認します
#     3: 最大HPを超えないことを確認します
#     4: まとめたみかんを全員へ使い、全員が回復して道具が1個減ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_heal_and_save() -> void:
	# 通常の果物: スライム（m1）へりんご1個。好物ではない割合を使います。
	_set_items({"apple": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": {"hp": 1, "mp": 0}})
	var m1: Dictionary = _member("m1")
	var expect := mini(m1["max_hp"] - 1, FruitCatalog.heal_amount(m1["max_hp"], 0.2))
	var result: Dictionary = service.use_on("apple", "m1")
	_check(result["ok"], "りんごを1体へ使える: " + str(result.get("message", "")))
	var fresh_state := _fresh_state()
	var fresh_items: Dictionary = Inventory.new(SaveStore.new(_save_root()), "default").load_items()["items"]
	var saved_m1: Dictionary = SaveContract.party_resources(fresh_state).get("m1", {})
	_check(saved_m1.get("hp") == 1 + expect, "回復量が戦闘と同じ計算になる: %s / 期待%d" % [saved_m1, 1 + expect])
	_check(saved_m1.get("mp") == 0, "MPは変わらない")
	_check(not fresh_items.has("apple") or fresh_items["apple"] == 0, "りんごが1個減る: %s" % [fresh_items])
	_check(SaveContract.party_resources(fresh_state).get("m2", {}).get("hp") == 1, "使わなかった仲間は変わらない")
	# 好物: モンスター（種族kadoka）はりんごの好物で、割合が0.25になる。
	_set_items({"apple": 2})
	_save_resources({"m2": {"hp": 1, "mp": 0}})
	var m2: Dictionary = _member("m2")
	var favorite_rate: float = FruitCatalog.heal_rate_for(service.fruit_items, "apple", m2["species_id"])["rate"]
	_check(is_equal_approx(favorite_rate, 0.25), "好物の割合を使う: %s" % favorite_rate)
	var favored_expect := mini(m2["max_hp"] - 1, FruitCatalog.heal_amount(m2["max_hp"], favorite_rate))
	_check(service.use_on("apple", "m2")["ok"], "好物の仲間へ使える")
	_check(_saved("m2").get("hp") == 1 + favored_expect, "好物の回復量になる: %s" % [_saved("m2")])
	# 上限: 最大HPの1だけ手前から使うと、最大HPで止まる。
	_save_resources({"m2": {"hp": m2["max_hp"] - 1, "mp": 0}})
	_check(service.use_on("apple", "m2")["ok"], "上限のための使用が成功する")
	_check(_saved("m2").get("hp") == m2["max_hp"], "最大HPを超えない: %s" % [_saved("m2")])
	# まとめたみかん: 全員へ使い、両方が回復して道具が1個減る。
	_set_items({"orange_bundle": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": {"hp": 1, "mp": 0}})
	var bundle_result: Dictionary = service.use_all("orange_bundle")
	_check(bundle_result["ok"], "まとめたみかんを全員へ使える: " + str(bundle_result.get("message", "")))
	_check(_saved("m1").get("hp") == 1 + mini(m1["max_hp"] - 1, FruitCatalog.heal_amount(m1["max_hp"], 0.2)), "まとめたみかんで1体目が回復")
	_check(
		_saved("m2").get("hp") == 1 + mini(m2["max_hp"] - 1, FruitCatalog.heal_amount(m2["max_hp"], 0.2)),
		"まとめたみかんで2体目が回復（好物ではない割合）"
	)
	_check(_items()["orange_bundle"] == 0, "まとめたみかんが1個減る")


# {
#   責務: [_check_refusals: 満タン・カゴ・0個の時は使えず、セーブの中身が変わらないことを確認します]
#   処理: [
#     1: 全員が満タンのりんごとまとめたみかんは使えず、ファイルが変わらないことを確認します
#     2: カゴは使えず理由が出ることを確認します
#     3: 0個の果物は使えないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_refusals() -> void:
	_set_items({"apple": 1, "orange_bundle": 1, "kago": 1})
	_save_resources({"m1": null, "m2": null})
	var state_before := _state_bytes()
	var items_before := _items_bytes()
	var full: Dictionary = service.use_on("apple", "m1")
	_check(not full["ok"] and str(full["message"]).contains("満タン"), "満タンの仲間へは使えない: " + str(full.get("message", "")))
	var all_full: Dictionary = service.use_all("orange_bundle")
	_check(not all_full["ok"] and str(all_full["message"]).contains("満タン"), "全員満タンではまとめたみかんは使えない")
	_check(_state_bytes() == state_before and _items_bytes() == items_before, "満タンの拒否でファイルが変わらない")
	var kago_reason: String = service.reason_for("kago", _items())
	_check(not kago_reason.is_empty(), "カゴの理由が出る: " + kago_reason)
	var kago: Dictionary = service.use_on("kago", "m1")
	_check(not kago["ok"], "カゴは使えない")
	_check(_state_bytes() == state_before and _items_bytes() == items_before, "カゴの拒否でファイルが変わらない")
	_set_items({"apple": 0})
	_save_resources({"m1": {"hp": 1, "mp": 0}})
	var empty_state := _state_bytes()
	var empty_items := _items_bytes()
	var none: Dictionary = service.use_on("apple", "m1")
	_check(not none["ok"], "0個のりんごは使えない")
	_check(_state_bytes() == empty_state and _items_bytes() == empty_items, "0個の拒否でファイルが変わらない")


# {
#   責務: [_check_fallen: 戦闘不能の仲間には果物・MPの薬・まとめたみかんが効かず、道具も保存値も変わらないことを確認します]
#   処理: [
#     1: 倒れた仲間へ果物とMPだけの薬を使い、理由と、ファイルが変わらないことを確認します
#     2: まとめたみかんは、残りが満タンの場合と全員が倒れた場合に拒否することを確認します
#     3: まとめたみかんは、倒れた仲間を除いて回復することを確認します
#     4: 仲間を選ぶ一覧に「戦闘不能」が出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_fallen() -> void:
	var mp_item := ""
	for item_id: String in service.fruit_items:
		var rate: Dictionary = FruitCatalog.heal_rate_for(service.fruit_items, item_id, "slime")
		if FruitCatalog.mp_rate_for(service.fruit_items, item_id) > 0.0 and float(rate.get("rate", 1.0)) == 0.0:
			mp_item = item_id
	_check(not mp_item.is_empty(), "MPだけの薬がある")
	_set_items({"apple": 1, "orange_bundle": 1, mp_item: 1})
	_save_resources({"m1": {"hp": 0, "mp": 0}, "m2": null})
	var state_before := _state_bytes()
	var items_before := _items_bytes()
	for item_id: String in ["apple", mp_item]:
		var refused: Dictionary = service.use_on(item_id, "m1")
		_check(
			not refused["ok"] and str(refused["message"]).ends_with("は倒れています。宿屋で休むと元気になります。"),
			"倒れた仲間へは使えない: %s %s" % [item_id, refused.get("message", "")]
		)
	var rest_full: Dictionary = service.use_all("orange_bundle")
	_check(not rest_full["ok"] and rest_full["message"] == "倒れていない仲間は満タンです。", "残りが満タン: %s" % [rest_full])
	_check(_state_bytes() == state_before and _items_bytes() == items_before, "倒れた仲間の拒否でファイルが変わらない")
	_save_resources({"m2": {"hp": 0, "mp": 0}})
	state_before = _state_bytes()
	var all_down: Dictionary = service.use_all("orange_bundle")
	_check(not all_down["ok"] and str(all_down["message"]).begins_with("仲間は全員倒れています。"), "全員戦闘不能: %s" % [all_down])
	_check(_state_bytes() == state_before and _items_bytes() == items_before, "全員戦闘不能の拒否でファイルが変わらない")
	_save_resources({"m2": {"hp": 1, "mp": 0}})
	var partial: Dictionary = service.use_all("orange_bundle")
	_check(partial["ok"] and str(partial["message"]).begins_with("倒れていない仲間のHPを回復しました。"), "一部戦闘不能: %s" % [partial])
	_check(_saved("m1") == {"hp": 0, "mp": 0}, "まとめたみかんでも倒れた仲間は起きない: %s" % [_saved("m1")])
	_check(_saved("m2").get("hp", 0) > 1, "立っている仲間は回復する")
	_set_items({"apple": 1})
	await _open_from_menu()
	var view = field.inventory_view
	view.use_button.pressed.emit()
	await process_frame
	_check(view.member_list.get_item_text(0).ends_with("戦闘不能"), "倒れた仲間の表示: " + view.member_list.get_item_text(0))
	_check(not view.member_list.get_item_text(1).contains("戦闘不能"), "立っている仲間には付けない")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	_check(not view.visible, "所持品画面を閉じる")
	_save_resources({"m1": null, "m2": null})


# {
#   責務: [_check_save_and_consume_failures: HPの保存、道具の消費、その両方の戻しの失敗を、元の保存と所持品に戻ることで確認します]
#   処理: [
#     1: HPの保存が失敗したら、道具もHPも変わらないことを確認します
#     2: 道具の消費が失敗したら、HPが元の保存値へ戻り、保存値のない仲間は書かれないことを確認します
#     3: 戻しも失敗したら、回復したまま残ることを理由に書くことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_save_and_consume_failures() -> void:
	# HPの保存が失敗: 1回目の保存を失敗させる。
	_set_items({"apple": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": null})
	var flaky := FlakyPersistence.new(field.persistence)
	flaky.failing_calls = [1]
	var saving := FieldItemUse.new(
		field.repository, flaky, Inventory.new(field.persistence.store, field.persistence.profile_name), service.fruit_items
	)
	var failed_save: Dictionary = saving.use_on("apple", "m1")
	_check(
		not failed_save["ok"] and str(failed_save["message"]).contains("HPを保存できません"),
		"HPの保存失敗は拒否: " + str(failed_save.get("message", ""))
	)
	_check(_items()["apple"] == 1, "HPの保存失敗では道具が減らない")
	_check(_saved("m1").get("hp") == 1, "HPの保存失敗ではHPが変わらない")
	# 道具の消費が失敗: HPは保存値の1へ戻り、保存値のないm2は書かれないままになる。
	_set_items({"apple": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": null})
	var consume_flaky := FlakyInventory.new(Inventory.new(field.persistence.store, field.persistence.profile_name))
	consume_flaky.fail_consume = true
	var consuming := FieldItemUse.new(field.repository, field.persistence, consume_flaky, service.fruit_items)
	var failed_consume: Dictionary = consuming.use_on("apple", "m1")
	_check(
		not failed_consume["ok"] and str(failed_consume["message"]).contains("HPは元に戻しました"),
		"消費の失敗は理由を出す: " + str(failed_consume.get("message", ""))
	)
	_check(_saved("m1") == {"hp": 1, "mp": 0}, "消費の失敗でHPが元の保存値へ戻る: %s" % [_saved("m1")])
	_check(not SaveContract.party_resources(_fresh_state()).has("m2"), "保存値のなかった仲間は書かれないまま")
	_check(_items()["apple"] == 1, "消費の失敗で道具が減らない")
	# 戻しも失敗: 2回目の保存（戻し）を失敗させる。回復したまま残ったことを理由に書く。
	_set_items({"apple": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": null})
	var both := FlakyPersistence.new(field.persistence)
	both.failing_calls = [2]
	var both_consume := FlakyInventory.new(Inventory.new(field.persistence.store, field.persistence.profile_name))
	both_consume.fail_consume = true
	var stuck := FieldItemUse.new(field.repository, both, both_consume, service.fruit_items)
	var stuck_result: Dictionary = stuck.use_on("apple", "m1")
	_check(
		not stuck_result["ok"] and str(stuck_result["message"]).contains("回復したが、道具を減らせなかった"),
		"戻しも失敗すると、そのまま表示する: " + str(stuck_result.get("message", ""))
	)
	_check(_saved("m1").get("hp") > 1, "戻せなかった時は回復したHPが残る")
	_check(_items()["apple"] == 1, "道具は減っていない")
	_save_resources({"m1": null, "m2": null})


# {
#   責務: [_check_screen: 所持品画面をメニューから開き、キーで仲間を選んで使い、Escで道具の一覧へ戻り、もう一度で閉じることを確認します]
#   処理: [
#     1: 仲間のHPを減らし、りんごを1個だけ持たせてメニューの「もちもの」を押します
#     2: Tab・Enterで「使う」から仲間の一覧を開き、Enterで1体に使います
#     3: 結果の文が残り、保存と表示が更新されていることを確認します
#     4: もう一度りんごを持たせて仲間の一覧を開き、Escで道具の一覧へ、もう一度Escで閉じることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_screen() -> void:
	_set_items({"apple": 1, "kago": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": null})
	await _open_from_menu()
	var view = field.inventory_view
	_check(view.visible, "メニューのもちもので所持品画面が開く")
	_check(view.item_list.has_focus(), "開いた時は一覧にフォーカスがある")
	_check(view.item_list.item_count == 2, "りんごとカゴの2行が並ぶ: %d" % view.item_list.item_count)
	_check(view._selected_id == "apple" and not view.use_button.disabled, "りんごを選ぶと「使う」を押せる")
	_check(view.detail.text.contains("戦闘と探索で使えます"), "りんごの説明が更新されている: " + view.detail.text)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	_check(view.use_button.has_focus(), "Tabで「使う」へ移る")
	await _tap(KEY_ENTER)
	await process_frame
	await process_frame
	_check(view._member_mode and view.member_list.visible and not view.item_list.visible, "「使う」で仲間の一覧が出る")
	_check(view.member_list.item_count == 2, "仲間の一覧に2体が並ぶ")
	_check(view.member_list.has_focus(), "仲間の一覧にフォーカスがある")
	await _tap(KEY_ENTER)
	await process_frame
	_check(not view._member_mode and view.item_list.visible, "Enterで使うと道具の一覧へ戻る")
	_check(_items().get("apple", 0) == 0, "キーで使うとりんごが減る")
	_check(_saved("m1").get("hp", 0) > 1, "キーで使うとHPが戻る")
	_check(field.owned_snapshot["party_resources"].get("m1", {}).get("hp", 0) > 1, "仲間の表示が保存値で読み直される")
	_check(view.use_note.text.contains("回復"), "結果の文が出る: " + view.use_note.text)
	view.refresh()
	_check(view.use_note.text.contains("回復"), "一覧を読み直しても結果の文は消えない")
	# Escの段階: 仲間の一覧→道具の一覧→閉じる。
	_set_items({"apple": 1, "kago": 1})
	_save_resources({"m1": {"hp": 1, "mp": 0}, "m2": null})
	view.refresh()
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	await process_frame
	await process_frame
	_check(view._member_mode, "もう一度「使う」で仲間の一覧が出る")
	await _tap(KEY_ESCAPE)
	await process_frame
	_check(view.visible and not view._member_mode and view.item_list.visible, "Escで道具の一覧へ戻り、画面は閉じない")
	await _tap(KEY_ESCAPE)
	await process_frame
	_check(not view.visible, "もう一度Escで所持品画面を閉じる")
	_save_resources({"m1": null, "m2": null})


# {
#   責務: [_open_from_menu: フィールドのメニューから「もちもの」を押して所持品画面を開きます]
#   処理: [
#     1: メニューを開き、「もちもの」の押しボタンを探します
#     2: 押しボタンを押し、描画を進めます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _open_from_menu() -> void:
	field.chrome.toggle_menu()
	await process_frame
	for button: Button in field.chrome.menu_actions:
		if button.text == "もちもの":
			button.pressed.emit()
	await process_frame
	await process_frame


# {
#   責務: [_tap: キーを押して離す操作を、入力として1回ずつ送ります]
#   処理: [
#     1: 押したイベントと離したイベントを順に入力へ送ります
#     2: 送るたびに描画を1フレーム進めます
#   ]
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


# {
#   責務: [_save_root: 検査用のセーブ領域の場所を返します]
#   処理: [1: 環境変数のセーブ領域を返します]
#   引数: []
#   戻り値: [result: セーブ領域のパス（String）]
# }
func _save_root() -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")


# {
#   責務: [_profile_dir: 既定の保存名のセーブフォルダを返します]
#   処理: [1: セーブ領域に既定の保存名を足したパスを返します]
#   引数: []
#   戻り値: [result: 既定の保存フォルダのパス（String）]
# }
func _profile_dir() -> String:
	return _save_root().path_join("default")


# {
#   責務: [_state_bytes: state.jsonの中身を比べるために読みます]
#   処理: [1: state.jsonのバイト列を返します]
#   引数: []
#   戻り値: [result: state.jsonのバイト列（PackedByteArray）]
# }
func _state_bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(_profile_dir().path_join("state.json"))


# {
#   責務: [_items_bytes: items.jsonの中身を比べるために読みます]
#   処理: [1: items/items.jsonのバイト列を返します]
#   引数: []
#   戻り値: [result: items.jsonのバイト列（PackedByteArray）]
# }
func _items_bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(_profile_dir().path_join("items").path_join("items.json"))


# {
#   責務: [_fresh_state: 別のインスタンスで、セーブのstate.jsonを読み直します]
#   処理: [1: 新しいSaveStoreで既定の保存名を読み、状態を返します]
#   引数: []
#   戻り値: [result: セーブ状態（Dictionary）]
# }
func _fresh_state() -> Dictionary:
	var loaded: Dictionary = SaveStore.new(_save_root()).load_profile("default")
	return loaded["value"] if loaded["ok"] else {}


# {
#   責務: [_items: 所持品を別のインスタンスで読み直します]
#   処理: [1: 新しいInventoryで読み、道具IDごとの個数を返します]
#   引数: []
#   戻り値: [result: 道具IDごとの個数（Dictionary）]
# }
func _items() -> Dictionary:
	var loaded: Dictionary = Inventory.new(SaveStore.new(_save_root()), "default").load_items()
	return loaded["items"] if loaded["ok"] else {}


# {
#   責務: [_saved: 保存されている仲間のHP・MPを読み直して返します]
#   処理: [1: 個体idの保存値を、新しい読込で取り出します]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: hpとmpを持つ辞書。保存値がなければ空（Dictionary）]
# }
func _saved(id: String) -> Dictionary:
	return SaveContract.party_resources(_fresh_state()).get(id, {})


# {
#   責務: [_member: 編成中の仲間1体を、検査用の一覧から取り出します]
#   処理: [1: 仲間の一覧から個体IDが一致するものを返します]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: 仲間の辞書（Dictionary）。無ければ空]
# }
func _member(id: String) -> Dictionary:
	for member: Dictionary in service.members()["members"]:
		if member["id"] == id:
			return member
	return {}


# {
#   責務: [_set_items: 検査用に所持品を指定の内容へ置き換えます]
#   処理: [1: 現在のdigestを読み、指定の個数だけの文書を保存します]
#   引数: [items: 道具IDごとの個数（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _set_items(items: Dictionary) -> void:
	var inventory := Inventory.new(field.persistence.store, field.persistence.profile_name)
	var loaded: Dictionary = inventory.load_items()
	var written: Dictionary = inventory.save_document({"schema_version": 1, "items": items}, loaded["digest"])
	_check(written["ok"], "検査用の所持品を保存できる")


# {
#   責務: [_save_resources: 検査用に仲間のHP・MPを指定の内容で保存します]
#   処理: [1: 本物のfield_persistenceで保存し、成功を確認します]
#   引数: [updates: 個体idからHP・MPまたはnullへの辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _save_resources(updates: Dictionary) -> void:
	var saved: Dictionary = field.persistence.save_party_resources(updates)
	_check(saved["ok"], "検査用のHP・MPを保存できる: " + str(saved.get("message", "")))


# {
#   責務: [_check: 条件が偽なら失敗一覧へ説明を追加し、確認した項目数を数えます]
#   処理: [
#     1: 確認数を1増やします
#     2: 偽の時だけ説明を追加します
#   ]
#   引数: [
#     condition: 期待する条件（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
