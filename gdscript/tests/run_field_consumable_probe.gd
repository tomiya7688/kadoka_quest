# {
#   責務: [run_field_consumable_probe: 探索・フィールド用消耗品6種のカタログ読込・正常使用・拒否条件・効果期限・セーブ/ロード整合性を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const Contract = preload("res://engine/field_consumable_contract.gd")
var failures: PackedStringArray = []
# 実ファイルを解析した生の文書。schema_versionや項目の不正を作る時の元にする
var raw_document: Dictionary = {}


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 各検査を実行し、結果をBase64のJSONで出力します]
#   処理: [
#     1: コンテンツルートからfield_consumables.jsonを読み込んで定義を検証します
#     2: 6種すべての正常系と所持数消費・効果終了を検査します
#     3: 使用不能条件と所持数上限なし・セーブ/ロード整合性を検査します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() != 1:
		push_error("コンテンツのルートを渡してください")
		quit(1)
		return
	var catalog := _check_catalog(user_args[0])
	_check_all_six_items(catalog)
	_check_rejections(catalog)
	_check_no_arbitrary_stack_cap(catalog)
	_check_save_load_consistency(catalog)
	_check_return_destinations(catalog)
	_check_corrupt_saved_effects()
	_check_steps_and_seconds(catalog)
	_check_catalog_validation()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_FIELD_CONSUMABLES_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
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
#   責務: [_check_catalog: 実ファイルのfield_consumables.jsonを読み込んで6種を検証します]
#   処理: [1: JSONを解析してparse_catalogの警告ゼロと必須6種の存在を確認します]
#   引数: [root: コンテンツルート（String）]
#   戻り値: [result: 正規化済み消耗品辞書（Dictionary）]
# }
func _check_catalog(root: String) -> Dictionary:
	var path := root.path_join(Contract.CATALOG_PATH)
	var text := FileAccess.get_file_as_string(path)
	_check(not text.is_empty(), "field_consumables.json が読み込める: " + path)
	var json := JSON.new()
	var err := json.parse(text)
	_check(err == OK, "field_consumables.json が正しいJSONである")
	if err != OK:
		return {}
	raw_document = json.data if json.data is Dictionary else {}
	var parsed := Contract.parse_catalog(json.data)
	_check(parsed["ok"] and parsed["warnings"].is_empty(), "カタログ解析に警告がない: " + str(parsed["warnings"]))
	var items: Dictionary = parsed["items"]
	for item_id: String in Contract.REQUIRED_ITEM_IDS:
		_check(items.has(item_id), "必須消耗品が含まれる: " + item_id)
	return items


