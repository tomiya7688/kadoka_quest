# {
#   責務: [place_use: 場所で使う道具と特技の仕掛けを、持ち物とMPを確かめて動かします。MPの保存、道具と報酬と記録の保存、失敗時の復元を順番どおりに行います]
#   フィールド: [
#     session: 今のマップと主人公の位置（field_session）（RefCounted）
#     inventory: 所持品を読み書きするInventory（RefCounted）
#     members_service: 仲間のHP・MPと覚えた特技を読むfield_item_use（RefCounted）
#     persistence: MPを保存するfield_persistence（RefCounted）
#     skills_document: 特技の定義文書（data/skills/skills.json）（Variant）
#     item_names: 道具IDをキーに名前を持つ辞書（Dictionary）
#   ]
# }
# 設計書: docs/GDScript場所で使う道具と特技設計.md
extends RefCounted

const Contract = preload("res://engine/place_use_contract.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const BROKEN_PREFIX := "仕掛けのデータが正しくありません: "
const NOTHING_HAPPENS := "ここでは何も起きない。"

var session: RefCounted
var inventory: RefCounted
var members_service: RefCounted
var persistence: RefCounted
var skills_document: Variant
var item_names: Dictionary = {}


# {
#   責務: [_init: 位置、所持品、仲間の読込と保存先、特技と道具の定義を受け取ります]
#   処理: [1: 受け取った参照を保持します。ファイルは読みません]
#   引数: [
#     target_session: field_session（RefCounted）
#     target_inventory: Inventory（RefCounted）
#     target_members: field_item_use。pending_resourcesとpersistenceを持つもの（RefCounted）
#     skills: 特技の定義文書（Variant）
#     names: 道具IDをキーに名前を持つ辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(
	target_session: RefCounted, target_inventory: RefCounted, target_members: RefCounted, skills: Variant, names: Dictionary
) -> void:
	session = target_session
	inventory = target_inventory
	members_service = target_members
	persistence = target_members.persistence
	skills_document = skills
	item_names = names


# {
#   責務: [matches_item: 今の位置で、この道具に反応する仕掛けがあるかを返します。「使う」を押せるかの判定に使います]
#   処理: [1: 所持品の取得済み記録を読み、範囲内の一致する仕掛けの有無を返します]
#   引数: [item_id: 道具ID（String）]
#   戻り値: [result: 仕掛けがあればtrue。所持品を読めない時はfalse（bool）]
# }
func matches_item(item_id: String) -> bool:
	var loaded: Dictionary = inventory.load_items()
	if not loaded["ok"]:
		return false
	return not _candidates(Contract.KIND_ITEM, item_id, loaded["document"]).is_empty()


# {
#   責務: [use_item: 今の位置で道具を使い、仕掛けがあれば動かします。道具を減らす・報酬・終わった記録は1回の保存にします]
#   処理: [
#     1: 所持品を読み、範囲内で一致する仕掛けが無ければmatched=falseを返します
#     2: 道具を持っていなければ拒否します
#     3: 定義が正しい最初の仕掛けを選びます。全部不正なら理由を返して何も変えません
#     4: 選んだ仕掛けを保存し、結果を返します
#   ]
#   引数: [item_id: 道具ID（String）]
#   戻り値: [result: matched・ok・message、成功時はgainedも持つ辞書（Dictionary）]
# }
func use_item(item_id: String) -> Dictionary:
	var loaded: Dictionary = inventory.load_items()
	if not loaded["ok"]:
		return _failure(true, "所持品を読めません: " + str(loaded.get("message", "")))
	var events := _candidates(Contract.KIND_ITEM, item_id, loaded["document"])
	if events.is_empty():
		return _failure(false, NOTHING_HAPPENS)
	if int(loaded["items"].get(item_id, 0)) < 1:
		return _failure(true, "持っていません。")
	var chosen := _choose(events)
	if not chosen["ok"]:
		return _failure(true, chosen["message"])
	return _apply(chosen["event"], chosen["plan"])


