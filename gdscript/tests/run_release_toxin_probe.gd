# {
#   責務: [run_release_toxin_probe: 実Godotでrelease_toxinの全体毒付与・無ダメージ・耐性反映・Menu選別を検証します]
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
#   責務: [_run: 全検査を実行し、結果に応じて終了コードを返します]
#   処理: [
#     1: 契約検証とSkillMenuでのtarget=all選別を確認します
#     2: 敵味方混在の戦闘で全生存個体（使用者含む）への個別判定・HP不変・MP1回消費を確認します
#     3: status_resistances優先とresistancesフォールバックでweak/normal/strong/immuneの反映を確認します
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
				"id": "release_toxin",
				"display_name": "毒素を出す",
				"kind": "status",
				"target": "all",
				"mp_cost": 6,
				"status_effect": {"id": "poison", "display_name": "毒", "chance": 0.6},
			}
		],
	}
	var prepared := SkillContract.prepare(doc, "release_toxin")
	_check(prepared["ok"], "contract accepts release_toxin: " + str(prepared))
	var listed: Array = SkillMenu.usable(doc, ["release_toxin"])
	_check(listed.size() == 1 and listed[0]["target"] == "all", "menu target is all: " + str(listed))

	var teams := {
		"allies":
		[
			_member("a_weak", ["release_toxin"], {"poison": "weak"}, {}),
			_member("a_normal", [], {}, {"poison": "normal"}),
		],
		"enemies":
		[
			_member("e_strong", [], {}, {"poison": "strong"}),
			_member("e_immune", [], {"poison": "immune"}, {"poison": "weak"}),
		],
	}
	var statuses := {
		"allies": {"a_weak": [], "a_normal": []},
		"enemies": {"e_strong": [], "e_immune": []},
	}
	var session := Session.new()
	var ally_snaps: Array = teams["allies"].map(func(m): return m["snapshot"])
	var enemy_snaps: Array = teams["enemies"].map(func(m): return m["snapshot"])
	var started := session.start_with_statuses(ally_snaps, enemy_snaps, statuses)
	_check(started["ok"], "session start ok: " + str(started))
	var action := StatusSkill.new(session)
	var action_started := action.start(teams, doc)
	_check(action_started["ok"], "action start ok: " + str(action_started))

	var order := [
		{"side": "allies", "id": "a_weak"},
		{"side": "allies", "id": "a_normal"},
		{"side": "enemies", "id": "e_strong"},
		{"side": "enemies", "id": "e_immune"},
	]
	var round_started := session.begin_round(order)
	_check(round_started["ok"], "round start ok: " + str(round_started))
	var next_result := session.next_actor()
	_check(next_result["ok"] and next_result.get("status", "") == "offered", "next actor offered: " + str(next_result))
	if not failures.is_empty():
		for message in failures:
			push_error(message)
		quit(1)
		return

	var ticket: Dictionary = next_result["pending"]["ticket"]
	var resolved := action.resolve({"ticket": ticket, "skill_id": "release_toxin", "status_roll": 0.45})
	_check(resolved.get("ok", false) and resolved.get("executed", false), "resolve ok: " + str(resolved))
	if not resolved.get("ok", false) or not resolved.get("executed", false):
		for message in failures:
			push_error(message)
		quit(1)
		return
	_check(int(resolved["spent_mp"]) == 6, "spent_mp is 6: " + str(resolved))
	_check(resolved.get("targets", []).size() == 4, "4 targets evaluated: " + str(resolved.get("targets", [])))

	var snap := session.snapshot()
	for side: String in ["allies", "enemies"]:
		for member: Dictionary in snap["teams"][side]:
			_check(int(member["hp"]) == 100, "no direct HP damage for " + member["identity"]["id"])

	var a_weak_effects: Array = session.status({"side": "allies", "id": "a_weak"})["snapshot"]["status_effects"]
	var a_normal_effects: Array = session.status({"side": "allies", "id": "a_normal"})["snapshot"]["status_effects"]
	var e_strong_effects: Array = session.status({"side": "enemies", "id": "e_strong"})["snapshot"]["status_effects"]
	var e_immune_effects: Array = session.status({"side": "enemies", "id": "e_immune"})["snapshot"]["status_effects"]

	_check(_has_status(a_weak_effects, "poison"), "weak actor poisoned: " + str(a_weak_effects))
	_check(_has_status(a_normal_effects, "poison"), "normal ally (fallback) poisoned: " + str(a_normal_effects))
	_check(not _has_status(e_strong_effects, "poison"), "strong enemy (fallback) resisted: " + str(e_strong_effects))
	_check(not _has_status(e_immune_effects, "poison"), "immune enemy (priority over weak) resisted: " + str(e_immune_effects))

	if failures.is_empty():
		print("KADOKA_RELEASE_TOXIN_OK")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)