# {
#   責務: [_check_all_six_items: 6種すべての正常系使用・効果・所持数消費・歩数経過を検証します]
#   処理: [1: 帰り石・明かり石・探しものベル・虫よけ草・呼び寄せ草・野営セットを順に実行確認します]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_all_six_items(catalog: Dictionary) -> void:
	var inv := {
		"return_stone": 2,
		"light_stone": 1,
		"finder_bell": 1,
		"repel_herb": 1,
		"lure_herb": 1,
		"camp_set": 1,
	}

	# 1. return_stone: 登録済み教会へ帰還・未登録時は安全拠点へ帰還
	var church_ctx := {"escape_blocked": false, "registered_church": {"map_id": "town_church", "x": 5, "y": 3}}
	var r_church := Contract.use_item("return_stone", catalog, inv, church_ctx)
	_check(r_church["ok"], "帰り石が登録済み教会へ使える")
	_check(r_church["consumed"] == 1 and int(r_church["inventory"].get("return_stone", 0)) == 1, "帰り石の所持数が1減る")
	_check(
		r_church["effect"]["destination_kind"] == "church" and r_church["effect"]["destination"]["map_id"] == "town_church",
		"帰還先が登録済み教会になる"
	)

	var hub_ctx := {"escape_blocked": false, "safe_hub": {"map_id": "base_hub", "x": 2, "y": 4}}
	var r_hub := Contract.use_item("return_stone", catalog, r_church["inventory"], hub_ctx)
	_check(r_hub["ok"] and not r_hub["inventory"].has("return_stone"), "最後の帰り石消費でキーが消える")
	_check(
		r_hub["effect"]["destination_kind"] == "safe_hub" and r_hub["effect"]["destination"]["map_id"] == "base_hub",
		"教会未登録時は安全拠点へ帰還する"
	)

	# 2. light_stone: 視界倍率上昇と歩数経過による失効
	var r_light := Contract.use_item("light_stone", catalog, inv, {})
	_check(r_light["ok"] and not r_light["inventory"].has("light_stone"), "明かり石が消費される")
	_check(Contract.get_vision_multiplier(r_light["active_effects"]) > 1.0, "明かり石で視界倍率が上がる")
	var light_after := Contract.advance_steps(r_light["active_effects"], 60)
	_check(is_equal_approx(Contract.get_vision_multiplier(light_after), 1.0), "歩数経過後に明かり石の効果が切れる")

	# 3. finder_bell: 最寄りの未取得対象を選び、取得済みは除外
	var bell_ctx := {
		"player_pos": {"x": 0.0, "y": 0.0},
		"targets":
		[
			{"id": "opened_chest", "type": "chest", "x": 1.0, "y": 0.0, "collected": true},
			{"id": "far_gather", "type": "gather_point", "x": 0.0, "y": 10.0, "collected": false},
			{"id": "near_chest", "type": "chest", "x": 3.0, "y": 0.0, "collected": false},
		],
	}
	var r_bell := Contract.use_item("finder_bell", catalog, inv, bell_ctx)
	_check(r_bell["ok"] and not r_bell["inventory"].has("finder_bell"), "探しものベルが消費される")
	_check(r_bell["effect"]["found"] == true and r_bell["effect"]["target"]["id"] == "near_chest", "最寄りの未取得宝箱を選ぶ")
	_check(
		r_bell["effect"]["target"]["direction"] == "東" and is_equal_approx(float(r_bell["effect"]["target"]["distance"]), 3.0),
		"方向と距離が正しく計算される"
	)

	# 4. repel_herb: 敵索敵・追跡を緩和
	var r_repel := Contract.use_item("repel_herb", catalog, inv, {})
	_check(r_repel["ok"] and not r_repel["inventory"].has("repel_herb"), "虫よけ草が消費される")
	var repel_mod := Contract.get_enemy_ai_modifiers(r_repel["active_effects"])
	_check(repel_mod["source"] == "repel" and float(repel_mod["chase_range_multiplier"]) < 1.0, "虫よけ草で追跡範囲が縮小する")

	# 5. lure_herb: repelを上書きし、敵を誘引（レア保証なし）
	var r_lure := Contract.use_item("lure_herb", catalog, inv, {}, [], r_repel["active_effects"])
	_check(r_lure["ok"] and not r_lure["inventory"].has("lure_herb"), "呼び寄せ草が消費される")
	var lure_mod := Contract.get_enemy_ai_modifiers(r_lure["active_effects"])
	_check(lure_mod["source"] == "lure" and float(lure_mod["chase_range_multiplier"]) > 1.0, "呼び寄せ草で追跡範囲が拡大し虫よけを上書きする")
	_check(r_lure["effect"]["guarantees_rare"] == false, "呼び寄せ草はレア敵を保証しない")

	# 6. camp_set: 安全地帯でパーティ全員HP/MP回復（戦闘不能は維持）
	var party := [
		{"id": "hero", "hp": 10, "max_hp": 100, "mp": 5, "max_mp": 40},
		{"id": "ally", "hp": 0, "max_hp": 80, "mp": 0, "max_mp": 20},
	]
	var r_camp := Contract.use_item("camp_set", catalog, inv, {"safe_zone": true}, party)
	_check(r_camp["ok"] and not r_camp["inventory"].has("camp_set"), "野営セットが消費される")
	_check(int(r_camp["party"][0]["hp"]) == 100 and int(r_camp["party"][0]["mp"]) == 40, "生存メンバーのHP/MPが全回復する")
	_check(int(r_camp["party"][1]["hp"]) == 0, "戦闘不能メンバーは蘇生率0なら維持される")


