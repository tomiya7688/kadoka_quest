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
	# 初期化の中で直接検査すると、SceneTreeの起動が終わる前に終了してしまうため、遅延実行にする。
	_run.call_deferred()


# {
#   責務: [_run: 各戦闘用消耗品検査を実行し、結果をBase64のJSONで出力します]
#   処理: [
#     1: 実ファイルのbattle_consumables.jsonを読み込んで全7種を検査します
#     2: 正常系・重ね掛け規則（統合と別stat・別分類の分離を含む）・使用不能拒否・動的拡張・上限なし・セーブ/ロード整合性を検査します
#     3: schema_versionの版、有限でない数値と許されない組合せの拒否、拒否時に所持数が減らないことを検査します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	# 引数が欠けると保存先が決まらず、実セーブを触るおそれがあるため、検査を始めずに失敗で終了する。
	if user_args.size() != 2:
		push_error("コンテンツのルートと検査専用保存ディレクトリを渡してください")
		quit(1)
		return
	var catalog := _check_real_catalog(user_args[0])
	# 実ファイルが読めない時は後続の検査が空の辞書に依存するため、その組を飛ばす。失敗は_check_real_catalogで記録済み。
	if not catalog.is_empty():
		_check_all_seven_normal_cases(catalog)
		_check_stack_rules(catalog)
		_check_stack_stat_separation(catalog)
		_check_rejections(catalog)
		_check_no_arbitrary_cap(catalog)
		_check_inventory_save_roundtrip(catalog, user_args[1])
	# 以下は実ファイルに依存しない合成定義の検査。実ファイルの読込失敗とは独立に必ず実行する。
	_check_schema_version()
	_check_dynamic_catalog_validation()
	_check_invalid_numeric_values()
	_check_stack_combinations()
	_check_rejected_items_keep_stock()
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
	# 1件でも失敗を残すと最後に終了コードが1になる。途中で止めず全件を集めて報告するため、ここでは記録だけにする。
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
	# 実データに警告が出る時は、契約と実データのどちらかが壊れているため、警告の有無まで確かめる。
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
	# 7種のIDは他の検査が直接参照するため、1つでも欠けると後続が誤って失敗するので、先に欠落を明示する。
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
		# 元の所持品を書き換えないことを確かめる。呼び出し側の所持品が変わると、拒否時の在庫保証も崩れるため。
		_check(int(inv[item_id]) == 2, item_id + "使用後も元の所持品辞書は変更されない")
		_check(int(res["inventory"].get(item_id, 0)) == 1, item_id + "が1個消費される")
		_check(int(res["consumed"]) == 1, item_id + "のconsumedは1")
		var effect: Dictionary = res["effect"]
		_check(str(effect.get("category", "")) == "stat_buff", item_id + "はstat_buff")
		_check(str(effect.get("stat", "")) == expected_stat, item_id + "のstatが一致する")
		_check(is_equal_approx(float(effect.get("multiplier", 0.0)), 1.2), item_id + "の倍率は1.2")
		_check(int(effect.get("remaining_turns", 0)) == 3, item_id + "の持続は3ターン")

	# 逃走補助は戦闘中のみ使え、効果は即時の補正値として返ることを確かめる。
	var smoke_inv := {"smoke_bomb": 1}
	var smoke_res := BattleConsumableContract.use_item(
		"smoke_bomb", catalog, smoke_inv, {"in_battle": true, "is_boss_battle": false}
	)
	_check(smoke_res["ok"], "通常戦闘でsmoke_bombを使用できる")
	_check(not smoke_res["inventory"].has("smoke_bomb"), "0個になったsmoke_bombはキー削除される")
	_check(str(smoke_res["effect"].get("category", "")) == "escape_assist", "smoke_bombはescape_assist")
	_check(is_equal_approx(float(smoke_res["effect"].get("escape_bonus", 0.0)), 0.5), "smoke_bombの逃走補正は0.5")
	_check(bool(smoke_res["effect"].get("boss_blocked", false)), "smoke_bombはボス戦不可フラグを持つ")

	# 遭遇補助はフィールドでも戦闘中でも使える設定のため、両方の場面で消費されることを確かめる。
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
	# 強い既存バフに弱い新規を重ねても倍率が下がらないことを確かめる。再使用で効果を失わせないため。
	var strong_existing := {"category": "stat_buff", "stat": "attack", "multiplier": 1.35, "remaining_turns": 1}
	var stacked_buff := BattleConsumableContract.apply_stack_rule(strong_existing, catalog["power_powder"])
	_check(is_equal_approx(float(stacked_buff["multiplier"]), 1.35), "バフ重ね掛けは最大倍率を維持する")
	_check(int(stacked_buff["remaining_turns"]) == 3, "バフ重ね掛けは長い持続を採用する")

	# 弱い既存バフは新規の倍率で置き換わるが、既存の長い持続は縮めないことを確かめる。
	var weak_existing := {"category": "stat_buff", "stat": "attack", "multiplier": 1.1, "remaining_turns": 5}
	var stacked_buff2 := BattleConsumableContract.apply_stack_rule(weak_existing, catalog["power_powder"])
	_check(is_equal_approx(float(stacked_buff2["multiplier"]), 1.2), "弱い既存バフは新規倍率で上書きされる")
	_check(int(stacked_buff2["remaining_turns"]) == 5, "より長い既存持続は維持される")

	# 弱体化は倍率を下げる向きに統合する。深い既存の弱体化が浅い新規で戻らないことを確かめる。
	var deep_debuff := {"category": "stat_debuff", "stat": "defense", "multiplier": 0.75, "remaining_turns": 1}
	var stacked_debuff := BattleConsumableContract.apply_stack_rule(deep_debuff, catalog["disrupt_powder"])
	_check(is_equal_approx(float(stacked_debuff["multiplier"]), 0.75), "デバフ重ね掛けは最小倍率を維持する")
	_check(int(stacked_debuff["remaining_turns"]) == 3, "デバフ重ね掛けは長い持続を採用する")

	# refreshは既存値を捨てて新規の値を採る。持続の長さに関係なく上書きされることを確かめる。
	var refresh_item: Dictionary = catalog["power_powder"].duplicate(true)
	refresh_item["stack_rule"] = "refresh"
	var refreshed := BattleConsumableContract.apply_stack_rule(strong_existing, refresh_item)
	_check(
		is_equal_approx(float(refreshed["multiplier"]), 1.2) and int(refreshed["remaining_turns"]) == 3, "refresh規則は新規値で更新する"
	)


