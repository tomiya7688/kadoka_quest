# {
#   責務: [party_item_action: 味方の手番の予約を検査し、claimから生存味方全員の回復、finishへ進めます。所持品の読み書きはしません]
#   フィールド: [_session: 資源と行動予約を所有する戦闘Session（RefCounted）]
# }
# 設計書: docs/GDScript戦闘どうぐ設計.md
extends RefCounted

const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const HEAL_RATE := 0.2
var _session: RefCounted


# {
#   責務: [_init: 戦闘Sessionへの依存を受け取ります]
#   処理: [1: Sessionの参照を保持します]
#   引数: [session: 行動予約と資源を所有する戦闘Session（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [inspect: 何も消費せずに、道具を使える予約と行動者かを検査します]
#   処理: [
#     1: ticketだけの要求か確認し、味方以外の手番を拒否します
#     2: Sessionで提示中の予約と行動者の実行可否を確認します
#   ]
#   引数: [request: ticketだけを持つ要求（Variant）]
#   戻り値: [result: 使える場合はok、それ以外はok=falseとreason（Dictionary）]
# }
func inspect(request: Variant) -> Dictionary:
	if not request is Dictionary or request.size() != 1 or not request.has("ticket"):
		return _failure("invalid_item_request")
	var checked: Dictionary = _session.inspect_ticket(request["ticket"])
	if not checked["ok"]:
		return checked
	if request["ticket"]["actor"]["side"] != "allies":
		return _failure("item_actor_not_ally")
	# 行動できない予約はclaimで取り消されるため、道具を消費する前に拒否します。
	if not checked["eligibility"]["can_act"]:
		return _failure("item_actor_cannot_act")
	return {"ok": true}


# {
#   責務: [resolve: 予約を一度だけ取得し、生存味方全員を指定の割合で回復して手番を終えます]
#   処理: [
#     1: 予約と行動者を検査して取得します
#     2: 生存味方ごとに最大HPに heal_rate を掛けた値（整数化、最低1）を回復します
#     3: 予約を完了します
#   ]
#   引数: [
#     request: ticketだけを持つ要求（Variant）
#     heal_rate: 最大HPに掛ける回復割合（float、正の値を前提とする）。既定は従来のみかんのHEAL_RATE
#   ]
#   戻り値: [result: 実行結果と個体別の実回復量とsession、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant, heal_rate: float = HEAL_RATE) -> Dictionary:
	var checked := inspect(request)
	if not checked["ok"]:
		return checked
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var healed: Array = []
	for member: Dictionary in _session.snapshot()["teams"]["allies"]:
		# HPの加算は生死を見ないため、戦闘不能の味方はここで除きます。
		if not member["alive"]:
			continue
		# 回復量は最大HPに割合を掛けて切り捨て、0になる場合でも1以上にします。
		var amount := maxi(1, int(float(member["stats"]["hp"]) * heal_rate))
		var id: String = member["identity"]["id"]
		var applied: Dictionary = _session.heal({"side": "allies", "id": id}, amount)
		if not applied["ok"]:
			return _failure("action_application_failed")
		healed.append({"id": id, "healed": applied["healed"]})
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _failure("action_finish_failed")
	return {"ok": true, "executed": true, "healed": healed, "session": finished["session"]}