# {
#   責務: [_check_rejections: 使用不能条件が正しく拒否され所持数が減らないことを検証します]
#   処理: [1: 脱出禁止・非安全地帯・所持不足・戦闘中・不正IDを確認します]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_rejections(catalog: Dictionary) -> void:
	var inv := {"return_stone": 1, "camp_set": 1, "light_stone": 1}

	var r_blocked := Contract.use_item("return_stone", catalog, inv, {"escape_blocked": true})
	_check(not r_blocked["ok"] and r_blocked["error"] == "escape_blocked", "脱出禁止領域では帰り石が使えない")
	_check(int(r_blocked["inventory"].get("return_stone", 0)) == 1, "拒否時に帰り石を消費しない")

	var r_unsafe := Contract.use_item("camp_set", catalog, inv, {"safe_zone": false})
	_check(not r_unsafe["ok"] and r_unsafe["error"] == "not_safe_zone", "非安全地帯では野営セットが使えない")
	_check(int(r_unsafe["inventory"].get("camp_set", 0)) == 1, "拒否時に野営セットを消費しない")

	var r_missing := Contract.use_item("finder_bell", catalog, inv, {})
	_check(not r_missing["ok"] and r_missing["error"] == "insufficient_item", "所持不足は拒否される")

	var r_battle := Contract.use_item("light_stone", catalog, inv, {"in_battle": true})
	_check(not r_battle["ok"] and r_battle["error"] == "not_usable_in_battle", "戦闘中はフィールド専用消耗品を使えない")
	_check(int(r_battle["inventory"].get("light_stone", 0)) == 1, "戦闘中拒否時に消費しない")

	var r_unknown := Contract.use_item("no_such_item", catalog, inv, {})
	_check(not r_unknown["ok"] and r_unknown["error"] == "unknown_item", "不正IDは安全に拒否される")


# {
#   責務: [_check_no_arbitrary_stack_cap: 所持数に勝手な上限が設けられていないことを検証します]
#   処理: [1: 9999個所持した状態から1個消費し、9998個残ることを確認します]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_no_arbitrary_stack_cap(catalog: Dictionary) -> void:
	var inv := {"light_stone": 9999}
	var res := Contract.use_item("light_stone", catalog, inv, {})
	_check(res["ok"] and int(res["inventory"].get("light_stone", 0)) == 9998, "所持数に勝手な上限がない")


# {
#   責務: [_check_save_load_consistency: セーブ/ロードを跨いで所持数と有効効果が保たれることを検証します]
#   処理: [
#     1: 消耗品使用後のinventoryとactive_effectsをJSON文字列化して再パースします
#     2: 復元後も所持数・視界倍率・敵AI倍率が維持され、欠損データは空辞書へフォールバックすることを確認します
#   ]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_save_load_consistency(catalog: Dictionary) -> void:
	var inv := {"light_stone": 3, "repel_herb": 2}
	var step1 := Contract.use_item("light_stone", catalog, inv, {})
	var step2 := Contract.use_item("repel_herb", catalog, step1["inventory"], {}, [], step1["active_effects"])
	var payload := {
		"inventory": Contract.normalize_inventory(step2["inventory"]),
		Contract.ACTIVE_EFFECTS_KEY: Contract.serialize_effects(step2["active_effects"]),
	}
	var json_text := JSON.stringify(payload)
	var loaded: Variant = JSON.parse_string(json_text)
	_check(loaded is Dictionary, "セーブJSONを再パースできる")
	if not loaded is Dictionary:
		return
	var restored_inv := Contract.normalize_inventory(loaded.get("inventory"))
	var restored_effects := Contract.deserialize_effects(loaded.get(Contract.ACTIVE_EFFECTS_KEY))
	_check(int(restored_inv.get("light_stone", 0)) == 2 and int(restored_inv.get("repel_herb", 0)) == 1, "セーブ/ロード後も所持数が一致する")
	_check(Contract.get_vision_multiplier(restored_effects) > 1.0, "セーブ/ロード後も明かり効果が維持される")
	_check(Contract.get_enemy_ai_modifiers(restored_effects)["source"] == "repel", "セーブ/ロード後も虫よけ効果が維持される")
	_check(Contract.deserialize_effects(null).is_empty(), "旧セーブの欠損効果データは空辞書へ安全にフォールバックする")