# {
#   責務: [_check_stack_stat_separation: 分類またはstatが違う既存効果とは統合せず、消耗品自身の倍率と持続を返すことを検査します]
#   処理: [
#     1: 防御の強化に攻撃の強化を重ね、倍率と持続が既存値と混ざらないことを確かめます
#     2: 速さの弱体化に防御の弱体化を重ねる場合と、分類の違う強化に弱体化を重ねる場合を確かめます
#     3: 遭遇補助は分類が同じなら統合し、強い既存値と長い持続を残すことを確かめます
#   ]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_stack_stat_separation(catalog: Dictionary) -> void:
	# 別statの既存強化は倍率も持続も混ざらないことを確かめる。防御の1.4倍や5ターンを攻撃に持ち込むと誤った効果になるため。
	var defense_buff := {"category": "stat_buff", "stat": "defense", "multiplier": 1.4, "remaining_turns": 5}
	var attack_res := BattleConsumableContract.apply_stack_rule(defense_buff, catalog["power_powder"])
	_check(
		is_equal_approx(float(attack_res["multiplier"]), 1.2) and int(attack_res["remaining_turns"]) == 3,
		"別statの強化は統合されず自分の倍率と持続になる"
	)
	_check(str(attack_res.get("stat", "")) == "attack", "別statの強化の結果はstatが新規の能力になる")

	# 別statの既存弱体化も、最小倍率と長い持続を持ち込まないことを確かめる。速さの0.6倍を防御の弱体化へ混ぜないため。
	var debuff_item: Dictionary = catalog["disrupt_powder"]
	var speed_debuff := {"category": "stat_debuff", "stat": "speed", "multiplier": 0.6, "remaining_turns": 8}
	var debuff_res := BattleConsumableContract.apply_stack_rule(speed_debuff, debuff_item)
	_check(
		(
			is_equal_approx(float(debuff_res["multiplier"]), float(debuff_item["multiplier"]))
			and int(debuff_res["remaining_turns"]) == int(debuff_item["duration"])
		),
		"別statの弱体化は統合されず自分の倍率と持続になる"
	)

	# 分類が違えばstatが同じでも統合しないことを確かめる。強化の防御と弱体化の防御を混ぜると向きが逆になるため。
	var mixed_category := {"category": "stat_buff", "stat": "defense", "multiplier": 1.4, "remaining_turns": 5}
	var mixed_res := BattleConsumableContract.apply_stack_rule(mixed_category, debuff_item)
	_check(
		(
			str(mixed_res["category"]) == "stat_debuff"
			and is_equal_approx(float(mixed_res["multiplier"]), float(debuff_item["multiplier"]))
		),
		"分類の違う既存効果とは統合されない"
	)

	# 遭遇補助はstatを持たないため、分類が同じなら従来どおり統合されることを確かめる。statの比較で外れると遭遇補助が統合されなくなるため。
	var strong_assist := {"category": "encounter_assist", "multiplier": 2.0, "remaining_turns": 20}
	var strong_res := BattleConsumableContract.apply_stack_rule(strong_assist, catalog["scent_bomb"])
	_check(
		is_equal_approx(float(strong_res["multiplier"]), 2.0) and int(strong_res["remaining_turns"]) == 20,
		"遭遇補助の重ね掛けは強い倍率と長い持続を残す"
	)
	var weak_assist := {"category": "encounter_assist", "multiplier": 1.2, "remaining_turns": 2}
	var weak_res := BattleConsumableContract.apply_stack_rule(weak_assist, catalog["scent_bomb"])
	_check(
		is_equal_approx(float(weak_res["multiplier"]), 1.5) and int(weak_res["remaining_turns"]) == 10,
		"遭遇補助の弱い既存効果は新規の倍率と持続で統合される"
	)


