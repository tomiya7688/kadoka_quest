# {
#   責務: [run_breath_skill_probe: Godot版でfire_breathの契約・全体対象・炎耐性差・MP消費・呪文との別識別を検証します]
#   フィールド: []
# }
extends SceneTree

const BreathContract = preload("res://engine/breath_skill_contract.gd")
const MagicContract = preload("res://engine/magic_skill_contract.gd")
const BreathAction = preload("res://engine/breath_skill_action.gd")
const Session = preload("res://engine/battle_session.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")


# {
#   責務: [_initialize: 全アサーションを実行してJSON結果を標準出力へ返します]
#   処理: [
#     1: fire_breathとfireballの契約識別・メニュー振り分けを検証します
#     2: 炎弱点・通常・炎耐性・無効・吸収の複数敵に対して全体攻撃を実行し、ダメージ差とMP1回消費を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var failures: Array = []
	var breath_def := {
		"id": "fire_breath",
		"display_name": "かえんの息",
		"kind": "breath",
		"target": "all_enemies",
		"power": 0.55,
		"element": "fire",
		"mp_cost": 6,
	}
	var fireball_def := {
		"id": "fireball",
		"display_name": "小火球",
		"kind": "magic",
		"power": 0.75,
		"element": "fire",
		"mp_cost": 5,
	}
	var doc := {"schema_version": 1, "skills": [breath_def, fireball_def]}

	# 契約識別: breathとmagicが互いに混ざらないこと。
	if not BreathContract.prepare(doc, "fire_breath")["ok"]:
		failures.append("breath_contract_should_accept_fire_breath")
	if MagicContract.prepare(doc, "fire_breath")["ok"]:
		failures.append("magic_contract_should_reject_fire_breath")
	if BreathContract.prepare(doc, "fireball")["ok"]:
		failures.append("breath_contract_should_reject_fireball")

	var menu := SkillMenu.usable(doc, ["fire_breath", "fireball"])
	if menu.size() != 2:
		failures.append("menu_size_mismatch")
	elif menu[0]["route"] != "breath" or menu[0]["target"] != "all_enemies":
		failures.append("menu_breath_route_or_target_mismatch")
	elif menu[1]["route"] != "magic" or menu[1]["target"] != "enemy":
		failures.append("menu_magic_route_or_target_mismatch")

	# 全体攻撃・耐性差検証: weak/normal/strong/immune の4敵（Session上限4体）。
	var actor := _member("ally_1", "ドラゴン", 150, 20, 40, {}, ["fire_breath", "fireball"], 50)
	var weak := _member("enemy_1", "弱点", 120, 10, 10, {"fire": "weak"}, [])
	var normal := _member("enemy_2", "通常", 120, 10, 10, {"fire": "normal"}, [])
	var strong := _member("enemy_3", "耐性", 120, 10, 10, {"fire": "strong"}, [])
	var immune := _member("enemy_4", "無効", 120, 10, 10, {"fire": "immune"}, [])
	var teams := {"allies": [actor], "enemies": [weak, normal, strong, immune]}

	var session := Session.new()
	var started := session.start(
		[actor["snapshot"]], [weak["snapshot"], normal["snapshot"], strong["snapshot"], immune["snapshot"]]
	)
	if not started["ok"]:
		failures.append("session_start_failed")
	var action := BreathAction.new(session)
	if not action.start(teams, doc)["ok"]:
		failures.append("breath_action_start_failed")
	var began := session.begin_round(
		[
			{"side": "allies", "id": "ally_1"},
			{"side": "enemies", "id": "enemy_1"},
			{"side": "enemies", "id": "enemy_2"},
			{"side": "enemies", "id": "enemy_3"},
			{"side": "enemies", "id": "enemy_4"},
		]
	)
	if not began["ok"]:
		failures.append("begin_round_failed:" + str(began))
	var offer := session.next_actor()
	if not offer["ok"] or not offer.has("pending"):
		failures.append("next_actor_failed:" + str(offer))
	else:
		var res := action.resolve({"ticket": offer["pending"]["ticket"], "skill_id": "fire_breath", "variance": 1.0})
		if not res["ok"] or not res.get("executed", false):
			failures.append("breath_resolve_failed:" + str(res))
		else:
			if int(res["spent_mp"]) != 6:
				failures.append("mp_cost_should_be_charged_once")
			var by_id := {}
			for item: Dictionary in res["targets"]:
				by_id[item["target"]["id"]] = int(item["numbers"]["dealt"])
			if by_id.size() != 4:
				failures.append("should_hit_all_4_enemies")
			else:
				if not (
					by_id["enemy_1"] > by_id["enemy_2"]
					and by_id["enemy_2"] > by_id["enemy_3"]
					and by_id["enemy_3"] > 0
				):
					failures.append("resistance_damage_order_mismatch:" + str(by_id))
				if by_id["enemy_4"] != 0:
					failures.append("immune_damage_should_be_zero")

	# 吸収耐性も単体検証する。
	var absorb_enemy := _member("enemy_a", "吸収", 120, 10, 10, {"fire": "absorb"}, [])
	absorb_enemy["snapshot"]["hp"] = 60
	var absorb_quote := (
		BreathContract
		. quote_damage(
			breath_def,
			{
				"magic": 40,
				"target_hp": 60,
				"target_max_hp": 120,
				"current_mp": 20,
				"target_resistances": {"fire": "absorb"},
				"variance": 1.0,
			}
		)
	)
	if not absorb_quote["ok"] or absorb_quote.get("resistance_kind") != "absorb" or int(absorb_quote.get("healed", 0)) <= 0:
		failures.append("absorb_quote_failed:" + str(absorb_quote))

	var output := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BREATH_SKILL_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(output)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_member: テスト用の戦闘参加個体データを構築します]
#   処理: [1: snapshot・skill_ids・equipment・resistancesを持つ辞書を返します]
#   引数: [
#     id: 個体ID（String）
#     name: 表示名（String）
#     hp: 最大/現在HP（int）
#     mp: 最大/現在MP（int）
#     magic: 魔力値（int）
#     resistances: 属性耐性辞書（Dictionary）
#     skill_ids: 習得スキルID配列（Array）
#     speed: 素早さ値（int）
#   ]
#   戻り値: [member: action.startへ渡せる個体辞書（Dictionary）]
# }
func _member(
	id: String, name: String, hp: int, mp: int, magic: int, resistances: Dictionary, skill_ids: Array, speed: int = 10
) -> Dictionary:
	return {
		"snapshot":
		{
			"identity": {"id": id, "species_id": "slime", "name": name},
			"hp": hp,
			"mp": mp,
			"fled": false,
			"alive": true,
			"stats": {"hp": hp, "mp": mp, "attack": 20, "defense": 30, "magic": magic, "speed": speed},
		},
		"skill_ids": skill_ids,
		"equipment": {},
		"resistances": resistances,
	}