# {
#   責務: [_check_return_destinations: 帰り石の行き先解決と拒否時に何も変わらないことを検証します]
#   処理: [
#     1: 教会が無効なら安全拠点へ帰還し、どちらも無効なら所持数と効果を変えずに拒否することを確認します
#     2: 脱出禁止の判定が帰還先の判定より先に行われることを確認します
#   ]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_return_destinations(catalog: Dictionary) -> void:
	# 拒否時に変わってはならない状態（所持数・効果・パーティ）
	var inv := {"return_stone": 1, "light_stone": 1}
	var effects := {"light": {"vision_multiplier": 2.0, "remaining_steps": 10, "remaining_seconds": 0.0}}
	var party := [{"id": "hero", "hp": 5, "max_hp": 10, "mp": 1, "max_mp": 4}]

	# 1. 行き先が両方無い: 架空の拠点は作らず拒否し、何も変えない
	var none := Contract.use_item("return_stone", catalog, inv, {}, party, effects)
	_check(not none["ok"] and none["error"] == "no_return_destination", "帰還先が無いと帰り石は no_return_destination で拒否される")
	_check(none["inventory"] == inv, "帰還先が無い拒否で所持数が変わらない")
	_check(none["active_effects"] == effects, "帰還先が無い拒否で有効効果が変わらない")
	_check(none["party"] == party and none["effect"].is_empty() and int(none["consumed"]) == 0, "帰還先が無い拒否でパーティと効果が変わらない")
	_check(not Contract.can_use("return_stone", catalog, inv, {})["ok"], "can_use も帰還先が無いと拒否する")

	# 2. 教会が無効で安全拠点が有効なら安全拠点へ帰る（架空のstarting_hubは使わない）
	var hub := {"map_id": "base_hub", "x": 2, "y": 4}
	var bad_churches: Array = [
		{"map_id": "", "x": 1, "y": 1},
		{"map_id": 3, "x": 1, "y": 1},
		{"map_id": "town", "x": NAN, "y": 1},
		{"map_id": "town", "x": "1", "y": 1},
		{"map_id": "town", "x": INF, "y": 0},
		{"map_id": "town", "y": 1},
		"not a dictionary",
	]
	for bad_church: Variant in bad_churches:
		var fallback := Contract.use_item("return_stone", catalog, inv, {"registered_church": bad_church, "safe_hub": hub})
		_check(
			(
				fallback["ok"]
				and fallback["effect"]["destination_kind"] == "safe_hub"
				and fallback["effect"]["destination"]["map_id"] == "base_hub"
			),
			"無効な教会 " + str(bad_church) + " は安全拠点へ回る"
		)
	var hub_float := Contract.use_item("return_stone", catalog, inv, {"safe_hub": hub})
	_check(is_equal_approx(float(hub_float["effect"]["destination"]["x"]), 2.0), "行き先の座標は小数で返る")

	# 3. 両方とも無効なら拒否する
	var bad_hubs: Array = [{"map_id": "", "x": 0, "y": 0}, {"map_id": "h", "x": INF, "y": 0}, {"map_id": "h", "x": 0}]
	for bad_hub: Variant in bad_hubs:
		var both := Contract.use_item("return_stone", catalog, inv, {"registered_church": "bad", "safe_hub": bad_hub})
		_check(not both["ok"] and both["error"] == "no_return_destination", "両方無効な行き先 " + str(bad_hub) + " は拒否される")
		_check(both["inventory"] == inv, "両方無効の拒否で所持数が変わらない")

	# 4. 脱出禁止の判定は帰還先の判定より先に行う
	var blocked := Contract.can_use("return_stone", catalog, inv, {"escape_blocked": true})
	_check(blocked["error"] == "escape_blocked", "帰還先が無くても脱出禁止が先に拒否される")


