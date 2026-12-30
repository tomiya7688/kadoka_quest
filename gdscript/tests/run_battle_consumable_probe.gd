# {
#   責務: [run_battle_consumable_probe: 戦闘用消耗品7種のデータ読込・使用可否・重ね掛け規則・所持数消費・セーブ/ロード整合性を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const BattleConsumableContract = preload("res://engine/battle_consumable_contract.gd")
const InventoryContract = preload("res://engine/inventory_contract.gd")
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
#   責務: [_run: 各戦闘用消耗品検査を実行し、結果をBase64のJSONで出力します]
#   処理: [
#     1: 実ファイルのbattle_consumables.jsonを読み込んで全7種を検査します
#     2: 正常系・重ね掛け規則・使用不能拒否・動的拡張・上限なし・セーブ/ロード整合性を検査します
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
	var catalog := _check_real_catalog(user_args[0])
	if not catalog.is_empty():
		_check_all_seven_normal_cases(catalog)
		_check_stack_rules(catalog)
		_check_rejections(catalog)
		_check_no_arbitrary_cap(catalog)
		_check_inventory_save_roundtrip(catalog, user_args[1])
	_check_dynamic_catalog_validation()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BATTLE_CONSUMABLES_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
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
#   責務: [_check_real_catalog: 実ファイルのbattle_consumables.jsonを解析し7種が警告なしで揃うことを確認します]
#   処理: [1: JSONファイルを読み込みparse_catalogで検証します]
#   引数: [root: コンテンツルート（String）]
#   戻り値: [result: 正規化済み消耗品辞書（Dictionary）]
# }
func _check_real_catalog(root: String) -> Dictionary:
	var path := root.path_join(BattleConsumableContract.CATALOG_PATH)
	var raw := FileAccess.get_file_as_string(path)
	_check(not raw.is_empty(), "battle_consumables.jsonを読める: " + path)
	if raw.is_empty():
		return {}
	var doc: Variant = JSON.parse_string(raw)
	var parsed := BattleConsumableContract.parse_catalog(doc)
	_check(parsed["ok"] and parsed["warnings"].is_empty(), "カタログ解析に警告がない: " + str(parsed["warnings"]))
	var items: Dictionary = parsed["items"]
	var expected := [
		"power_powder",
		"guard_powder",
		"speed_powder",
		"magic_powder",
		"smoke_bomb",
		"scent_bomb",
		"disrupt_powder",
	]
	for item_id: String in expected:
		_check(items.has(item_id), "必須消耗品を含む: " + item_id)
	return items