# {
#   責務: [_check_schema_version: カタログの schema_version が1（整数または1.0）だけを受け入れ、それ以外は文書全体を拒否することを検査します]
#   処理: [
#     1: 欠落・2・false・文字列"1"・NANの文書を渡し、ok=false・items空・項目名入りの警告1件を確かめます
#     2: 整数の1とJSON由来の1.0の文書を渡し、受理されることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_schema_version() -> void:
	var entry: Dictionary = _base_entries()["buff"]
	var items := {"ok_item": entry}
	# 正しい行が入っていても、版が合わなければ行を読まずに全体を失敗にすることを確かめる。版の違う文書の項目は意味が変わりうるため。
	var rejected_docs := [
		["欠落", {"items": items}],
		["2", {"schema_version": 2, "items": items}],
		["false", {"schema_version": false, "items": items}],
		["文字列1", {"schema_version": "1", "items": items}],
		["NAN", {"schema_version": NAN, "items": items}],
	]
	for spec: Array in rejected_docs:
		var parsed := BattleConsumableContract.parse_catalog(spec[1])
		_check(
			(
				not parsed["ok"]
				and parsed["items"].is_empty()
				and parsed["warnings"].size() == 1
				and str(parsed["warnings"][0]).contains("schema_version")
			),
			"schema_versionが不正なら文書全体を拒否する: " + spec[0]
		)
	# 整数の1とJSONで読まれる1.0は、同じ版として受け入れることを確かめる。
	for good_version: Variant in [1, 1.0]:
		var parsed := BattleConsumableContract.parse_catalog({"schema_version": good_version, "items": items})
		_check(
			parsed["ok"] and parsed["items"].has("ok_item") and parsed["warnings"].is_empty(),
			"schema_version=" + str(good_version) + "は受け入れる"
		)