# {
#   責務: [_check_corrupt_saved_effects: 保存済み効果の型・有限性・範囲の不正が、その効果だけを取り除くことを検証します]
#   処理: [
#     1: 明かり・虫よけ・呼び寄せの各項目に不正値を入れ、その効果だけ消えることを確認します
#     2: 欠けた秒・レア保証の扱い、repelとlureの優先、生の辞書を読む時の安全性を確認します
#     3: 正規化後の効果がJSON往復後も同じになることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_corrupt_saved_effects() -> void:
	# 明かりの不正値（歩数・倍率・秒）は明かりだけを取り除く
	var bad_light_cases: Array = [
		["remaining_steps", "60"],
		["remaining_steps", NAN],
		["remaining_steps", INF],
		["remaining_steps", -3],
		["remaining_steps", 0],
		["remaining_steps", true],
		["remaining_steps", 60.5],
		["vision_multiplier", "2"],
		["vision_multiplier", 0.0],
		["vision_multiplier", -1.0],
		["vision_multiplier", NAN],
		["remaining_seconds", -1.0],
		["remaining_seconds", INF],
		["remaining_seconds", "abc"],
		["remaining_seconds", NAN],
		["remaining_seconds", true],
	]
	for case: Array in bad_light_cases:
		var raw := {"light": _light_with(case[0], case[1])}
		_check(Contract.deserialize_effects(raw).is_empty(), "不正な明かりを取り除く: %s=%s" % [case[0], str(case[1])])
	# 欠けた倍率は既定値で補わず取り除く
	_check(Contract.deserialize_effects({"light": _light_without("vision_multiplier")}).is_empty(), "倍率が欠けた明かりを取り除く")
	# 残り秒が欠けた明かりは時間制限なし（0.0）として残す。歩数の小数1.0は整数として読む
	var no_seconds := Contract.deserialize_effects({"light": _light_without("remaining_seconds")})
	_check(no_seconds.has("light") and float(no_seconds["light"]["remaining_seconds"]) == 0.0, "残り秒が欠けた明かりは0.0で残す")
	var float_steps := Contract.deserialize_effects({"light": _light_with("remaining_steps", 60.0)})
	_check(int(float_steps["light"]["remaining_steps"]) == 60, "整数値の小数の歩数は整数として残る")

	# 虫よけ・呼び寄せの不正値はその効果だけを取り除く
	var bad_enemy_cases: Array = [
		["chase_range_multiplier", 0.0],
		["chase_range_multiplier", -0.5],
		["chase_range_multiplier", "x"],
		["encounter_rate_multiplier", NAN],
		["encounter_rate_multiplier", INF],
		["remaining_steps", "5"],
		["remaining_steps", 0],
		["remaining_steps", -1],
		["remaining_steps", 2.5],
	]
	for case: Array in bad_enemy_cases:
		var repel_raw := {"repel": _enemy_with(case[0], case[1])}
		var lure_raw := {"lure": _enemy_with(case[0], case[1])}
		_check(Contract.deserialize_effects(repel_raw).is_empty(), "不正な虫よけを取り除く: %s=%s" % [case[0], str(case[1])])
		_check(Contract.deserialize_effects(lure_raw).is_empty(), "不正な呼び寄せを取り除く: %s=%s" % [case[0], str(case[1])])
	_check(Contract.deserialize_effects({"repel": _enemy_without("encounter_rate_multiplier")}).is_empty(), "倍率が欠けた虫よけを取り除く")
	var bad_rare_cases: Array = ["yes", 1, null]
	for value: Variant in bad_rare_cases:
		var lure_bad := Contract.deserialize_effects({"lure": _enemy_with("guarantees_rare", value)})
		_check(lure_bad.is_empty(), "guarantees_rareが真偽値でない呼び寄せを取り除く: " + str(value))
	var lure_default := Contract.deserialize_effects({"lure": _enemy_without("guarantees_rare")})
	_check(lure_default.has("lure") and lure_default["lure"]["guarantees_rare"] == false, "guarantees_rareが欠けた呼び寄せはfalseで残す")

	# repelとlureが両方有効なら、repelだけを残す。repelが無効ならlureを残す
	var both := Contract.deserialize_effects(
		{"repel": _enemy_with("remaining_steps", 9), "lure": _enemy_with("remaining_steps", 7)}
	)
	_check(both.has("repel") and not both.has("lure"), "repelとlureが両方あればrepelを残す")
	var repel_broken := Contract.deserialize_effects(
		{"repel": _enemy_with("remaining_steps", 0), "lure": _enemy_with("remaining_steps", 7)}
	)
	_check(not repel_broken.has("repel") and repel_broken.has("lure"), "repelが無効ならlureを残す")

	# 生の辞書・非辞書を読んでも実行時エラーにならず、壊れた値を返さない
	_check(Contract.deserialize_effects("x").is_empty() and Contract.deserialize_effects([]).is_empty(), "辞書以外の保存値は空辞書になる")
	var corrupt_raw := {"light": {"vision_multiplier": "x", "remaining_steps": NAN}, "repel": {"remaining_steps": "5"}}
	_check(is_equal_approx(Contract.get_vision_multiplier(corrupt_raw), 1.0), "壊れた明かりでは視界倍率が1.0になる")
	_check(Contract.get_enemy_ai_modifiers(corrupt_raw)["source"] == "none", "壊れた虫よけでは敵AI補正が無しになる")
	var infinite_raw := {"light": {"vision_multiplier": INF, "remaining_steps": 5}}
	_check(is_equal_approx(Contract.get_vision_multiplier(infinite_raw), 1.0), "無限大の視界倍率は無視される")
	var lure_mixed := {"repel": _enemy_with("remaining_steps", "5"), "lure": _enemy_with("remaining_steps", 4)}
	_check(Contract.get_enemy_ai_modifiers(lure_mixed)["source"] == "lure", "壊れた虫よけの時は有効な呼び寄せを使う")
	_check(Contract.advance_steps({"light": {"remaining_steps": "x"}}, 1).is_empty(), "壊れた効果の歩数経過は空辞書になる")

	# 正規化した効果はJSONへ保存して戻しても同じになる
	var saved_raw := {
		"light": {"vision_multiplier": 2, "remaining_steps": 60.0, "remaining_seconds": 90},
		"repel": _enemy_with("remaining_steps", 9),
	}
	var effects := Contract.deserialize_effects(saved_raw)
	var saved := JSON.stringify(Contract.serialize_effects(effects))
	var loaded: Variant = JSON.parse_string(saved)
	_check(loaded is Dictionary and Contract.deserialize_effects(loaded) == effects, "正規化した効果はJSON往復後も同じになる")