# {
#   責務: [_check_all_seven_normal_cases: 消耗品7種すべての正常系使用と所持数消費を検査します]
#   処理: [
#     1: バフ粉4種・smoke_bomb・scent_bomb・disrupt_powderを順に適用します
#     2: 効果種別・対象・倍率/補正・持続ターン・所持数減少・元辞書不変を確認します
#   ]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_all_seven_normal_cases(catalog: Dictionary) -> void:
	var buff_specs := [
		["power_powder", "attack"],
		["guard_powder", "defense"],
		["speed_powder", "speed"],
		["magic_powder", "magic"],
	]
	for spec: Array in buff_specs:
		var item_id: String = spec[0]
		var expected_stat: String = spec[1]
		var inv := {item_id: 2}
		var res := BattleConsumableContract.use_item(item_id, catalog, inv, {"in_battle": true, "target_alive": true})
		_check(res["ok"], item_id + "を使用できる")
		_check(int(inv[item_id]) == 2, item_id + "使用後も元の所持品辞書は変更されない")
		_check(int(res["inventory"].get(item_id, 0)) == 1, item_id + "が1個消費される")
		_check(int(res["consumed"]) == 1, item_id + "のconsumedは1")
		var effect: Dictionary = res["effect"]
		_check(str(effect.get("category", "")) == "stat_buff", item_id + "はstat_buff")
		_check(str(effect.get("stat", "")) == expected_stat, item_id + "のstatが一致する")
		_check(is_equal_approx(float(effect.get("multiplier", 0.0)), 1.2), item_id + "の倍率は1.2")
		_check(int(effect.get("remaining_turns", 0)) == 3, item_id + "の持続は3ターン")

	var smoke_inv := {"smoke_bomb": 1}
	var smoke_res := BattleConsumableContract.use_item(
		"smoke_bomb", catalog, smoke_inv, {"in_battle": true, "is_boss_battle": false}
	)
	_check(smoke_res["ok"], "通常戦闘でsmoke_bombを使用できる")
	_check(not smoke_res["inventory"].has("smoke_bomb"), "0個になったsmoke_bombはキー削除される")
	_check(str(smoke_res["effect"].get("category", "")) == "escape_assist", "smoke_bombはescape_assist")
	_check(is_equal_approx(float(smoke_res["effect"].get("escape_bonus", 0.0)), 0.5), "smoke_bombの逃走補正は0.5")
	_check(bool(smoke_res["effect"].get("boss_blocked", false)), "smoke_bombはボス戦不可フラグを持つ")

	var scent_inv := {"scent_bomb": 2}
	var scent_field := BattleConsumableContract.use_item("scent_bomb", catalog, scent_inv, {"in_battle": false})
	_check(scent_field["ok"], "フィールドでscent_bombを使用できる")
	_check(int(scent_field["inventory"].get("scent_bomb", 0)) == 1, "scent_bombが1個消費される")
	_check(is_equal_approx(float(scent_field["effect"].get("multiplier", 0.0)), 1.5), "scent_bombの遭遇倍率は1.5")
	_check(int(scent_field["effect"].get("remaining_turns", 0)) == 10, "scent_bombの持続は10")
	var scent_battle := BattleConsumableContract.use_item("scent_bomb", catalog, scent_field["inventory"], {"in_battle": true})
	_check(scent_battle["ok"], "戦闘中でもscent_bombを使用できる")

	var disrupt_inv := {"disrupt_powder": 1}
	var disrupt_res := BattleConsumableContract.use_item(
		"disrupt_powder", catalog, disrupt_inv, {"in_battle": true, "target_alive": true}
	)
	_check(disrupt_res["ok"], "敵単体にdisrupt_powderを使用できる")
	_check(not disrupt_res["inventory"].has("disrupt_powder"), "0個になったdisrupt_powderはキー削除される")
	_check(str(disrupt_res["effect"].get("category", "")) == "stat_debuff", "disrupt_powderはstat_debuff")
	_check(is_equal_approx(float(disrupt_res["effect"].get("multiplier", 0.0)), 0.85), "disrupt_powderの倍率は0.85")
	_check(int(disrupt_res["effect"].get("remaining_turns", 0)) == 3, "disrupt_powderの持続は3ターン")


