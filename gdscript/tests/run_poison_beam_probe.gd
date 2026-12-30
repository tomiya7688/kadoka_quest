# {
#   責務: [run_poison_beam_probe: 毒光線（poison_beam）の特技分類と耐性別のダメージ・毒付与判定を実Godotで検証します]
#   フィールド: [failures: 失敗理由の一覧]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const MagicContract = preload("res://engine/magic_skill_contract.gd")
const StatusMagicContract = preload("res://engine/status_magic_skill_contract.gd")
const StatusMagicAction = preload("res://engine/status_magic_skill_action.gd")
const Repository = preload("res://data/content_repository.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検証本体を初期化完了後へ予約します]
#   処理: [1: 遅延呼び出しで_runを実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 毒光線の分類・耐性別ダメージと毒付与・致死時非付与を検査して結果をJSONで出力します]
#   処理: [1: skills.jsonからpoison_beamを読み込み、各ケースを検証してBase64 JSONで出力します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var document: Dictionary = Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")).load_skills()["value"]
	_check_menu_and_contracts(document)
	_check_resistance_case(document, "weak", 40, 25, 0.625, 0.60, true)
	_check_resistance_case(document, "weak", 40, 25, 0.625, 0.63, false)
	_check_resistance_case(document, "normal", 40, 18, 0.50, 0.49, true)
	_check_resistance_case(document, "normal", 40, 18, 0.50, 0.51, false)
	_check_resistance_case(document, "strong", 40, 10, 0.25, 0.24, true)
	_check_resistance_case(document, "strong", 40, 10, 0.25, 0.26, false)
	_check_immune_and_absorb(document)
	_check_status_resistance_override(document)
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_menu_and_contracts: poison_beamがstatus_magic単独で分類されることを検証します]
#   処理: [1: battle_skill_menuとmagic_skill_contract/status_magic_skill_contractの受付結果を確認します]
#   引数: [document: skills.jsonの辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_menu_and_contracts(document: Dictionary) -> void:
	var entries := SkillMenu.usable(document, ["poison_beam"])
	_expect(entries.size() == 1, "poison_beam_menu_size")
	if entries.size() == 1:
		var entry: Dictionary = entries[0]
		_expect(entry["id"] == "poison_beam", "poison_beam_menu_id")
		_expect(entry["name"] == "毒光線", "poison_beam_menu_name")
		_expect(entry["route"] == "status_magic", "poison_beam_menu_route")
		_expect(entry["target"] == "enemy", "poison_beam_menu_target")
		_expect(int(entry["mp_cost"]) == 5, "poison_beam_menu_mp_cost")
	_expect(not MagicContract.prepare(document, "poison_beam")["ok"], "magic_contract_rejects_poison_beam")
	_expect(StatusMagicContract.prepare(document, "poison_beam")["ok"], "status_magic_contract_accepts_poison_beam")


# {
#   責務: [_check_resistance_case: 指定耐性・乱数でダメージと毒付与成否が期待通りか検証します]
#   処理: [1: 状態付きBattleSessionでpoison_beamを実行し、HP減少量・確率・付与結果を確認します]
#   引数: [
#     document: skills.json辞書（Dictionary）
#     level: 毒耐性段階（String）
#     magic: 術者の魔力（int）
#     expected_damage: 期待ダメージ（int）
#     expected_chance: 期待付与確率（float）
#     status_roll: 明示付与判定値（float）
#     expected_applied: 毒付与の期待成否（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_resistance_case(
	document: Dictionary,
	level: String,
	magic: int,
	expected_damage: int,
	expected_chance: float,
	status_roll: float,
	expected_applied: bool
) -> void:
	var setup := _make_session(document, magic, {"poison": level}, {})
	var session: RefCounted = setup["session"]
	var action: RefCounted = setup["action"]
	var label := "%s_roll_%.2f" % [level, status_roll]
	var started_round: Dictionary = session.begin_round([{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}])
	_expect(started_round["ok"], "round_started_" + label)
	var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	var res: Dictionary = action.resolve(
		{
			"ticket": ticket,
			"target": {"side": "enemies", "id": "e1"},
			"skill_id": "poison_beam",
			"variance": 1.0,
			"status_roll": status_roll
		}
	)
	_expect(res["ok"] and res["executed"], "executed_" + label)
	_expect(int(res["dealt"]) == expected_damage, "damage_%s_%s" % [label, str(res.get("dealt"))])
	_expect(int(res["spent_mp"]) == 5, "mp_" + label)
	var chance := float(res["numbers"]["status"]["apply_chance"])
	_expect(is_equal_approx(chance, expected_chance), "chance_%s_%.3f" % [label, chance])
	var applied: bool = bool(res["applied_status"].get("applied", false))
	_expect(applied == expected_applied, "applied_%s_%s" % [label, str(applied)])