# {
#   責務: [_check_steps_and_seconds: 明かり石の歩数と秒のうち先に尽きた方で切れることを検証します]
#   処理: [
#     1: 秒だけ・歩数だけで切れる場合と、両方を順に進めた場合を確認します
#     2: 0.0の時間制限なし、無効な経過秒で何も変わらないこと、JSON往復後の一致を確認します
#   ]
#   引数: [catalog: 正規化済み消耗品辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_steps_and_seconds(catalog: Dictionary) -> void:
	# 明かり石は60歩・120秒
	var effects: Dictionary = Contract.use_item("light_stone", catalog, {"light_stone": 1}, {})["active_effects"]

	# 秒が先に尽きる（120秒経過で、歩数は残っていても切れる）
	var by_seconds := Contract.advance_seconds(effects, 120.0)
	_check(not by_seconds.has("light") and is_equal_approx(Contract.get_vision_multiplier(by_seconds), 1.0), "秒が先に尽きると明かりが切れる")

	# 歩数が先に尽きる（60歩で、秒は残っていても切れる）
	var by_steps := Contract.advance_steps(effects, 60)
	_check(not by_steps.has("light") and is_equal_approx(Contract.get_vision_multiplier(by_steps), 1.0), "歩数が先に尽きると明かりが切れる")

	# 両方を少しずつ進めても、残りが両方あれば効果は続く
	var partial := Contract.advance_seconds(Contract.advance_steps(effects, 30), 60.0)
	_check(
		(
			partial.has("light")
			and int(partial["light"]["remaining_steps"]) == 30
			and is_equal_approx(float(partial["light"]["remaining_seconds"]), 60.0)
		),
		"歩数と秒が両方残る間は明かりが続く"
	)

	# 秒は累計で減り、累計が尽きた時に切れる
	var split := Contract.advance_seconds(Contract.advance_seconds(effects, 50.0), 70.0)
	_check(not split.has("light"), "秒の減算が累計で尽きると明かりが切れる")

	# 残り秒0.0は時間制限なしなので、秒では減らない
	var unlimited := effects.duplicate(true)
	unlimited["light"]["remaining_seconds"] = 0.0
	var unlimited_after := Contract.advance_seconds(unlimited, 9999.0)
	_check(unlimited_after.has("light") and float(unlimited_after["light"]["remaining_seconds"]) == 0.0, "残り秒0.0は時間制限なしで減らない")

	# 有限の正数でない経過秒では何も変えない
	for bad_seconds: Variant in [NAN, INF, -INF, 0.0, -5.0]:
		var unchanged := Contract.advance_seconds(effects, float(bad_seconds))
		_check(unchanged == effects, "無効な経過秒 " + str(bad_seconds) + " では明かりが変わらない")

	# 秒を減らした後の効果もJSON往復で同じになる
	var round_trip_text := JSON.stringify(Contract.serialize_effects(partial))
	_check(Contract.deserialize_effects(JSON.parse_string(round_trip_text)) == partial, "秒を減らした明かりもJSON往復後も同じになる")