# {
#   責務: [_check_rejections: 不正ID・所持不足・ボス戦smoke_bomb・戦闘外・戦闘不能対象が拒否されることを検査します]
#   処理: [1: 各拒否条件を呼び出してok=falseとerrorコードを確認します]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_rejections(catalog: Dictionary) -> void:
	# 空文字と非文字列は、辞書の検索で別の消耗品に当たらないよう、検索前に弾かれることを確かめる。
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
	# 契約側で所持数の上限を置いていないことを、大きな所持数で確かめる。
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
	# 不正行は1件の警告だけで除外され、妥当な行が残ることを確かめる。全体を失敗させると実データの追加が難しくなるため。
	_check(parsed["ok"] and parsed["warnings"].size() == 1, "不正行だけ警告される")
	_check(parsed["items"].has("focus_powder") and not parsed["items"].has("broken_buff"), "妥当な追加定義のみ残る")


# {
#   責務: [_entry_with: 妥当な消耗品定義を複製し、1項目だけ指定値へ置き換えた検査用定義を作ります]
#   処理: [
#     1: 基準定義を深く複製して元の辞書を変えないようにします
#     2: 指定キーの値だけを置き換えて返します
#   ]
#   引数: [
#     base: 基準となる妥当な消耗品定義（Dictionary）
#     key: 置き換える項目名（String）
#     value: 新しい値（Variant）
#   ]
#   戻り値: [result: 置き換え後の新しい定義（Dictionary）]
# }
func _entry_with(base: Dictionary, key: String, value: Variant) -> Dictionary:
	# JSONではNANと無限大を書けないため、検査では辞書へ直接入れて契約へ渡す。
	var entry := base.duplicate(true)
	entry[key] = value
	return entry


# {
#   責務: [_document_with: 1件だけ持つ消耗品カタログ文書を作ります]
#   処理: [1: schema_versionとitems辞書に指定IDの定義を入れて返します]
#   引数: [
#     item_id: 消耗品ID（String）
#     entry: 消耗品定義（Dictionary）
#   ]
#   戻り値: [result: カタログ文書（Dictionary）]
# }
func _document_with(item_id: String, entry: Dictionary) -> Dictionary:
	return {"schema_version": 1, "items": {item_id: entry}}


# {
#   責務: [_base_entries: 分類ごとの妥当な基準定義を1組返します]
#   処理: [1: 強化・弱体化・逃走補助・遭遇補助の基準定義を作り、分類名をキーにした辞書で返します]
#   引数: []
#   戻り値: [result: 基準定義の辞書（キーはbuff/debuff/escape/encounter）（Dictionary）]
# }
func _base_entries() -> Dictionary:
	# 数値検査と組合せ検査が同じ基準を使うことで、片方だけ条件がずれるのを防ぐ。
	return {
		"buff":
		{
			"name": "検査用の粉",
			"category": "stat_buff",
			"usage_scope": "battle_only",
			"target": "ally_single",
			"stat": "attack",
			"multiplier": 1.2,
			"duration": 3,
			"stack_rule": "max_multiplier_and_extend",
		},
		"debuff":
		{
			"name": "検査用の粉",
			"category": "stat_debuff",
			"usage_scope": "battle_only",
			"target": "enemy_single",
			"stat": "defense",
			"multiplier": 0.85,
			"duration": 3,
			"stack_rule": "min_multiplier_and_extend",
		},
		"escape":
		{
			"name": "検査用の煙",
			"category": "escape_assist",
			"usage_scope": "battle_only",
			"target": "party",
			"escape_bonus": 0.5,
			"duration": 0,
			"stack_rule": "instant",
			"boss_blocked": true,
		},
		"encounter":
		{
			"name": "検査用の香り",
			"category": "encounter_assist",
			"usage_scope": "field_or_battle",
			"target": "party",
			"encounter_rate_multiplier": 1.5,
			"duration": 10,
			"stack_rule": "max_multiplier_and_extend",
		},
	}