# {
#   責務: [skill_rows: 編成の先頭4体が覚えている特技を、仲間の順・覚えた順に並べます]
#   処理: [
#     1: 仲間を読みます。未保存のHP・MPを書けない時は、読めない理由を返します
#     2: 戦闘のとくぎ一覧と同じ規則で、仲間ごとの特技を選びます（こうげき・ぼうぎょは出しません）
#   ]
#   引数: []
#   戻り値: [result: 成功時はokとrows（member_id・member_name・hp・mp・max_mp・skill_id・skill_name・mp_cost）、失敗時はokとmessage（Dictionary）]
# }
func skill_rows() -> Dictionary:
	var roster: Dictionary = members_service.members()
	if not roster["ok"]:
		return roster
	var rows: Array = []
	for member: Dictionary in roster["members"]:
		for skill: Dictionary in SkillMenu.usable(skills_document, member["skill_ids"]):
			(
				rows
				. append(
					{
						"member_id": member["id"],
						"member_name": member["name"],
						"hp": member["hp"],
						"mp": member["mp"],
						"max_mp": member["max_mp"],
						"skill_id": skill["id"],
						"skill_name": skill["name"],
						"mp_cost": skill["mp_cost"],
					}
				)
			)
	return {"ok": true, "rows": rows}


# {
#   責務: [use_skill: 今の位置で特技を使い、仕掛けがあれば動かします。先にMPを保存し、報酬の保存に失敗したらMPを元に戻します]
#   処理: [
#     1: 仲間を読み、未保存のHP・MPを書けなければ拒否します。仲間が覚えていて、倒れていないことを確かめます
#     2: 範囲内で一致する仕掛けが無ければ、何も減らさずmatched=falseを返します
#     3: MPが足りることと、定義が正しい仕掛けがあることを確かめます
#     4: MPを保存し、報酬と記録を保存します。保存に失敗するか記録が先にあった場合は、MPを元の保存値へ戻します
#   ]
#   引数: [
#     member_id: 仲間の個体ID（String）
#     skill_id: 特技ID（String）
#   ]
#   戻り値: [result: matched・ok・message、成功時はgainedも持つ辞書（Dictionary）]
# }
func use_skill(member_id: String, skill_id: String) -> Dictionary:
	var roster: Dictionary = members_service.members()
	if not roster["ok"]:
		return _failure(true, str(roster["message"]))
	var member: Dictionary = {}
	for row: Dictionary in roster["members"]:
		if row["id"] == member_id:
			member = row
	if member.is_empty():
		return _failure(true, "対象の仲間が見つかりません。")
	var skill: Dictionary = {}
	for entry: Dictionary in SkillMenu.usable(skills_document, member["skill_ids"]):
		if entry["id"] == skill_id:
			skill = entry
	if skill.is_empty():
		return _failure(true, "%sはその特技を覚えていません。" % member["name"])
	if member["hp"] <= 0:
		return _failure(true, "%sは倒れています。宿屋で休むと元気になります。" % member["name"])
	var loaded: Dictionary = inventory.load_items()
	if not loaded["ok"]:
		return _failure(true, "所持品を読めません: " + str(loaded.get("message", "")))
	var events := _candidates(Contract.KIND_SKILL, skill_id, loaded["document"])
	if events.is_empty():
		return _failure(false, NOTHING_HAPPENS)
	var cost: int = skill["mp_cost"]
	if member["mp"] < cost:
		return _failure(true, "MPが足りません。")
	var chosen := _choose(events)
	if not chosen["ok"]:
		return _failure(true, chosen["message"])
	var spent := {member_id: {"hp": int(member["hp"]), "mp": int(member["mp"]) - cost}}
	var saved: Dictionary = persistence.save_party_resources(spent)
	if not saved["ok"]:
		return _failure(true, "MPを保存できませんでした: " + str(saved.get("message", "")))
	var result := _apply(chosen["event"], chosen["plan"])
	if not result["ok"]:
		result["message"] = str(result["message"]) + _restore({member_id: member["saved"]})
	return result


