# {
#   責務: [run_farming_probe: 栽培システムの純粋契約・データ読込・成長・水やり・収穫・セーブ/ロード復元を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const FarmingContract = preload("res://engine/farming_contract.gd")
const Repository = preload("res://data/content_repository.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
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
#   責務: [_run: 各栽培検査を実行し、結果をBase64のJSONで出力します]
#   処理: [
#     1: コンテンツルートからcrops.jsonを読み込んで定義を検査します
#     2: 区画判定・拒否・植付け・成長・水やりボーナス・完熟収穫・枯死なしを検査します
#     3: セーブ/ロードを跨いだ復元と旧セーブ後方互換を検査します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() != 2:
		push_error("コンテンツのルートと検査専用保存ディレクトリを渡してください")
		quit(1)
		return
	var crops := _check_real_crops(user_args[0])
	_check_rejections(crops)
	_check_lifecycle_and_no_wither(crops)
	_check_save_and_load(crops, user_args[1])
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_FARMING_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら失敗一覧へ追加します]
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
#   責務: [_check_real_crops: 実ファイルのcrops.jsonがContentRepository経由で読めることを検査します]
#   処理: [1: load_cropsで読み込み、parse_cropsで必須の初期作物6種が揃うことを確認します]
#   引数: [root: コンテンツルート（String）]
#   戻り値: [result: 正規化済み作物辞書（Dictionary）]
# }
func _check_real_crops(root: String) -> Dictionary:
	var repo := Repository.new(root)
	var loaded := repo.load_crops()
	_check(loaded.get("ok", false), "load_cropsが成功する: " + str(loaded))
	if not loaded.get("ok", false):
		return {}
	var parsed := FarmingContract.parse_crops(loaded["value"])
	_check(parsed["ok"] and parsed["warnings"].is_empty(), "crops.jsonの解析に警告がない: " + str(parsed["warnings"]))
	var crops: Dictionary = parsed["crops"]
	for crop_id: String in ["herb", "antidote_herb", "styptic_herb", "calm_herb", "meadow_flower", "fresh_veggie"]:
		_check(crops.has(crop_id), "必須作物を含む: " + crop_id)
		if crops.has(crop_id):
			_check(crops[crop_id]["withers"] == false, crop_id + "は枯死しない")
	return crops


# {
#   責務: [_check_rejections: 区画外・種なし・区画適性不一致・植付け済みが拒否されることを検査します]
#   処理: [1: それぞれの異常条件でplantを呼び、期待するerrorコードを確認します]
#   引数: [crops: 正規化済み作物辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_rejections(crops: Dictionary) -> void:
	var not_plot := {"kind": "message", "text": "ただの看板"}
	var res_not_plot := FarmingContract.plant(not_plot, "herb", crops, {"herb_seed": 1}, {}, 1000.0)
	_check(not res_not_plot["ok"] and res_not_plot["error"] == "not_farming_plot", "区画外イベントは拒否される")

	var field_event := {"kind": "farming_plot", "plot_id": "town_field_1", "bed_type": "field"}
	var res_no_seed := FarmingContract.plant(field_event, "herb", crops, {}, {}, 1000.0)
	_check(not res_no_seed["ok"] and res_no_seed["error"] == "missing_seed", "種なしでは植えられない")

	var res_bad_bed := FarmingContract.plant(field_event, "meadow_flower", crops, {"meadow_flower_seed": 1}, {}, 1000.0)
	_check(not res_bad_bed["ok"] and res_bad_bed["error"] == "incompatible_bed", "花壇専用の作物は畑に植えられない")

	var planted := FarmingContract.plant(field_event, "herb", crops, {"herb_seed": 2}, {}, 1000.0)
	_check(planted["ok"], "初回植付けが成功する")
	var res_occupied := FarmingContract.plant(field_event, "herb", crops, planted["inventory"], planted["plots"], 1005.0)
	_check(not res_occupied["ok"] and res_occupied["error"] == "plot_occupied", "植付け済み区画へは重ね植えできない")