# {
#   責務: [_check_invalid_numeric_values: 効果値の小数にNAN・無限大・負の無限大が入った定義を拒否することを検査します]
#   処理: [
#     1: 強化・弱体化・逃走補助・遭遇補助の各小数項目へNAN・INF・-INFを入れます
#     2: parse_catalogで定義が除外され、警告が1件残り、その警告が対象の項目名を含むことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_invalid_numeric_values() -> void:
	var bases := _base_entries()
	var buff_base: Dictionary = bases["buff"]
	var debuff_base: Dictionary = bases["debuff"]
	var escape_base: Dictionary = bases["escape"]
	var encounter_base: Dictionary = bases["encounter"]
	var cases := [
		[buff_base, "multiplier"],
		[debuff_base, "multiplier"],
		[escape_base, "escape_bonus"],
		[encounter_base, "encounter_rate_multiplier"],
	]
	var bad_values := [NAN, INF, -INF]
	for case_spec: Array in cases:
		var base: Dictionary = case_spec[0]
		var key: String = case_spec[1]
		for bad_value: Variant in bad_values:
			var parsed := BattleConsumableContract.parse_catalog(
				_document_with("bad_number", _entry_with(base, key, bad_value))
			)
			_check(not parsed["items"].has("bad_number"), "有限でない値は拒否される: " + key + "=" + str(bad_value))
			# 警告が対象の項目名を含むことまで確かめ、別の理由で落ちた時に通ってしまう誤りを防ぐ。
			_check(
				parsed["warnings"].size() == 1 and str(parsed["warnings"][0]).contains(key),
				"有限でない値の拒否は項目名つきの警告で理由を残す: " + key + "=" + str(bad_value)
			)


# {
#   責務: [_check_stack_combinations: 分類と重ね掛け規則の許される組合せだけを受け入れ、逆向きの組合せを拒否することを検査します]
#   処理: [
#     1: 許す組合せ（強化のmax・refresh、弱体化のmin・refresh、遭遇補助のmax・refresh）を受け入れることを確認します
#     2: 逃走補助の継続規則、即時効果の継続分類、逆向きの倍率規則を拒否することを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_stack_combinations() -> void:
	var bases := _base_entries()
	var buff_base: Dictionary = bases["buff"]
	var debuff_base: Dictionary = bases["debuff"]
	var escape_base: Dictionary = bases["escape"]
	var encounter_base: Dictionary = bases["encounter"]
	# 許す組合せは、今のデータと契約の表が一致する範囲だけ。refreshは継続効果として正しく扱えるため許す。
	var allowed := [
		["buff_max", buff_base, "max_multiplier_and_extend"],
		["buff_refresh", buff_base, "refresh"],
		["debuff_min", debuff_base, "min_multiplier_and_extend"],
		["debuff_refresh", debuff_base, "refresh"],
		["encounter_max", encounter_base, "max_multiplier_and_extend"],
		["encounter_refresh", encounter_base, "refresh"],
		["escape_instant", escape_base, "instant"],
	]
	for spec: Array in allowed:
		var parsed := BattleConsumableContract.parse_catalog(
			_document_with("ok_item", _entry_with(spec[1], "stack_rule", spec[2]))
		)
		_check(parsed["items"].has("ok_item") and parsed["warnings"].is_empty(), "許す組合せは受け入れられる: " + spec[0])
	# 拒否する組合せ。即時効果の規則を継続効果へ付けると効果が消えて成功するため、どちらの向きも拒否する。
	var rejected := [
		["buff_instant", buff_base, "instant"],
		["debuff_instant", debuff_base, "instant"],
		["encounter_instant", encounter_base, "instant"],
		["buff_min", buff_base, "min_multiplier_and_extend"],
		["debuff_max", debuff_base, "max_multiplier_and_extend"],
		["encounter_min", encounter_base, "min_multiplier_and_extend"],
		["escape_max", escape_base, "max_multiplier_and_extend"],
		["escape_refresh", escape_base, "refresh"],
	]
	for spec: Array in rejected:
		var parsed := BattleConsumableContract.parse_catalog(
			_document_with("bad_item", _entry_with(spec[1], "stack_rule", spec[2]))
		)
		_check(not parsed["items"].has("bad_item"), "許されない組合せは拒否される: " + spec[0])
		# 組合せの拒否は、stack_ruleの項目名を含む理由で返ることまで確かめる。
		_check(
			parsed["warnings"].size() == 1 and str(parsed["warnings"][0]).contains("stack_rule"),
			"許されない組合せは項目名つきの警告で理由を残す: " + spec[0]
		)


