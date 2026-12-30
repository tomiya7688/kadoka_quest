# {
#   責務: [run_fishing_probe: 釣りシステムの契約・データ読込・水域別テーブル・サイズ範囲・将来条件・竿補正・所持品保存を実Godotで検証します]
#   フィールド: [
#     failures: 失敗した検査の説明一覧（PackedStringArray）
#     checks: 実行した検査件数（int）
#     field: 実フィールド画面（Control）
#   ]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const FishingContract = preload("res://engine/fishing_contract.gd")
const Repository = preload("res://data/content_repository.gd")
const ItemNameRepository = preload("res://data/item_name_repository.gd")
const Inventory = preload("res://application/inventory.gd")

var failures: PackedStringArray = []
var checks := 0
var field


# {
#   責務: [_initialize: SceneTree初期化後に検査処理の実行を予約します]
#   処理: [1: _runを遅延呼び出しします]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_check: 条件を検査し、偽なら説明文をfailuresへ追加します]
#   処理: [1: checksを加算し、condが偽のときfailuresへ追記します]
#   引数: [
#     cond: 検証条件（bool）
#     label: 失敗時に出力する検査説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)


# {
#   責務: [_run: 全釣り検査を実行し、結果をbase64 JSONで標準出力へ出して終了します]
#   処理: [1: フィールド画面を起動し、契約・条件・フィールド連携・セーブ/ロード永続化の順に検証します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	field = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame

	var content_root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if content_root.is_empty():
		content_root = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var repo := Repository.new(content_root)
	var loaded: Dictionary = repo.load_fishing()
	_check(loaded.get("ok", false), "content_repository.load_fishing ok")
	var validated: Dictionary = FishingContract.validate_catalog(loaded.get("value"))
	_check(validated.get("ok", false), "validate_catalog ok")
	var catalog: Dictionary = validated.get("catalog", {})

	_check_catalog_and_names(content_root, catalog)
	_check_can_fish(catalog)
	_check_separation_and_tables(catalog)
	_check_conditions_and_rod(catalog)
	_check_field_inventory_persistence(catalog)

	print(
		(
			"KADOKA_FISHING_RESULT="
			+ Marshalls.utf8_to_base64(
				JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures), "checks": checks})
			)
		)
	)
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_catalog_and_names: 初期魚6種・4水域テーブル・名前/通常アイテム登録を確認します]
#   処理: [1: fishes・water_tablesの必須キーとItemNameRepositoryの公開結果を照合します]
#   引数: [
#     content_root: コンテンツルート（String）
#     catalog: 検証済み釣りカタログ（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_catalog_and_names(content_root: String, catalog: Dictionary) -> void:
	var expected_fishes := ["small_fish", "river_fish", "lake_fish", "sea_fish", "big_fish", "rare_fish"]
	for fish_id: String in expected_fishes:
		_check(catalog["fishes"].has(fish_id), "fish exists: " + fish_id)
	for water_type: String in ["river", "pond", "lake", "sea"]:
		_check(catalog["water_tables"].has(water_type), "water table exists: " + water_type)
	var names: Dictionary = ItemNameRepository.load_names(content_root)
	var plain_ids: Array = ItemNameRepository.load_plain_ids(content_root)
	for fish_id: String in expected_fishes:
		_check(names.has(fish_id) and not str(names[fish_id]).is_empty(), "item name exists: " + fish_id)
		_check(fish_id in plain_ids, "plain id exists: " + fish_id)


# {
#   責務: [_check_can_fish: 釣り可能地点判定が釣れない場所や不正イベントを拒否することを確認します]
#   処理: [1: grass/空タイル/非fishingイベント/未知水域の拒否と、water/riverでの許可を確認します]
#   引数: [catalog: 検証済み釣りカタログ（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_can_fish(catalog: Dictionary) -> void:
	var river_event := {"type": "fishing", "water_type": "river"}
	_check(FishingContract.can_fish(river_event, "water", catalog)["ok"], "water tile is fishable")
	_check(FishingContract.can_fish(river_event, "river", catalog)["ok"], "river tile is fishable")
	_check(
		not FishingContract.can_fish(river_event, "grass", catalog)["ok"],
		"grass tile rejected",
	)
	_check(
		not FishingContract.can_fish(river_event, "", catalog)["ok"],
		"empty tile rejected",
	)
	_check(
		not FishingContract.can_fish({"type": "message"}, "water", catalog)["ok"],
		"non-fishing event rejected",
	)
	_check(
		not FishingContract.can_fish({"type": "fishing", "water_type": "lava"}, "water", catalog)["ok"],
		"unknown water_type rejected",
	)