# {
#   責務: [_check_stack_rules: 同種効果の重ね掛け規則が仕様通り動作することを検査します]
#   処理: [
#     1: max_multiplier_and_extendで高倍率と長い持続が維持されることを確認します
#     2: min_multiplier_and_extendで低倍率と長い持続が維持されることを確認します
#     3: refreshで新規値へ上書きされることを確認します
#   ]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_stack_rules(catalog: Dictionary) -> void:
	var strong_existing := {"category": "stat_buff", "stat": "attack", "multiplier": 1.35, "remaining_turns": 1}
	var stacked_buff := BattleConsumableContract.apply_stack_rule(strong_existing, catalog["power_powder"])
	_check(is_equal_approx(float(stacked_buff["multiplier"]), 1.35), "バフ重ね掛けは最大倍率を維持する")
	_check(int(stacked_buff["remaining_turns"]) == 3, "バフ重ね掛けは長い持続を採用する")

	var weak_existing := {"category": "stat_buff", "stat": "attack", "multiplier": 1.1, "remaining_turns": 5}
	var stacked_buff2 := BattleConsumableContract.apply_stack_rule(weak_existing, catalog["power_powder"])
	_check(is_equal_approx(float(stacked_buff2["multiplier"]), 1.2), "弱い既存バフは新規倍率で上書きされる")
	_check(int(stacked_buff2["remaining_turns"]) == 5, "より長い既存持続は維持される")

	var deep_debuff := {"category": "stat_debuff", "stat": "defense", "multiplier": 0.75, "remaining_turns": 1}
	var stacked_debuff := BattleConsumableContract.apply_stack_rule(deep_debuff, catalog["disrupt_powder"])
	_check(is_equal_approx(float(stacked_debuff["multiplier"]), 0.75), "デバフ重ね掛けは最小倍率を維持する")
	_check(int(stacked_debuff["remaining_turns"]) == 3, "デバフ重ね掛けは長い持続を採用する")

	var refresh_item: Dictionary = catalog["power_powder"].duplicate(true)
	refresh_item["stack_rule"] = "refresh"
	var refreshed := BattleConsumableContract.apply_stack_rule(strong_existing, refresh_item)
	_check(
		is_equal_approx(float(refreshed["multiplier"]), 1.2) and int(refreshed["remaining_turns"]) == 3, "refresh規則は新規値で更新する"
	)


# {
#   責務: [_check_rejections: 不正ID・所持不足・ボス戦smoke_bomb・戦闘外・戦闘不能対象が拒否されることを検査します]
#   処理: [1: 各拒否条件を呼び出してok=falseとerrorコードを確認します]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_rejections(catalog: Dictionary) -> void:
	var empty_id := BattleConsumableContract.use_item("", catalog, {"power_powder": 1})
	_check(not empty_id["ok"] and empty_id["error"] == "invalid_item_id", "空IDは拒否される")

	var bad_type := BattleConsumableContract.use_item(123, catalog, {"power_powder": 1})
	_check(not bad_type["ok"] and bad_type["error"] == "invalid_item_id", "非文字列IDは拒否される")

	var unknown := BattleConsumableContract.use_item("unknown_powder", catalog, {"unknown_powder": 1})
	_check(not unknown["ok"] and unknown["error"] == "unknown_item", "未登録IDは拒否される")

	var short := BattleConsumableContract.use_item("power_powder", catalog, {})
	_check(not short["ok"] and short["error"] == "insufficient_item", "所持不足は拒否される")

	var boss_smoke := BattleConsumableContract.use_item(
		"smoke_bomb", catalog, {"smoke_bomb": 1}, {"in_battle": true, "is_boss_battle": true}
	)
	_check(not boss_smoke["ok"] and boss_smoke["error"] == "boss_escape_blocked", "ボス戦でのsmoke_bombは拒否される")

	var outside_buff := BattleConsumableContract.use_item("power_powder", catalog, {"power_powder": 1}, {"in_battle": false})
	_check(not outside_buff["ok"] and outside_buff["error"] == "battle_only", "戦闘外の戦闘専用品は拒否される")

	var dead_ally := BattleConsumableContract.use_item(
		"guard_powder", catalog, {"guard_powder": 1}, {"in_battle": true, "target_alive": false}
	)
	_check(not dead_ally["ok"] and dead_ally["error"] == "target_defeated", "戦闘不能の味方対象は拒否される")

	var dead_enemy := BattleConsumableContract.use_item(
		"disrupt_powder", catalog, {"disrupt_powder": 1}, {"in_battle": true, "target_alive": false}
	)
	_check(not dead_enemy["ok"] and dead_enemy["error"] == "target_defeated", "戦闘不能の敵対象は拒否される")


# {
#   責務: [_check_no_arbitrary_cap: 所持数に勝手な上限がないことを検査します]
#   処理: [1: 9999個所持状態で使用し9998個へ正しく減算されることを確認します]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_no_arbitrary_cap(catalog: Dictionary) -> void:
	var res := BattleConsumableContract.use_item("power_powder", catalog, {"power_powder": 9999}, {"in_battle": true})
	_check(res["ok"] and int(res["inventory"].get("power_powder", 0)) == 9998, "所持数9999でも制限なく使用できる")


