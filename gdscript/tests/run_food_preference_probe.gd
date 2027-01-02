# {
#   責務: [run_food_preference_probe: 食べ物カタログと食嗜好契約を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明一覧（PackedStringArray）]
# }
extends SceneTree

const ContentRepository = preload("res://data/content_repository.gd")
const FoodContract = preload("res://engine/food_preference_contract.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: _runを遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 10種読込・食嗜好倍率・使用処理・副効果・拒否条件・JSON往復を検証します]
#   処理: [
#     1: ContentRepository.load_foodsで実データを読み、10種定義を検証します
#     2: super_favorite/favorite/normal/dislikeの回復量差とかどか・まるの好みを確認します
#     3: 使用時のHP/MP回復・副効果・所持数消費・拒否条件・JSON往復を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.is_empty():
		push_error("引数にコンテンツのルートを渡してください")
		quit(1)
		return
	var repo := ContentRepository.new(user_args[0])
	var raw_result := repo.load_foods()
	_expect(raw_result.get("ok", false), "foods.jsonをContentRepositoryから読めること")
	var parsed := FoodContract.parse_catalog(raw_result.get("value"))
	_expect(parsed.get("ok", false), "foods.jsonを正常にパースできること")
	var catalog: Dictionary = parsed.get("catalog", {})
	var items: Dictionary = catalog.get("items", {})
	var expected_ids := [
		"bread",
		"cake",
		"cheese",
		"egg",
		"grilled_fish",
		"honey",
		"meat",
		"mushroom_dish",
		"onigiri",
		"veggie_soup",
	]
	var actual_ids := items.keys()
	actual_ids.sort()
	_expect(actual_ids == expected_ids, "食べ物10種がすべて揃っていること")

	# かどか・まるの人間向け食べ物嗜好と4段階ランクの回復量差を確認します。
	var kadoka_onigiri := FoodContract.preference_for(catalog, "kadoka", "onigiri")
	_expect(kadoka_onigiri.get("ok", false) and kadoka_onigiri.get("rank") == "super_favorite", "かどかはおにぎりが超好物であること")
	var maru_cake := FoodContract.preference_for(catalog, "maru", "cake")
	_expect(maru_cake.get("ok", false) and maru_cake.get("rank") == "super_favorite", "まるはケーキが超好物であること")
	var kadoka_bread := FoodContract.preference_for(catalog, "kadoka", "bread")
	_expect(kadoka_bread.get("ok", false) and kadoka_bread.get("rank") == "favorite", "かどかはパンが大好物であること")
	var maru_mushroom := FoodContract.preference_for(catalog, "maru", "mushroom_dish")
	_expect(maru_mushroom.get("ok", false) and maru_mushroom.get("rank") == "dislike", "まるはきのこ料理が苦手であること")
	var unknown_species_bread := FoodContract.preference_for(catalog, "unknown_species", "bread")
	_expect(unknown_species_bread.get("ok", false) and unknown_species_bread.get("rank") == "normal", "未定義種族の嗜好はnormalになること")

	var bread_def: Dictionary = items.get("bread", {})
	var super_hp := int(FoodContract.calculate_recovery(bread_def, 1.5)["hp_heal"])
	var fav_hp := int(FoodContract.calculate_recovery(bread_def, 1.25)["hp_heal"])
	var norm_hp := int(FoodContract.calculate_recovery(bread_def, 1.0)["hp_heal"])
	var dislike_hp := int(FoodContract.calculate_recovery(bread_def, 0.6)["hp_heal"])
	_expect(super_hp > fav_hp and fav_hp > norm_hp and norm_hp > dislike_hp, "超好物 > 大好物 > 通常 > 苦手の順で回復量が大きいこと")

	# 正常使用: HP/MP回復・所持数消費・元辞書非破壊を確認します。
	var inv := {"cake": 2, "veggie_soup": 1, "meat": 1}
	var target := {
		"species_id": "kadoka",
		"hp": 10,
		"max_hp": 100,
		"mp": 5,
		"max_mp": 40,
		"statuses": ["poison"],
		"active_buffs": [],
	}
	var cake_use := FoodContract.use_food(catalog, inv, target, "cake")
	_expect(cake_use.get("ok", false), "ケーキ使用が成功すること")
	_expect(cake_use.get("rank") == "super_favorite", "かどかのケーキ使用がsuper_favoriteになること")
	_expect(cake_use.get("hp_gained") == 54, "ケーキ超好物でHP54回復すること")
	_expect(cake_use.get("mp_gained") == 15, "ケーキ超好物でMP15回復すること")
	_expect(int(cake_use["inventory"].get("cake", 0)) == 1, "所持数が2から1へ減ること")
	_expect(int(inv.get("cake", 0)) == 2, "元の所持品辞書を変更しないこと")

	# 副効果: 状態回復（どく）と所持数0時のキー削除を確認します。
	var soup_use := FoodContract.use_food(catalog, cake_use["inventory"], cake_use["target"], "veggie_soup")
	_expect(soup_use.get("ok", false), "野菜スープ使用が成功すること")
	_expect("poison" in soup_use.get("cured_statuses", []), "野菜スープでどくが回復すること")
	_expect(not soup_use["target"].get("statuses", []).has("poison"), "どく状態が除去されること")
	_expect(not soup_use["inventory"].has("veggie_soup"), "所持数0でキーが消えること")

	# 副効果: 一時強化（buff）とJSON往復（セーブ/ロード模擬）を確認します。
	var meat_use := FoodContract.use_food(catalog, soup_use["inventory"], soup_use["target"], "meat")
	_expect(meat_use.get("ok", false), "焼いた肉使用が成功すること")
	_expect(meat_use.get("applied_buff", {}).get("stat") == "attack", "焼いた肉でattackバフが付与されること")
	var roundtrip_text := JSON.stringify({"inventory": meat_use["inventory"], "target": meat_use["target"]})
	var roundtrip: Variant = JSON.parse_string(roundtrip_text)
	_expect(roundtrip is Dictionary and int(roundtrip["inventory"].get("cake", 0)) == 1, "JSON往復で所持数が保持されること")
	_expect(roundtrip is Dictionary and roundtrip["target"].get("active_buffs", []).size() == 1, "JSON往復でバフ状態が保持されること")

	# 拒否条件: 所持不足・戦闘不能・未知ID・不正文書を確認します。
	var no_stock := FoodContract.use_food(catalog, meat_use["inventory"], meat_use["target"], "meat")
	_expect(not no_stock.get("ok", true) and no_stock.get("error") == "insufficient_item", "所持不足を拒否すること")
	var fainted := {"species_id": "kadoka", "hp": 0, "max_hp": 50}
	var fainted_use := FoodContract.use_food(catalog, {"bread": 1}, fainted, "bread")
	_expect(not fainted_use.get("ok", true) and fainted_use.get("error") == "target_fainted", "戦闘不能対象を拒否すること")
	var unknown_use := FoodContract.use_food(catalog, {"mystery": 1}, target, "mystery")
	_expect(not unknown_use.get("ok", true) and unknown_use.get("error") == "unknown_food", "未知IDを拒否すること")
	var unknown_pref := FoodContract.preference_for(catalog, "kadoka", "mystery")
	_expect(not unknown_pref.get("ok", true) and unknown_pref.get("error") == "unknown_food", "未知IDの嗜好照会を拒否すること")
	_expect(not FoodContract.parse_catalog({"schema_version": 2, "items": {}}).get("ok", true), "不正スキーマを拒否すること")
	_expect(not FoodContract.parse_catalog({"schema_version": 1, "items": {}}).get("ok", true), "空itemsを拒否すること")

	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_FOOD_PREFERENCE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_expect: 期待が偽なら失敗メッセージを記録します]
#   処理: [1: conditionがfalseのときにfailuresへmessageを追加します]
#   引数: [
#     condition: 期待条件が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
