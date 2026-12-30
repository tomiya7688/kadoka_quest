# {
#   責務: [run_mp_damage_skill_probe: わるぐち（bad_mouth）の契約と実Session適用をGodot実機で検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const MpDamageContract = preload("res://engine/mp_damage_skill_contract.gd")
const MpDamageAction = preload("res://engine/mp_damage_skill_action.gd")
const DrainMpContract = preload("res://engine/drain_mp_skill_contract.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 遅延実行を予約します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_check: 条件が偽のときに失敗説明を記録します]
#   処理: [1: failuresへ追加します]
#   引数: [
#     condition: 期待条件（bool）
#     message: 失敗説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_make_member: 検査用の戦闘個体入力辞書を構築します]
#   処理: [1: snapshot・skill_ids・equipment・resistancesを返します]
#   引数: [
#     id: 個体ID（String）
#     hp: 最大/現在HP（int）
#     mp: 現在MP（int）
#     max_mp: 最大MP（int）
#     magic: 魔力（int）
#     skill_ids: 習得スキルID配列（Array）
#     resistances: 属性耐性辞書（Dictionary）
#   ]
#   戻り値: [member: 開始用個体辞書（Dictionary）]
# }
func _make_member(
	id: String, hp: int, mp: int, max_mp: int, magic: int, skill_ids: Array, resistances: Dictionary = {}
) -> Dictionary:
	return {
		"snapshot":
		{
			"identity": {"id": id, "species_id": "slime", "name": id},
			"hp": hp,
			"mp": mp,
			"fled": false,
			"alive": hp > 0,
			"stats":
			{
				"hp": hp,
				"mp": max_mp,
				"attack": 20,
				"defense": 20,
				"magic": magic,
				"speed": 10,
			},
		},
		"skill_ids": skill_ids,
		"equipment": {},
		"resistances": resistances,
	}


# {
#   責務: [_load_skills: data/skills/skills.jsonを読み込みます]
#   処理: [1: JSONを解析して辞書で返します]
#   引数: []
#   戻り値: [doc: スキル一覧JSON（Dictionary）]
# }
func _load_skills() -> Dictionary:
	var path := ProjectSettings.globalize_path("res://").path_join("../data/skills/skills.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# {
#   責務: [_run: bad_mouthの契約・比較・実Session適用を順に検査します]
#   処理: [
#     1: MP減少・HP不変・吸収なしを確認します
#     2: MPが少ない対象でも0未満にならないことを確認します
#     3: possessよりMP減少量が小さいことを確認します
#     4: 無効/吸収耐性でMPが減らないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var doc := _load_skills()
	var prepared := MpDamageContract.prepare(doc, "bad_mouth")
	_check(prepared["ok"], "bad_mouth should prepare cleanly")
	var possess_prepared := DrainMpContract.prepare(doc, "possess")
	_check(possess_prepared["ok"], "possess should prepare cleanly")

	# 契約レベルの比較（bad_mouth < possess）
	var bm_quote := (
		MpDamageContract
		. quote_mp_damage(
			prepared["skill"],
			{"magic": 50, "current_mp": 10, "target_mp": 30, "target_resistances": {}},
		)
	)
	var pos_quote := (
		DrainMpContract
		. quote_damage(
			possess_prepared["skill"],
			{
				"magic": 50,
				"target_hp": 120,
				"target_max_hp": 120,
				"current_mp": 10,
				"actor_max_mp": 30,
				"target_mp": 30,
				"target_resistances": {},
				"guard": 1.0,
				"variance": 1.0,
				"fixed_bonus_damage": 0,
			},
		)
	)
	_check(bm_quote["ok"] and bm_quote["mp_loss"] == 4, "bad_mouth quote mp_loss should be 4")
	_check(bm_quote["remaining_mp"] == 7, "bad_mouth quote remaining_mp should be 7 (no absorb)")
	_check(pos_quote["ok"] and bm_quote["mp_loss"] < pos_quote["drained_mp"], "bad_mouth < possess")

	# 実Session適用: 通常対象
	_check_session_case(doc, 10, 30, 50, 20, {}, 7, 16, 120)
	# 実Session適用: MPが少ない対象（0未満にならない）
	_check_session_case(doc, 10, 30, 100, 2, {}, 7, 0, 120)
	# 実Session適用: 精神無効・吸収
	_check_session_case(doc, 10, 30, 50, 20, {"mental": "immune"}, 7, 20, 120)
	_check_session_case(doc, 10, 30, 50, 20, {"mental": "absorb"}, 7, 20, 120)

	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_session_case: 1件のbad_mouth実Session実行結果を検証します]
#   処理: [1: Session開始・round開始・action.resolveを行い、術者MPと対象MP/HPを照合します]
#   引数: [
#     doc: スキル一覧JSON（Dictionary）
#     actor_mp: 術者現在MP（int）
#     actor_max_mp: 術者最大MP（int）
#     actor_magic: 術者魔力（int）
#     target_mp: 対象現在MP（int）
#     resistances: 対象耐性（Dictionary）
#     expected_actor_mp: 実行後の術者MP（int）
#     expected_target_mp: 実行後の対象MP（int）
#     expected_target_hp: 実行後の対象HP（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_session_case(
	doc: Dictionary,
	actor_mp: int,
	actor_max_mp: int,
	actor_magic: int,
	target_mp: int,
	resistances: Dictionary,
	expected_actor_mp: int,
	expected_target_mp: int,
	expected_target_hp: int
) -> void:
	var ally := _make_member("ally_1", 100, actor_max_mp, actor_max_mp, actor_magic, ["bad_mouth"])
	var enemy := _make_member("enemy_1", 120, 30, 30, 20, [], resistances)
	var teams := {"allies": [ally], "enemies": [enemy]}
	var session := Session.new()
	var started: Dictionary = session.start([ally["snapshot"]], [enemy["snapshot"]])
	_check(started["ok"], "session.start should succeed: " + str(started))
	var action := MpDamageAction.new(session)
	var action_started: Dictionary = action.start(teams, doc)
	_check(action_started["ok"], "action.start should succeed: " + str(action_started))
	if actor_mp < actor_max_mp:
		session.pay_mp({"side": "allies", "id": "ally_1"}, actor_max_mp - actor_mp)
	if target_mp < 30:
		session.pay_mp({"side": "enemies", "id": "enemy_1"}, 30 - target_mp)
	var round_res: Dictionary = (
		session
		. begin_round(
			[
				{"side": "allies", "id": "ally_1"},
				{"side": "enemies", "id": "enemy_1"},
			]
		)
	)
	_check(round_res["ok"], "begin_round should succeed")
	var offer: Dictionary = session.next_actor()
	_check(offer["ok"] and offer.has("pending"), "next_actor should succeed: " + str(offer))
	if not offer["ok"] or not offer.has("pending"):
		return
	var ticket: Dictionary = offer["pending"]["ticket"]
	var resolved: Dictionary = (
		action
		. resolve(
			{
				"ticket": ticket,
				"target": {"side": "enemies", "id": "enemy_1"},
				"skill_id": "bad_mouth",
			}
		)
	)
	_check(resolved["ok"] and resolved["executed"], "resolve should succeed: " + str(resolved))
	var snap: Dictionary = resolved["session"]
	var after_actor: Dictionary = snap["teams"]["allies"]["ally_1"]
	var after_enemy: Dictionary = snap["teams"]["enemies"]["enemy_1"]
	_check(after_actor["mp"] == expected_actor_mp, "actor mp mismatch: " + str(after_actor["mp"]))
	_check(after_enemy["mp"] == expected_target_mp, "enemy mp mismatch: " + str(after_enemy["mp"]))
	_check(after_enemy["hp"] == expected_target_hp, "enemy hp mismatch: " + str(after_enemy["hp"]))
