# {
#   責務: [battle_skill_menu: 覚えた特技のうち戦闘で使えるものを選び、行動の振り分け先と対象を決めます。状態更新・I/O・乱数は持ちません。]
#   フィールド: [
#     ROUTES: 振り分け先の名前と、定義を受け付けるかを判定する各契約の対応
#     TARGETS: 振り分け先ごとの対象の種類（enemy/ally/self）
#     STATUS_ROUTES: 状態付きで開始した戦闘だけで使える振り分け先
#   ]
# }
extends RefCounted

const Physical = preload("res://engine/physical_skill_contract.gd")
const StatusPhysical = preload("res://engine/status_physical_skill_contract.gd")
const Magic = preload("res://engine/magic_skill_contract.gd")
const StatusMagic = preload("res://engine/status_magic_skill_contract.gd")
const Breath = preload("res://engine/breath_skill_contract.gd")
const SelfDamage = preload("res://engine/self_damage_magic_contract.gd")
const DrainMp = preload("res://engine/drain_mp_skill_contract.gd")
const MpDamage = preload("res://engine/mp_damage_skill_contract.gd")
const Heal = preload("res://engine/heal_skill_contract.gd")
const CureHeal = preload("res://engine/cure_heal_skill_contract.gd")
const SpeedBuff = preload("res://engine/speed_buff_contract.gd")
const AttackBoost = preload("res://engine/attack_boost_contract.gd")
const HideInShell = preload("res://engine/hide_in_shell_contract.gd")
const DrawAttacks = preload("res://engine/draw_attacks_contract.gd")
const StatusSkill = preload("res://engine/status_skill_contract.gd")
const ROUTES := {
	"physical": Physical,
	"status_physical": StatusPhysical,
	"magic": Magic,
	"status_magic": StatusMagic,
	"breath": Breath,
	"self_damage_magic": SelfDamage,
	"drain_mp": DrainMp,
	"mp_damage": MpDamage,
	"heal": Heal,
	"cure_heal": CureHeal,
	"speed": SpeedBuff,
	"attack_boost": AttackBoost,
	"hide_in_shell": HideInShell,
	"draw_attacks": DrawAttacks,
	"status": StatusSkill,
}
const TARGETS := {
	"physical": "enemy",
	"status_physical": "enemy",
	"magic": "enemy",
	"status_magic": "enemy",
	"breath": "all_enemies",
	"self_damage_magic": "enemy",
	"drain_mp": "enemy",
	"mp_damage": "enemy",
	"heal": "ally",
	"cure_heal": "ally",
	"speed": "self",
	"attack_boost": "self",
	"hide_in_shell": "self",
	"draw_attacks": "self",
	"status": "enemy",
}
const STATUS_ROUTES := ["status_physical", "status_magic", "cure_heal", "speed", "status"]


# {
#   責務: [usable: 覚えた特技の一覧から、戦闘で使える特技を覚えた順に返します。]
#   処理: [
#     1: attackとdefend、重複したid、戦闘外専用（field_only）の定義を除きます
#     2: 各契約のprepareへ定義を渡し、ちょうど一つが受け付けた特技だけを残します
#   ]
#   引数: [
#     document: schema_versionとskills配列を持つスキル定義の一覧（Variant）
#     skill_ids: 覚えた順のスキルidの並び（Array）
#   ]
#   戻り値: [result: id・name・mp_cost・route・targetを持つ辞書の並び。speedはduration（期間の条件）も持ちます（Array）]
# }
static func usable(document: Variant, skill_ids: Array) -> Array:
	var entries: Array = []
	var seen: Array = []
	for skill_id: Variant in skill_ids:
		if not skill_id is String or skill_id in seen or skill_id in ["attack", "defend"]:
			continue
		seen.append(skill_id)
		var entry := _classify(document, skill_id)
		if not entry.is_empty():
			entries.append(entry)
	return entries


# {
#   責務: [_classify: 一つの特技の振り分け先を、各契約の受付結果から決めます。]
#   処理: [1: 全契約のprepareを呼び、受け付けた契約が一つだけなら項目を作ります。]
#   引数: [
#     document: スキル定義の一覧（Variant）
#     skill_id: 調べるスキルid（String）
#   ]
#   戻り値: [result: 使える特技の項目。使えない場合は空の辞書（Dictionary）]
# }
static func _classify(document: Variant, skill_id: String) -> Dictionary:
	var accepted: Array = []
	for route: String in ROUTES:
		var checked: Dictionary = ROUTES[route].prepare(document, skill_id)
		if checked["ok"]:
			accepted.append({"route": route, "checked": checked})
	# 二つ以上の契約が受け付ける定義は、どちらの行動にするかを推測せず並べません。
	if accepted.size() != 1:
		return {}
	var route: String = accepted[0]["route"]
	var skill: Dictionary = accepted[0]["checked"]["skill"]
	if skill.get("field_only", false):
		return {}
	var entry := {
		"id": skill_id,
		"name": str(skill.get("display_name", skill_id)),
		"mp_cost": int(skill["mp_cost"]),
		"route": route,
		"target": str(skill.get("target", TARGETS[route])) if route == "status" else TARGETS[route],
	}
	if route == "speed":
		entry["duration"] = accepted[0]["checked"]["duration"].duplicate()
	return entry
