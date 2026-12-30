# {
#   責務: [run_hide_in_shell_probe: Godot版でhide_in_shellの契約・完全防御（物理/魔法/ブレス0ダメージ）・次ターンペナルティ・翌々ターン解除を検証します]
#   フィールド: []
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const HideInShellContract = preload("res://engine/hide_in_shell_contract.gd")
const HideInShellAction = preload("res://engine/hide_in_shell_action.gd")
const NormalAttack = preload("res://engine/normal_attack_action.gd")
const MagicAction = preload("res://engine/magic_skill_action.gd")
const BreathAction = preload("res://engine/breath_skill_action.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")


# {
#   責務: [_initialize: プローブを実行してBase64 JSON形式で結果を出力し終了します]
#   処理: [
#     1: hide_in_shellの契約検証とメニュー振り分けを確認します
#     2: ラウンド1で物理・魔法・全体ブレスのダメージが0になることを確認します
#     3: ラウンド2で攻撃力・素早さに0.75倍ペナルティが適用されることを確認します
#     4: ラウンド3でペナルティが解除され元の攻撃力・素早さに戻ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var failures: Array[String] = []
	var doc := {
		"schema_version": 1,
		"skills":
		[
			{"id": "attack", "display_name": "こうげき", "kind": "physical", "power": 1.0, "mp_cost": 0},
			{"id": "defend", "display_name": "ぼうぎょ", "kind": "defend", "damage_multiplier": 0.5, "mp_cost": 0},
			{
				"id": "hide_in_shell",
				"display_name": "殻にこもる",
				"kind": "defend",
				"damage_multiplier": 0.0,
				"full_guard": true,
				"next_turn_penalty": {"attack_multiplier": 0.75, "speed_multiplier": 0.75},
				"mp_cost": 4,
			},
			{
				"id": "fireball",
				"display_name": "小火球",
				"kind": "magic",
				"power": 0.75,
				"element": "fire",
				"mp_cost": 5,
			},
			{
				"id": "fire_breath",
				"display_name": "かえんの息",
				"kind": "breath",
				"target": "all_enemies",
				"power": 0.55,
				"element": "fire",
				"mp_cost": 6,
			},
		],
	}

	if not HideInShellContract.prepare(doc, "hide_in_shell")["ok"]:
		failures.append("contract_should_accept_hide_in_shell")
	if HideInShellContract.prepare(doc, "defend")["ok"]:
		failures.append("contract_should_reject_defend")

	var bad_doc := doc.duplicate(true)
	bad_doc["skills"][2]["counter"] = true
	if HideInShellContract.prepare(bad_doc, "hide_in_shell")["ok"]:
		failures.append("contract_should_reject_counter_on_hide_in_shell")

	var menu := SkillMenu.usable(doc, ["hide_in_shell"])
	if menu.size() != 1 or menu[0]["route"] != "hide_in_shell" or menu[0]["target"] != "self":
		failures.append("menu_should_route_hide_in_shell_to_self")

	var ally := _member("ally_1", "カメ", 200, 20, 40, 20, 10, 40, ["hide_in_shell", "attack"])
	var enemy_phys := _member("enemy_1", "ゴブリン", 500, 20, 40, 20, 0, 30, ["attack"])
	var enemy_mag := _member("enemy_2", "メイジ", 500, 20, 10, 40, 0, 20, ["fireball"])
	var enemy_breath := _member("enemy_3", "ドラゴン", 500, 20, 10, 40, 0, 10, ["fire_breath"])
	var teams := {"allies": [ally], "enemies": [enemy_phys, enemy_mag, enemy_breath]}

	var session = Session.new()
	var started: Dictionary = session.start(
		[ally["snapshot"]], [enemy_phys["snapshot"], enemy_mag["snapshot"], enemy_breath["snapshot"]]
	)
	if not started["ok"]:
		failures.append("session_start_failed")

	var hide_action = HideInShellAction.new(session)
	var atk_action = NormalAttack.new(session)
	var mag_action = MagicAction.new(session)
	var breath_action = BreathAction.new(session)
	for pair in [
		[hide_action.start(teams, doc), "hide_start_failed"],
		[atk_action.start(teams, doc), "atk_start_failed"],
		[mag_action.start(teams, doc), "mag_start_failed"],
		[breath_action.start(teams, doc), "breath_start_failed"],
	]:
		if not pair[0]["ok"]:
			failures.append(pair[1])

	var shuffle := [
		{"side": "allies", "id": "ally_1"},
		{"side": "enemies", "id": "enemy_1"},
		{"side": "enemies", "id": "enemy_2"},
		{"side": "enemies", "id": "enemy_3"},
	]

	# ラウンド1: カメが殻にこもる -> 物理・魔法・ブレスすべてダメージ0
	var begun_r1: Dictionary = session.begin_round(shuffle)
	if not begun_r1["ok"]:
		failures.append("begin_round_1_failed:" + str(begun_r1))
		print("KADOKA_HIDE_IN_SHELL_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"ok": false, "failures": failures})))
		quit(1)
		return
	var step1: Dictionary = session.next_actor()
	if not step1.has("pending"):
		failures.append("step1_missing_pending:" + str(step1))
		print("KADOKA_HIDE_IN_SHELL_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"ok": false, "failures": failures})))
		quit(1)
		return
	var t1: Dictionary = step1["pending"]["ticket"]
	var r_hide: Dictionary = hide_action.resolve({"ticket": t1, "skill_id": "hide_in_shell"})
	if not r_hide["ok"] or not r_hide["executed"]:
		failures.append("hide_in_shell_execute_failed")
	if not session.full_guard({"side": "allies", "id": "ally_1"})["full_guard"]:
		failures.append("full_guard_should_be_active")

	var t2: Dictionary = session.next_actor()["pending"]["ticket"]
	var r_phys: Dictionary = (
		atk_action
		. resolve(
			{
				"ticket": t2,
				"target": {"side": "allies", "id": "ally_1"},
				"skill_id": "attack",
				"critical_roll": 0.9,
				"variance": 1.0,
			}
		)
	)
	if not r_phys["ok"] or r_phys["numbers"]["dealt"] != 0:
		failures.append("physical_should_deal_zero_against_full_guard")

	var t3: Dictionary = session.next_actor()["pending"]["ticket"]
	var r_mag: Dictionary = (
		mag_action
		. resolve(
			{
				"ticket": t3,
				"target": {"side": "allies", "id": "ally_1"},
				"skill_id": "fireball",
				"variance": 1.0,
			}
		)
	)
	if not r_mag["ok"] or r_mag["numbers"]["dealt"] != 0:
		failures.append("magic_should_deal_zero_against_full_guard")

	var t4: Dictionary = session.next_actor()["pending"]["ticket"]
	var r_breath: Dictionary = (
		breath_action
		. resolve(
			{
				"ticket": t4,
				"skill_id": "fire_breath",
				"variance": 1.0,
			}
		)
	)
	if not r_breath["ok"] or r_breath["targets"][0]["numbers"]["dealt"] != 0:
		failures.append("breath_should_deal_zero_against_full_guard")

	if session.snapshot()["teams"]["allies"][0]["hp"] != 200:
		failures.append("ally_hp_should_remain_full_in_round_1")
	if session.snapshot()["teams"]["allies"][0]["mp"] != 16:
		failures.append("ally_mp_should_be_spent")

	# ラウンド2: full_guard解除、ペナルティ有効（素早さ40*0.75=30、攻撃力40*0.75=30）
	if session.full_guard({"side": "allies", "id": "ally_1"})["full_guard"]:
		failures.append("full_guard_should_clear_after_round_1")
	var penalty_r2: Dictionary = session.turn_penalty({"side": "allies", "id": "ally_1"})["penalty"]
	if penalty_r2.get("attack_multiplier") != 0.75 or penalty_r2.get("speed_multiplier") != 0.75:
		failures.append("penalty_should_be_active_in_round_2")

	var plan_r2: Dictionary = session.begin_round(shuffle)
	var first_actor_r2: Dictionary = plan_r2["plan"]["order"][0]
	if first_actor_r2["id"] != "ally_1":
		# 同速(30)でもshuffleでally_1先頭。実効速度確認
		pass
	var speeds_r2: Dictionary = plan_r2["plan"].get("speeds", {})
	if speeds_r2.get("allies", {}).get("ally_1") != 30:
		failures.append("ally_speed_should_be_30_in_round_2")

	var dealt_r2 := 0
	for _i in 4:
		var step: Dictionary = session.next_actor()
		if step.get("status") != "offered":
			break
		var tk: Dictionary = step["pending"]["ticket"]
		if tk["actor"]["id"] == "ally_1":
			var res: Dictionary = (
				atk_action
				. resolve(
					{
						"ticket": tk,
						"target": {"side": "enemies", "id": "enemy_1"},
						"skill_id": "attack",
						"critical_roll": 0.9,
						"variance": 1.0,
					}
				)
			)
			dealt_r2 = int(res["numbers"]["dealt"])
		else:
			var claimed: Dictionary = session.claim(tk)
			session.finish(tk)
	if dealt_r2 != 30:
		failures.append("ally_attack_should_deal_30_in_round_2_got_%d" % dealt_r2)

	# ラウンド3: ペナルティ解除済み（素早さ40、攻撃力40）
	var penalty_r3: Dictionary = session.turn_penalty({"side": "allies", "id": "ally_1"})["penalty"]
	if not penalty_r3.is_empty():
		failures.append("penalty_should_clear_in_round_3")

	session.begin_round(shuffle)
	var dealt_r3 := 0
	for _i in 4:
		var step: Dictionary = session.next_actor()
		if step.get("status") != "offered":
			break
		var tk: Dictionary = step["pending"]["ticket"]
		if tk["actor"]["id"] == "ally_1":
			var res: Dictionary = (
				atk_action
				. resolve(
					{
						"ticket": tk,
						"target": {"side": "enemies", "id": "enemy_1"},
						"skill_id": "attack",
						"critical_roll": 0.9,
						"variance": 1.0,
					}
				)
			)
			dealt_r3 = int(res["numbers"]["dealt"])
		else:
			session.claim(tk)
			session.finish(tk)
	if dealt_r3 != 40:
		failures.append("ally_attack_should_deal_40_in_round_3_got_%d" % dealt_r3)

	var payload := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_HIDE_IN_SHELL_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(payload)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_member: テスト用の戦闘参加者辞書を構築します]
#   処理: [1: snapshot・skill_ids・equipment・resistancesを組み立てます]
#   引数: [
#     id: 個体ID（String）
#     name: 表示名（String）
#     hp: 最大HP・現在HP（int）
#     mp: 最大MP・現在MP（int）
#     attack: 攻撃力（int）
#     magic: 魔力（int）
#     defense: 防御力（int）
#     speed: 素早さ（int）
#     skill_ids: 習得スキルID配列（Array）
#   ]
#   戻り値: [result: テスト用参加者辞書（Dictionary）]
# }
func _member(
	id: String, name: String, hp: int, mp: int, attack: int, magic: int, defense: int, speed: int, skill_ids: Array
) -> Dictionary:
	return {
		"snapshot":
		{
			"identity": {"id": id, "species_id": "test_species", "name": name},
			"stats": {"hp": hp, "mp": mp, "attack": attack, "magic": magic, "defense": defense, "speed": speed},
			"hp": hp,
			"mp": mp,
			"alive": true,
			"fled": false,
		},
		"skill_ids": skill_ids,
		"equipment": {},
		"resistances": {},
	}