# {
#   責務: [_check_catalog_validation: schema_versionと真偽値・回復率の検査が定義を正しく拒否または受理することを検証します]
#   処理: [
#     1: schema_versionが1・1.0以外なら文書全体を失敗にすることを確認します
#     2: 真偽値項目が真偽値でない定義、回復率が0.0〜1.0の外の定義を拒否し、境界値は受理することを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_catalog_validation() -> void:
	var base_light: Dictionary = raw_document.get("items", {}).get("light_stone", {}).duplicate(true)
	var base_camp: Dictionary = raw_document.get("items", {}).get("camp_set", {}).duplicate(true)
	_check(not base_light.is_empty() and not base_camp.is_empty(), "検査の元になる定義が実ファイルにある")

	# schema_versionは1か1.0だけ受理し、それ以外は1件も読まず全体を失敗にする
	var accepted_versions: Array = [1, 1.0]
	for version: Variant in accepted_versions:
		var ok_doc := Contract.parse_catalog({"schema_version": version, "items": {"light_stone": base_light}})
		_check(
			ok_doc["ok"] and (ok_doc["items"] as Dictionary).has("light_stone"), "schema_version=" + str(version) + " を受理する"
		)
	var rejected_versions: Array = [2, 0, "1", true, null, NAN, 1.5]
	for version: Variant in rejected_versions:
		var bad_doc := Contract.parse_catalog({"schema_version": version, "items": {"light_stone": base_light}})
		_check(
			(
				not bad_doc["ok"]
				and (bad_doc["items"] as Dictionary).is_empty()
				and not (bad_doc["warnings"] as Array).is_empty()
			),
			"schema_version=" + str(version) + " は文書全体を拒否する"
		)
	var missing_version := Contract.parse_catalog({"items": {"light_stone": base_light}})
	_check(not missing_version["ok"] and (missing_version["items"] as Dictionary).is_empty(), "schema_versionが無い文書は拒否する")

	# 真偽値項目が真偽値でなければ、その定義だけを拒否する
	var bad_bools: Array = [
		["field_only", "yes"],
		["consumes", 0],
		["escape_blocked_forbidden", "true"],
		["guarantees_rare", 1],
		["safe_zone_only", null]
	]
	for case: Array in bad_bools:
		var entry: Dictionary = base_light.duplicate(true)
		entry[case[0]] = case[1]
		var parsed := Contract.parse_catalog({"schema_version": 1, "items": {"light_stone": entry}})
		_check(
			not (parsed["items"] as Dictionary).has("light_stone") and not (parsed["warnings"] as Array).is_empty(),
			"真偽値の項目が不正な定義を拒否する: %s=%s" % [case[0], str(case[1])]
		)
	var false_flag: Dictionary = base_light.duplicate(true)
	false_flag["field_only"] = false
	_check(
		Contract.parse_catalog({"schema_version": 1, "items": {"light_stone": false_flag}})["items"].has("light_stone"),
		"真偽値のfalseは受理する"
	)

	# 回復率は0.0〜1.0の範囲に限り、範囲外・非数値は拒否する（境界は受理する）
	var bad_rates: Array = [
		["hp_rate", 1.5], ["mp_rate", -0.1], ["revive_rate", 1.01], ["hp_rate", "0.5"], ["revive_rate", NAN]
	]
	for case: Array in bad_rates:
		var entry: Dictionary = base_camp.duplicate(true)
		entry[case[0]] = case[1]
		var parsed := Contract.parse_catalog({"schema_version": 1, "items": {"camp_set": entry}})
		_check(not (parsed["items"] as Dictionary).has("camp_set"), "回復率が範囲外なら拒否する: %s=%s" % [case[0], str(case[1])])
	var edge_rates: Dictionary = base_camp.duplicate(true)
	edge_rates["hp_rate"] = 0.0
	edge_rates["revive_rate"] = 1.0
	_check(
		Contract.parse_catalog({"schema_version": 1, "items": {"camp_set": edge_rates}})["items"].has("camp_set"),
		"回復率の境界0.0と1.0は受理する"
	)