# {
#   責務: [_check_rejected_items_keep_stock: 拒否された定義を使っても所持数が減らないことを検査します]
#   処理: [
#     1: NANの倍率と許されない組合せの定義をそれぞれカタログへ通し、除外されたことを確かめます
#     2: 除外されたIDでuse_itemを呼び、拒否と所持数の不変・拒否応答に所持品を含まないことを確認します
#     3: 同じ定義の正しい版が1個消費されることを陽性対照として確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_rejected_items_keep_stock() -> void:
	var nan_entry := {
		"name": "検査用の粉",
		"category": "stat_buff",
		"usage_scope": "battle_only",
		"target": "ally_single",
		"stat": "attack",
		"multiplier": NAN,
		"duration": 3,
		"stack_rule": "max_multiplier_and_extend",
	}
	var combo_entry := nan_entry.duplicate(true)
	combo_entry["multiplier"] = 1.2
	combo_entry["stack_rule"] = "instant"
	var cases := [["nan_item", nan_entry], ["combo_item", combo_entry]]
	for spec: Array in cases:
		var item_id: String = spec[0]
		var parsed := BattleConsumableContract.parse_catalog(_document_with(item_id, spec[1]))
		# 除外された定義は使用時にunknown_itemとなり、呼び出し側の所持数へ触れないことを確かめる。
		var inv := {item_id: 2}
		var res := BattleConsumableContract.use_item(item_id, parsed["items"], inv, {"in_battle": true, "target_alive": true})
		_check(not res["ok"] and res["error"] == "unknown_item", "除外された定義は使用できない: " + item_id)
		_check(int(inv[item_id]) == 2, "拒否された使用で所持数が減らない: " + item_id)
		# 拒否の応答は効果と残り所持品を返さないことも確かめる。返すと呼び出し側が誤って反映するため。
		_check(not res.has("inventory") and not res.has("consumed"), "拒否の応答に所持品と消費数を含めない: " + item_id)

	# 陽性対照: 同じ定義でも値が正しければ1個消費されることを示す。これが無いと、減らない検査が常に通ってしまうため。
	var valid_entry := nan_entry.duplicate(true)
	valid_entry["multiplier"] = 1.2
	valid_entry["stack_rule"] = "max_multiplier_and_extend"
	var valid_parsed := BattleConsumableContract.parse_catalog(_document_with("valid_item", valid_entry))
	var valid_inv := {"valid_item": 2}
	var valid_res := BattleConsumableContract.use_item(
		"valid_item", valid_parsed["items"], valid_inv, {"in_battle": true, "target_alive": true}
	)
	_check(valid_res["ok"] and int(valid_res["inventory"].get("valid_item", 0)) == 1, "陽性対照: 正しい定義は1個消費して使える")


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

	# 保存は専用の検査用ルートにだけ書く。実セーブを触らず、書いたJSONを読み直して整合性を見るため。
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