# {
#   責務: [resolve_fruit: 予約を一度だけ取得し、果物・薬の回復量を味方1体へ回復して手番を終えます。所持品は消費しません]
#   処理: [
#     1: 要求のキー（ticket・item_id・target_id）と型を確認します
#     2: 予約と行動者を検査し、道具と生存中の対象を確認します
#     3: HPとMPの回復量と、対象が持つ治せる状態を求めます。どれも増えない対象は、予約を取る前に拒否します
#     4: 予約の取得、HPの回復（割合が正の時）、MPの回復（割合が正の時）、状態の治療（治せる時）、完了を順に行います
#   ]
#   引数: [
#     request: ticket・item_id・target_idだけを持つ要求（Variant）
#     items: 検証済みの果物カタログのitems辞書（Dictionary）
#   ]
#   戻り値: [result: 実行結果と対象の実回復量（healedとrestored）、治した状態の表示名（cured）とsession、または理由付き拒否（Dictionary）]
# }
func resolve_fruit(request: Variant, items: Dictionary) -> Dictionary:
	if not request is Dictionary or request.size() != 3:
		return _failure("invalid_fruit_request")
	for key: String in ["ticket", "item_id", "target_id"]:
		if not request.has(key):
			return _failure("invalid_fruit_request")
	if not request["item_id"] is String or not request["target_id"] is String:
		return _failure("invalid_fruit_request")
	var checked := inspect({"ticket": request["ticket"]})
	if not checked["ok"]:
		return checked
	var item_id: String = request["item_id"]
	var target_id: String = request["target_id"]
	if not items.has(item_id):
		return _failure("unknown_fruit")
	var target: Dictionary = {}
	for member: Dictionary in _session.snapshot()["teams"]["allies"]:
		if member["identity"]["id"] == target_id:
			target = member
			break
	if target.is_empty():
		return _failure("invalid_target")
	# HPの加算は生死を見ないため、戦闘不能の対象はここで拒否します。
	if not target["alive"]:
		return _failure("target_dead")
	# 好みは種族（species_id）で定義されているため、保存個体のid（monster_…）ではなく種族idで探します。
	var species_id := str(target["identity"]["species_id"])
	var rate: Dictionary = FruitCatalog.heal_rate_for(items, item_id, species_id)
	if not rate["ok"]:
		return _failure("unknown_fruit")
	var hp_amount := _hp_amount(target, float(rate["rate"]))
	var mp_amount := _mp_amount(target, FruitCatalog.mp_rate_for(items, item_id))
	var key := {"side": "allies", "id": target_id}
	var cure_ids: Array = FruitCatalog.cure_targets(items, item_id, _status_effects(key))
	# HPもMPも増えず、治す状態も無い対象は、予約を取得する前に拒否します。手番も道具も変わりません。
	if hp_amount <= 0 and mp_amount <= 0 and cure_ids.is_empty():
		return _failure("no_effect")
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var healed_hp := 0
	var restored_mp := 0
	var cured: Array = []
	if hp_amount > 0:
		var applied: Dictionary = _session.heal(key, hp_amount)
		if not applied["ok"]:
			return _failure("action_application_failed")
		healed_hp = int(applied["healed"])
	if mp_amount > 0:
		var restored: Dictionary = _session.restore_mp(key, mp_amount)
		if not restored["ok"]:
			return _failure("action_application_failed")
		restored_mp = int(restored["restored"])
	if not cure_ids.is_empty():
		var treated: Dictionary = _session.apply_status_cures(request["ticket"], key, cure_ids)
		if not treated["ok"]:
			return _failure("action_application_failed")
		cured = treated["cured"]
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _failure("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"healed": [{"id": target_id, "healed": healed_hp, "restored": restored_mp, "cured": cured}],
		"session": finished["session"]
	}


# {
#   責務: [_status_effects: 対象の現在の状態一覧を、独立したコピーとして返します。状態を持たない戦闘では空です]
#   処理: [
#     1: 状態の読取が成功すれば、その一覧の複製を返します
#     2: 失敗（状態を設定していない戦闘など）は空の一覧として扱います
#   ]
#   引数: [key: 読み取る味方のside/id（Dictionary）]
#   戻り値: [result: 状態一覧の複製（Array）。読めなければ空]
# }
func _status_effects(key: Dictionary) -> Array:
	var status: Dictionary = _session.status(key)
	if not status.get("ok", false):
		return []
	var effects: Array = status["snapshot"]["status_effects"]
	return effects.duplicate(true)


# {
#   責務: [_hp_amount: 対象の現在HPから、薬のHP回復を求めます。満タンか割合0なら0を返します]
#   処理: [
#     1: 割合が0以下、または現在HPが最大HP以上なら0を返します
#     2: それ以外は最大HPに割合を掛けた回復量を返します（最低1）
#   ]
#   引数: [
#     member: snapshotの味方1体（Dictionary）
#     rate: HPの回復割合（float）
#   ]
#   戻り値: [result: 回復量（int）。増えない時は0]
# }
func _hp_amount(member: Dictionary, rate: float) -> int:
	if rate <= 0.0 or int(member["hp"]) >= int(member["stats"]["hp"]):
		return 0
	return FruitCatalog.heal_amount(int(member["stats"]["hp"]), rate)


# {
#   責務: [_mp_amount: 対象の現在MPから、薬のMP回復を求めます。満タンか割合0なら0を返します]
#   処理: [
#     1: 割合が0以下、または現在MPが最大MP以上なら0を返します
#     2: それ以外は最大MPに割合を掛けた回復量を返します（最低1）
#   ]
#   引数: [
#     member: snapshotの味方1体（Dictionary）
#     rate: MPの回復割合（float）
#   ]
#   戻り値: [result: 回復量（int）。増えない時は0]
# }
func _mp_amount(member: Dictionary, rate: float) -> int:
	if rate <= 0.0 or int(member["mp"]) >= int(member["stats"]["mp"]):
		return 0
	return FruitCatalog.heal_amount(int(member["stats"]["mp"]), rate)


# {
#   責務: [_failure: 行動の拒否を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
func _failure(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
