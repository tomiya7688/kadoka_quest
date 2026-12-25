# {
#   責務: [run_medicine_probe: 薬11種の定義・回復量・検証・店での購入と保存を実Godotで検査します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const Catalog = preload("res://engine/fruit_catalog.gd")
const ShopContract = preload("res://engine/shop_contract.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 引数のコンテンツと保存先で検査し、結果をBase64のJSONで出力します]
#   処理: [
#     1: 引数の mode が load なら、root の果物カタログの読込結果（ok・error・件数）だけを出します
#     2: mode が full なら、実データの定義・回復量・検証・購入から保存までを検査します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("引数はroot、mode、保存先です")
		quit(1)
		return
	var root: String = args[0]
	var loaded: Dictionary = Catalog.load_file(root.path_join(Catalog.FRUITS_PATH))
	var summary := {"ok": loaded.get("ok", false), "error": str(loaded.get("error", "")), "count": 0}
	if loaded.get("ok", false):
		summary["count"] = loaded["items"].size()
	if args[1] == "full":
		_check_full(root, loaded, args[2])
	var result := {"ok": failures.is_empty(), "failures": failures, "load": summary}
	print("KADOKA_MEDICINE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_full: 実データの薬の定義・回復量・検証・購入から保存までを検査します]
#   処理: [
#     1: 読込結果のIDが果物5種と薬11種の16件で、薬の割合が設計どおりか確かめます
#     2: 回復量（端数・上限・最低1）と、検証の拒否を確かめます
#     3: 店で買った薬を保存し、読み直しても数が残ることを確かめます
#   ]
#   引数: [
#     root: コンテンツのroot（String）
#     loaded: Catalog.load_fileの結果（Dictionary）
#     save_root: 保存先のディレクトリ（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_full(root: String, loaded: Dictionary, save_root: String) -> void:
	_expect(loaded.get("ok", false), "実データの果物と薬を読めること")
	if not loaded.get("ok", false):
		return
	var items: Dictionary = loaded["items"]
	var ids := items.keys()
	ids.sort()
	_expect(
		(
			ids
			== [
				"antidote_herb",
				"apple",
				"herb",
				"herb_plus",
				"herb_special",
				"magic_drop",
				"magic_water",
				"miracle_water",
				"numb_herb",
				"orange",
				"orange_bundle",
				"panacea",
				"pear",
				"persimmon",
				"styptic_herb",
				"wake_herb",
			]
		),
		"果物5種と薬11種の16件を読めること"
	)
	var expected := {
		"herb": [0.35, 0.0],
		"herb_plus": [0.6, 0.0],
		"herb_special": [1.0, 0.0],
		"magic_drop": [0.0, 0.3],
		"magic_water": [0.0, 0.6],
		"miracle_water": [1.0, 1.0],
	}
	for id: String in expected:
		var entry: Dictionary = items.get(id, {})
		_expect(
			(
				is_equal_approx(float(entry.get("heal_rate", -1.0)), expected[id][0])
				and is_equal_approx(float(entry.get("mp_rate", -1.0)), expected[id][1])
				and entry.get("favorites", null) == {}
			),
			id + "の割合が設計どおりで好みが無いこと"
		)
	for id: String in ["apple", "pear", "orange", "orange_bundle", "persimmon"]:
		_expect(is_equal_approx(float(items[id]["heal_rate"]), 0.2), id + "の果物の回復割合は0.2のままであること")
		_expect(Catalog.mp_rate_for(items, id) == 0.0, id + "の果物はMPを回復しないこと")
	# 回復量は最大値に割合を掛けて切り捨て、0にはならず1以上（端数）、最大値を超えません。
	_expect(Catalog.heal_amount(100, 0.35) == 35, "やくそうは最大HP100で35回復すること")
	_expect(Catalog.heal_amount(99, 0.6) == 59, "上やくそうは端数を切り捨てること")
	_expect(Catalog.heal_amount(37, 1.0) == 37, "特やくそうは最大HPまで回復すること")
	_expect(Catalog.heal_amount(1, 0.35) == 1, "端数が0になっても最低1回復すること")
	_expect(Catalog.heal_amount(10, 0.3) == 3, "まほうのしずくは最大MP10で3回復すること")
	_expect(Catalog.heal_amount(1, 0.6) == 1, "まほうの水は最大MP1でも最低1回復すること")
	_expect(Catalog.mp_rate_for(items, "magic_water") == 0.6, "まほうの水のMP割合は0.6であること")
	# 検証の拒否: 欠損、範囲外、両方0、不正な型を拒否します。
	var good := {"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": 0.5, "mp_rate": 0.0}}}
	_expect(Catalog.validate_medicines(good).get("ok", false), "最小の正常な薬を受理すること")
	var bad_medicines: Array = [
		{},
		{"schema_version": 2, "items": good["items"]},
		{"schema_version": 1, "items": {}},
		{"schema_version": 1, "items": {"a": {"hp_rate": 0.5, "mp_rate": 0.0}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "mp_rate": 0.0}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": 1.5, "mp_rate": 0.0}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": 0.5, "mp_rate": -0.1}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": INF, "mp_rate": 0.0}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": "0.5", "mp_rate": 0.0}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "hp_rate": 0.0, "mp_rate": 0.0}}},
		{"schema_version": 1, "items": {"a": 5}},
	]
	for index in bad_medicines.size():
		_expect(not Catalog.validate_medicines(bad_medicines[index]).get("ok", true), "不正な薬%dを拒否すること" % index)
	# IDが果物と重なれば拒否します。
	var fruit_items: Dictionary = {"apple": {"name": "りんご", "heal_rate": 0.2, "favorites": {}}}
	var duplicate := Catalog.merge_medicines(fruit_items, {"apple": good["items"]["a"]})
	_expect(not duplicate.get("ok", true) and duplicate.get("error", "") == "duplicate_item", "果物と同じIDの薬を拒否すること")
	# 店で買い、保存し、読み直して数が残ることを確かめます。
	var shops := ShopContract.load_file(root.path_join(ShopContract.SHOPS_PATH))
	_expect(shops.get("ok", false), "店の文書を読めること")
	var shop: Dictionary = ShopContract.shop_of(shops, "greenwood")["shop"]
	var store := SaveStore.new(save_root)
	var inventory := Inventory.new(store, "medicine")
	inventory.gain_rewards([], 200)
	var bought: Dictionary = inventory.buy(shop, "herb")
	_expect(bought.get("ok", false), "やくそうを店で買えること: " + str(bought))
	var again: Dictionary = inventory.buy(shop, "magic_drop")
	_expect(again.get("ok", false), "まほうのしずくを店で買えること: " + str(again))
	var reloaded: Dictionary = Inventory.new(store, "medicine").load_items()
	_expect(reloaded.get("ok", false), "保存した所持品を読み直せること")
	_expect(int(reloaded["items"].get("herb", 0)) == 1, "読み直したやくそうが1個であること")
	_expect(int(reloaded["items"].get("magic_drop", 0)) == 1, "読み直したまほうのしずくが1個であること")
	var used: Dictionary = Inventory.new(store, "medicine").consume("herb", 1)
	_expect(used.get("ok", false) and int(used["count"]) == 0, "読み直した薬を1個減らせること")


# {
#   責務: [_expect: 期待が偽なら説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