# {
#   責務: [_check_immune_and_absorb: 無効と吸収でダメージ無効/HP回復となり毒が付与されないことを検証します]
#   処理: [1: immuneとabsorbそれぞれの対象にpoison_beamを実行し、HP変化と非付与を確認します]
#   引数: [document: skills.json辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_immune_and_absorb(document: Dictionary) -> void:
	var immune_setup := _make_session(document, 40, {"poison": "immune"}, {})
	var immune_round: Dictionary = immune_setup["session"].begin_round(
		[{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	)
	_expect(immune_round["ok"], "immune_round_started")
	var immune_ticket: Dictionary = immune_setup["session"].next_actor()["pending"]["ticket"]
	var immune_res: Dictionary = immune_setup["action"].resolve(
		{
			"ticket": immune_ticket,
			"target": {"side": "enemies", "id": "e1"},
			"skill_id": "poison_beam",
			"variance": 1.0,
			"status_roll": 0.0
		}
	)
	_expect(immune_res["ok"] and immune_res["executed"], "immune_executed")
	_expect(int(immune_res["dealt"]) == 0, "immune_dealt_zero")
	_expect(not bool(immune_res["numbers"]["status_eligible"]), "immune_not_eligible")
	_expect(immune_res["statuses"]["teams"]["enemies"]["e1"].is_empty(), "immune_no_poison")

	var absorb_setup := _make_session(document, 40, {"poison": "absorb"}, {})
	absorb_setup["session"].take_damage({"side": "enemies", "id": "e1"}, 30)
	var absorb_round: Dictionary = absorb_setup["session"].begin_round(
		[{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	)
	_expect(absorb_round["ok"], "absorb_round_started")
	var absorb_ticket: Dictionary = absorb_setup["session"].next_actor()["pending"]["ticket"]
	var absorb_res: Dictionary = absorb_setup["action"].resolve(
		{
			"ticket": absorb_ticket,
			"target": {"side": "enemies", "id": "e1"},
			"skill_id": "poison_beam",
			"variance": 1.0,
			"status_roll": 0.0
		}
	)
	_expect(absorb_res["ok"] and absorb_res["executed"], "absorb_executed")
	_expect(int(absorb_res["dealt"]) == -9, "absorb_healed_9")
	_expect(not bool(absorb_res["numbers"]["status_eligible"]), "absorb_not_eligible")
	_expect(absorb_res["statuses"]["teams"]["enemies"]["e1"].is_empty(), "absorb_no_poison")


# {
#   責務: [_check_status_resistance_override: 個別status_resistancesが属性耐性より優先されることを検証します]
#   処理: [1: resistances=weak・status_resistances=strongの対象でダメージ1.5倍と確率0.25を確認します]
#   引数: [document: skills.json辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_status_resistance_override(document: Dictionary) -> void:
	var setup := _make_session(document, 40, {"poison": "weak"}, {"poison": "strong"})
	var override_round: Dictionary = setup["session"].begin_round(
		[{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	)
	_expect(override_round["ok"], "override_round_started")
	var ticket: Dictionary = setup["session"].next_actor()["pending"]["ticket"]
	var res: Dictionary = setup["action"].resolve(
		{
			"ticket": ticket,
			"target": {"side": "enemies", "id": "e1"},
			"skill_id": "poison_beam",
			"variance": 1.0,
			"status_roll": 0.30
		}
	)
	_expect(res["ok"] and res["executed"], "override_executed")
	_expect(int(res["dealt"]) == 25, "override_damage_uses_element_resistance")
	_expect(is_equal_approx(float(res["numbers"]["status"]["apply_chance"]), 0.25), "override_chance_uses_status_resistance")
	_expect(not bool(res["applied_status"].get("applied", false)), "override_roll_blocked")


# {
#   責務: [_make_session: 検証用の最小BattleSessionとStatusMagicSkillActionを構築します]
#   処理: [1: 術者a1と対象e1のsnapshot・耐性辞書から状態付きSessionを開始します]
#   引数: [
#     document: skills.json辞書（Dictionary）
#     magic: 術者魔力（int）
#     resistances: 対象の属性耐性（Dictionary）
#     status_resistances: 対象の状態耐性（Dictionary）
#   ]
#   戻り値: [result: sessionとactionを持つ辞書（Dictionary）]
# }
func _make_session(document: Dictionary, magic: int, resistances: Dictionary, status_resistances: Dictionary) -> Dictionary:
	var actor_snapshot := {
		"identity": {"id": "a1", "species_id": "slime", "name": "術者"},
		"stats": {"hp": 100, "mp": 20, "attack": 10, "defense": 10, "magic": magic, "speed": 20},
		"hp": 100,
		"mp": 20,
		"fled": false,
		"alive": true
	}
	var enemy_snapshot := {
		"identity": {"id": "e1", "species_id": "slime", "name": "標的"},
		"stats": {"hp": 100, "mp": 20, "attack": 10, "defense": 10, "magic": 10, "speed": 10},
		"hp": 100,
		"mp": 20,
		"fled": false,
		"alive": true
	}
	var session := Session.new()
	var started := session.start_with_statuses(
		[actor_snapshot], [enemy_snapshot], {"allies": {"a1": []}, "enemies": {"e1": []}}
	)
	_expect(started["ok"], "session_started")
	var action := StatusMagicAction.new(session)
	var teams := {
		"allies":
		[
			{
				"snapshot": actor_snapshot,
				"skill_ids": ["poison_beam"],
				"equipment": {},
				"resistances": {},
				"status_resistances": {}
			}
		],
		"enemies":
		[
			{
				"snapshot": enemy_snapshot,
				"skill_ids": [],
				"equipment": {},
				"resistances": resistances,
				"status_resistances": status_resistances
			}
		]
	}
	var action_started := action.start(teams, document)
	_expect(action_started["ok"], "action_started_" + str(action_started.get("reason", "")))
	return {"session": session, "action": action}


# {
#   責務: [_expect: 条件が偽なら失敗理由を記録します]
#   処理: [1: okがfalseのときだけfailuresへlabelを追加します]
#   引数: [
#     ok: 検証条件（bool）
#     label: 失敗識別名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