# {
#   責務: [_light_with: 明かり効果の辞書を作り、1項目だけ指定の値にします]
#   処理: [1: 正常な既定値の明かり効果を作り、指定の項目を上書きします]
#   引数: [
#     field: 上書きする項目名（String）
#     value: 入れる値（Variant）
#   ]
#   戻り値: [result: 明かり効果の辞書（Dictionary）]
# }
func _light_with(field: String, value: Variant) -> Dictionary:
	var light := {"vision_multiplier": 2.0, "remaining_steps": 60, "remaining_seconds": 120.0}
	light[field] = value
	return light


# {
#   責務: [_light_without: 明かり効果の辞書から1項目を欠けさせます]
#   処理: [1: 正常な既定値の明かり効果から指定の項目を取り除きます]
#   引数: [field: 取り除く項目名（String）]
#   戻り値: [result: 明かり効果の辞書（Dictionary）]
# }
func _light_without(field: String) -> Dictionary:
	var light := {"vision_multiplier": 2.0, "remaining_steps": 60, "remaining_seconds": 120.0}
	light.erase(field)
	return light


# {
#   責務: [_enemy_with: 虫よけ・呼び寄せの辞書を作り、1項目だけ指定の値にします]
#   処理: [1: 正常な既定値の効果を作り、指定の項目を上書きします]
#   引数: [
#     field: 上書きする項目名（String）
#     value: 入れる値（Variant）
#   ]
#   戻り値: [result: 敵AI効果の辞書（Dictionary）]
# }
func _enemy_with(field: String, value: Variant) -> Dictionary:
	var entry := {
		"chase_range_multiplier": 0.5, "encounter_rate_multiplier": 0.35, "remaining_steps": 50, "guarantees_rare": false
	}
	entry[field] = value
	return entry


# {
#   責務: [_enemy_without: 虫よけ・呼び寄せの辞書から1項目を欠けさせます]
#   処理: [1: 正常な既定値の効果から指定の項目を取り除きます]
#   引数: [field: 取り除く項目名（String）]
#   戻り値: [result: 敵AI効果の辞書（Dictionary）]
# }
func _enemy_without(field: String) -> Dictionary:
	var entry := {
		"chase_range_multiplier": 0.5, "encounter_rate_multiplier": 0.35, "remaining_steps": 50, "guarantees_rare": false
	}
	entry.erase(field)
	return entry