# {
#   責務: [_restore: 使ったMPを元の保存値へ戻します。戻せなければ、後で書けるように未保存の更新へ残します]
#   処理: [
#     1: 元の保存値（nullは削除）を保存します
#     2: 失敗したら未保存の更新へ加えます。次に仲間を読む時に書き直します
#   ]
#   引数: [restore: 個体idから元の保存値への辞書（Dictionary）]
#   戻り値: [result: 理由の後ろに足す文（String）]
# }
func _restore(restore: Dictionary) -> String:
	var back: Dictionary = persistence.save_party_resources(restore)
	if back["ok"]:
		return " MPは元に戻しました。"
	if members_service.pending_resources != null:
		members_service.pending_resources.add(restore)
		return " MPは後で元に戻します（%s）" % str(back.get("message", ""))
	return " MPを元に戻せませんでした（%s）" % str(back.get("message", ""))


# {
#   責務: [_candidates: 今のマップと位置で、一致する仕掛けを返します]
#   処理: [1: 所持品文書の取得済み記録を渡して契約のcandidatesを呼びます]
#   引数: [
#     kind: itemかskill（String）
#     id: 道具か特技のID（String）
#     document: 所持品文書（Dictionary）
#   ]
#   戻り値: [result: 一致したイベントの配列（Array）]
# }
func _candidates(kind: String, id: String, document: Dictionary) -> Array:
	return Contract.candidates(session.world, session.x, session.y, kind, id, document.get("claimed_events", {}))


# {
#   責務: [_choose: 一致した仕掛けのうち、定義が正しい最初の1件を選びます]
#   処理: [
#     1: 順に検査し、一度きりで記録キーが作れないものは不正にします
#     2: 正しいものがあればそれを返し、無ければ最初の理由を返します
#   ]
#   引数: [events: 一致したイベントの配列（Array）]
#   戻り値: [result: 成功時はok・event・plan、失敗時はokとmessage（Dictionary）]
# }
func _choose(events: Array) -> Dictionary:
	var reason := ""
	for event: Dictionary in events:
		var plan: Dictionary = Contract.parse(event, item_names)
		if plan["ok"] and plan["once"] and Contract.claim_key(session.world, event).is_empty():
			plan = {"ok": false, "message": "一度きりの仕掛けにはidが必要です。"}
		if plan["ok"]:
			return {"ok": true, "event": event, "plan": plan}
		if reason.is_empty():
			reason = BROKEN_PREFIX + str(plan["message"])
	return {"ok": false, "message": reason}


# {
#   責務: [_apply: 仕掛けの効果（道具の消費・報酬・終わった記録）を1回の保存にして、結果を返します]
#   処理: [
#     1: 消費も報酬も記録も無ければ、何も書かずに結果の文を返します
#     2: 頼みごとと同じ形にして、Inventory.complete_requestで1回だけ保存します
#     3: 記録が先にあって何も書かなかった場合は、失敗として返します
#   ]
#   引数: [
#     event: 選んだイベント（Dictionary）
#     plan: 契約で検査した結果（Dictionary）
#   ]
#   戻り値: [result: 成功時はmatched・ok・message・gained、失敗時はmatched・ok・message（Dictionary）]
# }
func _apply(event: Dictionary, plan: Dictionary) -> Dictionary:
	var request := {"needs": [], "items": [], "gold": 0}
	if plan["consume"]:
		request["needs"].append({"item_id": plan["required_id"], "quantity": 1})
	if not str(plan["item"]).is_empty():
		request["items"].append({"item_id": plan["item"], "quantity": plan["quantity"]})
	var gained: Array = []
	if not request["needs"].is_empty() or not request["items"].is_empty() or plan["once"]:
		var written: Dictionary = inventory.complete_request(request, Contract.claim_key(session.world, event), plan["once"])
		if not written["ok"]:
			return _failure(true, "仕掛けを動かせませんでした: " + str(written.get("message", "")))
		if not written["claimed"]:
			return _failure(true, "この仕掛けはもう終わっています。")
		gained = written["gained"]
	return {"matched": true, "ok": true, "message": plan["message"], "gained": gained, "gold_gained": 0}


# {
#   責務: [_failure: 動かせなかった結果を作ります]
#   処理: [1: ok=falseと理由をまとめます]
#   引数: [
#     matched: 一致する仕掛けがあったか（bool）
#     message: 利用者へ出す理由（String）
#   ]
#   戻り値: [result: matched・ok=false・messageを持つ辞書（Dictionary）]
# }
func _failure(matched: bool, message: String) -> Dictionary:
	return {"matched": matched, "ok": false, "message": message}