# {
#   責務: [_check_dynamic_catalog_validation: 不正な行を警告で除外し妥当な追加定義を受け入れることを検査します]
#   処理: [1: 正常1件と不正1件を含む文書をparse_catalogへ渡します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_dynamic_catalog_validation() -> void:
	var doc := {
		"schema_version": 1,
		"items":
		{
			"focus_powder":
			{
				"name": "しゅうちゅうの粉",
				"category": "stat_buff",
				"usage_scope": "battle_only",
				"target": "ally_single",
				"stat": "magic",
				"multiplier": 1.15,
				"duration": 2,
				"stack_rule": "max_multiplier_and_extend",
			},
			"broken_buff":
			{
				"category": "stat_buff",
				"stat": "attack",
				"multiplier": 0.5,
				"duration": 2,
			},
		},
	}
	var parsed := BattleConsumableContract.parse_catalog(doc)
	_check(parsed["ok"] and parsed["warnings"].size() == 1, "不正行だけ警告される")
	_check(parsed["items"].has("focus_powder") and not parsed["items"].has("broken_buff"), "妥当な追加定義のみ残る")


# {
#   責務: [_check_inventory_save_roundtrip: 使用後の所持品辞書がJSON保存・再読込およびInventoryContract検証で壊れないことを検査します]
#   処理: [
#     1: 複数消耗品を使用した後の所持品辞書をitems.json形式で書き出します
#     2: 再読込しInventoryContract.validateを通して個数整合性を確認します
#   ]
#   引数: [
#     catalog: 正規化済み消耗品辞書（Dictionary）
#     save_root: 検査専用保存ルート（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_inventory_save_roundtrip(catalog: Dictionary, save_root: String) -> void:
	var inv := {"power_powder": 3, "smoke_bomb": 1, "scent_bomb": 2, "disrupt_powder": 2}
	var s1 := BattleConsumableContract.use_item("power_powder", catalog, inv, {"in_battle": true})
	var s2 := BattleConsumableContract.use_item(
		"smoke_bomb", catalog, s1["inventory"], {"in_battle": true, "is_boss_battle": false}
	)
	var s3 := BattleConsumableContract.use_item("scent_bomb", catalog, s2["inventory"], {"in_battle": false})
	var s4 := BattleConsumableContract.use_item("disrupt_powder", catalog, s3["inventory"], {"in_battle": true})
	_check(s1["ok"] and s2["ok"] and s3["ok"] and s4["ok"], "連続使用が成功する")

	var doc := {"schema_version": 1, "items": s4["inventory"], "gold": 120}
	DirAccess.make_dir_recursive_absolute(save_root)
	var path := save_root.path_join("items.json")
	var writer := FileAccess.open(path, FileAccess.WRITE)
	_check(writer != null, "検査用items.jsonを書ける")
	if writer == null:
		return
	writer.store_string(JSON.stringify(doc))
	writer.close()

	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	_check(parsed is Dictionary, "保存したJSONを再読込できる")
	if not parsed is Dictionary:
		return
	var validated := InventoryContract.validate(parsed)
	_check(validated["ok"], "使用後の所持品文書がInventoryContract検証を通る: " + str(validated))
	if validated["ok"]:
		var items: Dictionary = validated["document"]["items"]
		_check(int(items.get("power_powder", 0)) == 2, "再読込後もpower_powder数が一致する")
		_check(not items.has("smoke_bomb"), "消費済みsmoke_bombが復活しない")
		_check(int(items.get("scent_bomb", 0)) == 1, "再読込後もscent_bomb数が一致する")
		_check(int(items.get("disrupt_powder", 0)) == 1, "再読込後もdisrupt_powder数が一致する")
		_check(int(validated["document"]["gold"]) == 120, "所持金が壊れない")