# {
#   責務: [_check_lifecycle_and_no_wither: 植付け→成長→水やりボーナス→完熟収穫→枯死なし→再植付けを検査します]
#   処理: [
#     1: herbを植えて種消費を確認します
#     2: 時間経過で段階が進み、水やりで成長促進されることを確認します
#     3: 完熟後さらに長時間経過しても枯死せず収穫でき、水やり収量ボーナスが乗ることを確認します
#     4: 収穫後は区画が空き、再植付けできることを確認します
#   ]
#   引数: [crops: 正規化済み作物辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_lifecycle_and_no_wither(crops: Dictionary) -> void:
	var event := {"kind": "farming_plot", "plot_id": "garden_1", "bed_type": "flower_bed"}
	var herb: Dictionary = crops["herb"]
	var start_time := 1700000000.0
	var duration := float(herb["growth_seconds"])
	var inv := {"herb_seed": 2}
	var planted := FarmingContract.plant(event, "herb", crops, inv, {}, start_time)
	_check(planted["ok"], "植付け成功")
	_check(int(planted["inventory"].get("herb_seed", 0)) == 1, "種が1個消費される")
	_check(not inv.has("used"), "元の所持品辞書は変更されない")
	_check(int(inv["herb_seed"]) == 2, "元の所持品数が保持される")

	# 植えた直後は段階0・未完熟。
	var plots: Dictionary = planted["plots"]
	var s0 := FarmingContract.growth_stage(plots["garden_1"], herb, start_time)
	_check(s0["stage"] == 0 and not s0["ready"], "植えた直後は段階0で未完熟")

	# 成長時間40%時点: 水やりなしは段階1、水やりありは60%相当で段階1以上・進捗が速い。
	var mid_time := start_time + duration * 0.4
	var mid_dry := FarmingContract.growth_stage(plots["garden_1"], herb, mid_time)
	var watered := FarmingContract.water(event, plots)
	_check(watered["ok"] and watered["plot"]["watered"], "水やりが成功する")
	var mid_wet := FarmingContract.growth_stage(watered["plots"]["garden_1"], herb, mid_time)
	_check(mid_wet["progress"] > mid_dry["progress"], "水やりで成長進捗が加速する")
	_check(mid_wet["effective_elapsed"] > mid_dry["effective_elapsed"], "水やりで有効経過時間が増える")

	# 未完熟時は収穫不可。
	var early_harvest := FarmingContract.harvest(event, crops, planted["inventory"], watered["plots"], mid_time, 0.0)
	_check(not early_harvest["ok"] and early_harvest["error"] == "not_ready", "未完熟では収穫できない")

	# 成長時間70%時点: 水やり倍率1.5により 0.7 * 1.5 = 1.05 >= 1.0 で完熟。
	var wet_ready_time := start_time + duration * 0.7
	var dry_check := FarmingContract.growth_stage(plots["garden_1"], herb, wet_ready_time)
	var wet_check := FarmingContract.growth_stage(watered["plots"]["garden_1"], herb, wet_ready_time)
	_check(not dry_check["ready"] and wet_check["ready"], "水やりボーナスで早期に完熟する")

	# 10倍の時間が経過しても枯死しない。
	var far_future := start_time + duration * 10.0
	var late := FarmingContract.growth_stage(watered["plots"]["garden_1"], herb, far_future)
	_check(late["ready"] and not late["withered"] and late["stage"] == int(herb["stages"]), "長時間経過後も枯死せず完熟を維持する")

	# 水やり済み完熟収穫: roll=0.0 で最小1 + 水やりボーナス1 = 2個獲得し、区画が空く。
	var harvested := FarmingContract.harvest(event, crops, planted["inventory"], watered["plots"], far_future, 0.0)
	_check(harvested["ok"], "完熟後に収穫成功")
	_check(harvested["item_id"] == "herb" and int(harvested["quantity"]) == 2, "水やり収量ボーナスが加算される: " + str(harvested))
	_check(int(harvested["inventory"].get("herb", 0)) == 2, "収穫物がインベントリに付与される")
	_check(not harvested["plots"].has("garden_1"), "収穫後は区画が空になり再植付けできる")

	var replanted := FarmingContract.plant(event, "herb", crops, harvested["inventory"], harvested["plots"], far_future + 10.0)
	_check(replanted["ok"], "収穫後に同じ区画へ再植付けできる")


# {
#   責務: [_check_save_and_load: state.jsonへのfarming_plots保存・復元と旧セーブ後方互換を検査します]
#   処理: [
#     1: 旧セーブ（farming_plotsなし）を読み込み、空辞書として復元されることを確認します
#     2: 栽培状態を反映して保存し、再読込後に植付け時刻・水やり・成長状態が一致することを確認します
#   ]
#   引数: [
#     crops: 正規化済み作物辞書（Dictionary）
#     save_root: 検査専用保存ルート（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_save_and_load(crops: Dictionary, save_root: String) -> void:
	var store := SaveStore.new(save_root)
	var legacy_state := SaveContract.DEFAULT_STATE.duplicate(true)
	legacy_state["flags"]["custom_keep"] = true
	var saved_legacy := store.save_profile("farm_test", legacy_state, "", {})
	_check(saved_legacy["ok"], "旧セーブ保存が成功する: " + str(saved_legacy))

	var loaded_legacy := store.load_profile("farm_test")
	_check(loaded_legacy["ok"], "旧セーブ読込が成功する")
	_check(SaveContract.farming_plots(loaded_legacy["value"]).is_empty(), "farming_plotsが無い旧セーブは空辞書として扱う")

	var event := {"kind": "farming_plot", "plot_id": "persist_1", "bed_type": "field"}
	var planted := FarmingContract.plant(event, "fresh_veggie", crops, {"fresh_veggie_seed": 1}, {}, 1700001000.0)
	var watered := FarmingContract.water(event, planted["plots"])
	var next_state := SaveContract.apply_farming_plots(loaded_legacy["value"], watered["plots"])
	var saved := store.save_profile("farm_test", next_state, loaded_legacy["digest"], {})
	_check(saved["ok"], "栽培状態付きセーブ保存が成功する: " + str(saved))

	var reloaded := store.load_profile("farm_test")
	_check(reloaded["ok"], "栽培状態付きセーブ再読込が成功する")
	_check(reloaded["value"]["flags"].get("custom_keep", false) == true, "既存フラグが保持される")
	var restored_plots := SaveContract.farming_plots(reloaded["value"])
	_check(restored_plots.has("persist_1"), "栽培区画が復元される")
	if restored_plots.has("persist_1"):
		var plot: Dictionary = restored_plots["persist_1"]
		_check(plot["crop_id"] == "fresh_veggie" and plot["watered"] == true, "作物IDと水やり状態が復元される")
		var veggie: Dictionary = crops["fresh_veggie"]
		var restored_growth := FarmingContract.growth_stage(plot, veggie, 1700001000.0 + float(veggie["growth_seconds"]))
		_check(restored_growth["ready"] and not restored_growth["withered"], "ロード後も経過時間で完熟状態が破綻しない")
