# {
#   責務: [run_field_consumable_probe: 探索・フィールド用消耗品6種のカタログ読込・正常使用・拒否条件・効果期限・セーブ/ロード整合性を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const Contract = preload("res://engine/field_consumable_contract.gd")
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