# {
#   責務: [_check_separation_and_tables: 成否判定と魚種抽選の分離・水域別テーブル差・サイズ範囲を確認します]
#   処理: [
#     1: 失敗rollでは魚種抽選せずcaught=falseを返すことを確認します
#     2: river/lake/seaで同じrollから異なる魚種が出ることを確認します
#     3: サイズがmin_cm〜max_cmの範囲内に収まることを確認します
#   ]
#   引数: [catalog: 検証済み釣りカタログ（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_separation_and_tables(catalog: Dictionary) -> void:
	var river_event := {"type": "fishing", "water_type": "river"}
	var miss := FishingContract.attempt_fishing(river_event, "water", catalog, 0.99, 0.0, 0.0)
	_check(miss["ok"] and not miss["caught"], "high success_roll causes miss without catch")
	_check(not miss.has("fish_id"), "miss result does not pick fish_id")

	var river_catch := FishingContract.attempt_fishing(river_event, "water", catalog, 0.1, 0.6, 0.5)
	_check(river_catch["ok"] and river_catch["caught"], "river catch succeeds")
	_check(river_catch["fish_id"] == "river_fish", "river roll 0.6 picks river_fish")

	var lake_catch := FishingContract.attempt_fishing(
		{"type": "fishing", "water_type": "lake"}, "water", catalog, 0.1, 0.5, 0.5
	)
	_check(lake_catch["ok"] and lake_catch["caught"], "lake catch succeeds")
	_check(lake_catch["fish_id"] == "lake_fish", "lake roll 0.5 picks lake_fish")

	var sea_catch := FishingContract.attempt_fishing({"type": "fishing", "water_type": "sea"}, "water", catalog, 0.1, 0.1, 0.5)
	_check(sea_catch["ok"] and sea_catch["caught"], "sea catch succeeds")
	_check(sea_catch["fish_id"] == "sea_fish", "sea roll 0.1 picks sea_fish")

	var fish_def: Dictionary = catalog["fishes"]["small_fish"]
	var min_size := FishingContract.roll_size_cm(fish_def, 0.0)
	var max_size := FishingContract.roll_size_cm(fish_def, 0.99999999)
	_check(min_size == int(fish_def["min_cm"]), "size roll 0.0 equals min_cm")
	_check(max_size == int(fish_def["max_cm"]), "size roll near 1.0 equals max_cm")


# {
#   責務: [_check_conditions_and_rod: 将来条件の拡張性と釣り竿補正を確認します]
#   処理: [
#     1: 条件付き仮想魚を注入し、context一致時のみ候補に残ることを確認します
#     2: 釣り竿なしでも釣果可能で、fishing_rod指定時は成功率が上がることを確認します
#   ]
#   引数: [catalog: 検証済み釣りカタログ（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_conditions_and_rod(catalog: Dictionary) -> void:
	_check(FishingContract.check_conditions({}, {}), "empty conditions always match")
	_check(
		FishingContract.check_conditions(
			{"weather": "rain", "time_of_day": ["night", "dusk"]}, {"weather": "rain", "time_of_day": "night"}
		),
		"matching weather and time_of_day conditions pass",
	)
	_check(
		not FishingContract.check_conditions({"weather": "rain"}, {"weather": "sunny"}),
		"mismatching weather condition fails",
	)

	var ext_catalog: Dictionary = catalog.duplicate(true)
	ext_catalog["fishes"]["small_fish"]["conditions"] = {"weather": "rain"}
	var sunny := FishingContract.filter_candidates("pond", ext_catalog, {"weather": "sunny"})
	var rainy := FishingContract.filter_candidates("pond", ext_catalog, {"weather": "rain"})
	_check(sunny.size() < rainy.size(), "future weather condition filters fish without changing core logic")

	var base_rate := FishingContract.compute_success_rate(catalog, "", 0.0)
	var rod_rate := FishingContract.compute_success_rate(catalog, "fishing_rod", 0.0)
	_check(rod_rate > base_rate, "fishing_rod increases success rate")


# {
#   責務: [_check_field_inventory_persistence: 実フィールド画面経由で釣果が所持品へ保存され再読込で維持されることを確認します]
#   処理: [
#     1: 釣れないタイル(grass)ではattempt_fishing_eventが拒否されることを確認します
#     2: 釣り可能タイル上で成功した釣果がInventoryに保存され、新しいInventoryインスタンスで読み戻せることを確認します
#   ]
#   引数: [catalog: 検証済み釣りカタログ（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_field_inventory_persistence(catalog: Dictionary) -> void:
	_check(field.persistence != null, "field persistence is initialized")
	if field.persistence == null:
		return
	var original_tiles: Array = field.session.world["tiles"].duplicate(true)
	var test_tiles: Array = original_tiles.duplicate(true)
	test_tiles[0][0] = "grass"
	test_tiles[0][1] = "water"
	field.session.world["tiles"] = test_tiles

	var blocked: Dictionary = field.attempt_fishing_event(
		{"type": "fishing", "water_type": "river", "x": 0, "y": 0}, 0.05, 0.1, 0.5
	)
	_check(not blocked["ok"] and blocked["error"] == "not_fishable", "field rejects fishing on grass tile")

	var caught: Dictionary = field.attempt_fishing_event(
		{"type": "fishing", "water_type": "lake", "x": 1, "y": 0}, 0.05, 0.5, 0.25
	)
	_check(caught.get("ok", false) and caught.get("caught", false), "field fishing succeeds on water tile")
	var fish_id := str(caught.get("fish_id", ""))
	_check(fish_id == "lake_fish", "field lake catch yields lake_fish")
	var fish_def: Dictionary = catalog["fishes"]["lake_fish"]
	_check(
		int(caught.get("size_cm", 0)) >= int(fish_def["min_cm"]) and int(caught.get("size_cm", 0)) <= int(fish_def["max_cm"]),
		"caught fish size within range",
	)

	var reloaded := Inventory.new(field.persistence.store, field.persistence.profile_name)
	var inv_result: Dictionary = reloaded.load_items()
	_check(inv_result.get("ok", false), "reloaded inventory ok")
	_check(int(inv_result.get("items", {}).get(fish_id, 0)) >= 1, "caught fish persists in reloaded inventory")

	field.session.world["tiles"] = original_tiles
