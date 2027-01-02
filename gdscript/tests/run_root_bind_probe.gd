# {
#   責務: [run_root_bind_probe: 実Godotでroot_bindの単体拘束付与・無ダメージ・耐性反映・麻痺/眠りとの独立性・Menu選別を検証します]
#   フィールド: [failures: 失敗した検査メッセージの一覧（PackedStringArray）]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const StatusSkill = preload("res://engine/status_skill_action.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const SkillContract = preload("res://engine/status_skill_contract.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検証処理を初期化後に予約します]
#   処理: [1: _runを遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_check: 条件が偽なら失敗メッセージを記録します]
#   処理: [1: okが偽の時だけfailuresへ追記します]
#   引数: [
#     ok: 検査結果（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


# {
#   責務: [_member: 検証用の独立した戦闘参加者辞書を作ります]
#   処理: [1: 指定された耐性と習得スキルを持つ参加者辞書を返します]
#   引数: [
#     id: 個体ID（String）
#     skill_ids: 習得スキルID配列（Array）
#     status_resistances: 状態耐性辞書（Dictionary）
#     resistances: 属性耐性辞書（Dictionary）
#   ]
#   戻り値: [result: start_with_statuses用の参加者辞書（Dictionary）]
# }
func _member(id: String, skill_ids: Array, status_resistances: Dictionary, resistances: Dictionary) -> Dictionary:
	return {
		"snapshot":
		{
			"identity": {"id": id, "name": id, "species_id": "slime"},
			"stats": {"hp": 100, "mp": 30, "attack": 20, "defense": 10, "speed": 20, "magic": 15},
			"hp": 100,
			"mp": 30,
			"alive": true,
			"fled": false,
		},
		"skill_ids": skill_ids.duplicate(),
		"equipment": {},
		"status_resistances": status_resistances.duplicate(),
		"resistances": resistances.duplicate(),
	}


# {
#   責務: [_has_status: 対象の状態配列に指定IDが含まれるか判定します]
#   処理: [1: 配列の各要素のidまたは文字列値を比較します]
#   引数: [
#     effects: 状態配列（Array）
#     status_id: 調べる状態ID（String）
#   ]
#   戻り値: [result: 含まれていればtrue（bool）]
# }
func _has_status(effects: Array, status_id: String) -> bool:
	for effect: Variant in effects:
		if effect is String and effect == status_id:
			return true
		if effect is Dictionary and str(effect.get("id", "")) == status_id:
			return true
	return false


# {
#   責務: [_run_case: 指定された拘束耐性・既存状態でroot_bindを1回実行し結果を検証します]
#   処理: [
#     1: 独立したSessionとStatusSkillを構築し、敵e1へroot_bindをroll=0.45で実行します
#     2: 消費MP=4・HP不変・付与成否が期待値と一致することを確認します
#   ]
#   引数: [
#     doc: スキル定義一覧（Dictionary）
#     label: ケース名（String）
#     status_res: 敵のstatus_resistances（Dictionary）
#     elem_res: 敵のresistances（Dictionary）
#     initial_statuses: 敵の初期状態配列（Array）
#     expected_applied: bind付与が期待されるか（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _run_case(
	doc: Dictionary,
	label: String,
	status_res: Dictionary,
	elem_res: Dictionary,
	initial_statuses: Array,
	expected_applied: bool
) -> void:
	var teams := {
		"allies": [_member("a1", ["root_bind"], {}, {})],
		"enemies": [_member("e1", [], status_res, elem_res)],
	}
	var statuses := {
		"allies": {"a1": []},
		"enemies": {"e1": initial_statuses.duplicate()},
	}
	var session := Session.new()
	var ally_snaps: Array = teams["allies"].map(func(m): return m["snapshot"])
	var enemy_snaps: Array = teams["enemies"].map(func(m): return m["snapshot"])
	_check(session.start_with_statuses(ally_snaps, enemy_snaps, statuses)["ok"], label + ": session start ok")
	var action := StatusSkill.new(session)
	_check(action.start(teams, doc)["ok"], label + ": action start ok")
	_check(
		session.begin_round([{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}])["ok"],
		label + ": round start ok"
	)
	var next_result := session.next_actor()
	_check(next_result["ok"] and next_result.get("status", "") == "offered", label + ": next actor offered")
	var ticket: Dictionary = next_result["pending"]["ticket"]
	var target := {"side": "enemies", "id": "e1"}
	var resolved := action.resolve({"ticket": ticket, "target": target, "skill_id": "root_bind", "status_roll": 0.45})
	_check(resolved.get("ok", false) and resolved.get("executed", false), label + ": resolve ok " + str(resolved))
	if not resolved.get("ok", false) or not resolved.get("executed", false):
		return
	_check(int(resolved["spent_mp"]) == 4, label + ": spent_mp is 4")
	var snap := session.snapshot()
	for side: String in ["allies", "enemies"]:
		for member: Dictionary in snap["teams"][side]:
			_check(int(member["hp"]) == 100, label + ": no direct HP damage for " + member["identity"]["id"])
	var effects: Array = session.status(target)["snapshot"]["status_effects"]
	_check(_has_status(effects, "bind") == expected_applied, label + ": bind applied mismatch " + str(effects))
	for existing_id: Variant in initial_statuses:
		_check(_has_status(effects, str(existing_id)), label + ": existing status kept " + str(existing_id))


# {
#   責務: [_run: 全検査を実行し、結果に応じて終了コードを返します]
#   処理: [
#     1: 契約検証とSkillMenuでのroute=status・target=enemy選別を確認します
#     2: weak/normal/strong/immuneの耐性反映（status_resistances優先とresistancesフォールバック）を確認します
#     3: 麻痺・眠り状態との併存を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var doc := {
		"schema_version": 1,
		"skills":
		[
			{
				"id": "root_bind",
				"display_name": "ねっこしばり",
				"kind": "status",
				"mp_cost": 4,
				"status_effect": {"id": "bind", "display_name": "拘束", "chance": 0.6},
			}
		],
	}
	var prepared := SkillContract.prepare(doc, "root_bind")
	_check(prepared["ok"], "contract accepts root_bind: " + str(prepared))
	var listed: Array = SkillMenu.usable(doc, ["root_bind"])
	_check(
		listed.size() == 1 and listed[0]["route"] == "status" and listed[0]["target"] == "enemy",
		"menu route/target ok: " + str(listed)
	)

	_run_case(doc, "weak", {"bind": "weak"}, {}, [], true)
	_run_case(doc, "normal_fallback", {}, {"bind": "normal"}, [], true)
	_run_case(doc, "strong_fallback", {}, {"bind": "strong"}, [], false)
	_run_case(doc, "immune_priority", {"bind": "immune"}, {"bind": "weak"}, [], false)
	_run_case(doc, "distinct_from_paralysis_sleep", {"bind": "normal"}, {}, ["paralysis", "sleep"], true)

	if failures.is_empty():
		print("KADOKA_ROOT_BIND_OK")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)
