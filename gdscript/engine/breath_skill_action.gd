# {
#   責務: [breath_skill_action: 最新予約と資源を検証し、敵全体へブレス系スキルのMP消費・個別耐性参照のHP効果を一度だけ適用します]
#   フィールド: [
#     _session: 戦闘資源と行動予約を所有するSession（RefCounted）
#     _context: 開始時の習得・装備・耐性・定義の独立情報（Dictionary）
#     REQUEST_FIELDS: resolve/previewで受け付ける必須キー一覧
#   ]
# }
extends RefCounted

const Context = preload("res://engine/magic_skill_context.gd")
const Quote = preload("res://engine/breath_skill_contract.gd")
const Numbers = preload("res://engine/stat_numbers.gd")
const REQUEST_FIELDS := ["ticket", "skill_id", "variance"]
var _session: RefCounted
var _context: Dictionary = {}


# {
#   責務: [_init: HP・MP・行動予約の更新先Sessionを保持します]
#   処理: [1: 更新先Session参照を保存します]
#   引数: [session: 戦闘資源と行動予約の所有者（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 新鮮なSessionと一致するブレス系スキル用の開始情報を一度だけ設定します]
#   処理: [1: 初期化時点・開始情報・資源の一致を確認して独立情報を保持します]
#   引数: [
#     teams: 戦闘資源・習得・許可装備・耐性を持つ両陣営（Variant）
#     skills: 正規スキル一覧（Variant）
#   ]
#   戻り値: [result: 設定成功または理由付き拒否（Dictionary）]
# }
func start(teams: Variant, skills: Variant) -> Dictionary:
	if not _context.is_empty():
		return _reject("already_initialized")
	if _session.snapshot()["phase"] != "between_rounds":
		return _reject("session_not_fresh")
	var checked := Context.prepare(teams, skills)
	if not checked["ok"]:
		return checked
	if checked["snapshots"] != _session.snapshot()["teams"]:
		return _reject("breath_context_mismatch")
	_context = checked["context"]
	return {"ok": true, "scope": "explicit_breath_skill_only"}


# {
#   責務: [resolve: ブレス系スキルのMP消費・生存敵全体へのHP効果・予約完了を同期実行します]
#   処理: [
#     1: 最新状態と要求を資源更新なしで検証し、各生存敵ごとの予測値を計算します
#     2: 予約を取得してMPを一度だけ支払います
#     3: 暗闇で外れた敵は効果量を0にし、当たった各生存敵の耐性に応じてダメージまたは吸収回復を適用し、予約を完了します
#   ]
#   引数: [request: ticket・skill_id・varianceの3キーと、暗闇の時に必須の生存敵順の判定値配列accuracy_rollsを持つ要求（Variant）]
#   戻り値: [result: 実行結果(外れた敵と、全対象が外れた行動はmissed)とSessionコピー、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	# 命中判定値は行動の要求本体と分け、本体は従来のキーだけで検査します。
	var body: Variant = request
	if request is Dictionary:
		body = request.duplicate()
		body.erase("accuracy_rolls")
	var checked := _validate(body)
	if not checked["ok"]:
		return checked
	# 判定値の不備は予約やMPを変える前に拒否します。
	var judged: Dictionary = _session.judge_accuracy(
		request["ticket"], request.get("accuracy_rolls"), checked.get("targets", []).size()
	)
	if not judged["ok"]:
		return judged
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var targets: Array = checked["targets"]
	var mp_cost := int(checked["mp_cost"])
	# 全体攻撃でもMP消費は行動1回分のみ先に支払う。
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], mp_cost)
	if not paid["ok"]:
		return _reject("action_payment_failed")
	var missed_count := 0
	for index in targets.size():
		var entry: Dictionary = targets[index]
		var target_key: Dictionary = entry["target"]
		var numbers: Dictionary = entry["numbers"]
		# 外れた対象は効果量を0にして印を付け、HPを変えません。
		if judged["missed"][index]:
			for field: String in ["damage", "dealt", "healed", "raw_damage"]:
				numbers[field] = 0
			var team: Array = _session.snapshot()["teams"][target_key["side"]]
			numbers["remaining_hp"] = _member(team, target_key["id"])["hp"]
			entry["missed"] = true
			missed_count += 1
			continue
		var applied: Dictionary
		if numbers["resistance_kind"] == "absorb":
			applied = _session.heal(target_key, numbers["recovery"])
		else:
			applied = _session.take_damage(target_key, numbers["damage"])
		if not applied["ok"]:
			return _reject("action_application_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	var result := {
		"ok": true,
		"executed": true,
		"scope": "explicit_breath_skill_only",
		"kind": "breath",
		"ticket": request["ticket"].duplicate(true),
		"targets": targets,
		"spent_mp": paid["spent"],
		"session": finished["session"],
	}
	# 全対象に外れた時だけ、行動全体を外れとして返します。
	if missed_count == targets.size():
		result["missed"] = true
	return result


# {
#   責務: [preview: ブレス系スキルを実行した場合の検査と各対象の予測数値を、状態更新なしで返します]
#   処理: [1: 実行時と同じ_validateを呼びます]
#   引数: [request: resolveと同じ形式の要求（Variant）]
#   戻り値: [result: _validateの結果（Dictionary）]
# }
func preview(request: Variant) -> Dictionary:
	return _validate(request)


# {
#   責務: [select_skill: 開始時の検証済み情報から、習得済みのブレス系スキルを読み取りだけで選びます]
#   処理: [
#     1: 初期化済み・ID形式・習得済みを確認します
#     2: breath_skill_contract.gdでkind=breathと敵全体対象を検証します
#     3: 装備の固定加算ダメージを検証して返します
#   ]
#   引数: [
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     skill_id: 選ぶ特技のid（Variant）
#   ]
#   戻り値: [result: 検証済みのskillとfixed_bonus_damage、または理由付き拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not skill_id is String or skill_id.is_empty():
		return _reject("invalid_skill_id")
	if skill_id in ["attack", "defend"]:
		return _reject("unsupported_action")
	var member: Dictionary = _context["members"][actor["side"]][actor["id"]]
	if skill_id not in member["skill_ids"]:
		return _reject("skill_not_learned")
	var selected: Dictionary = Quote.prepare(
		{"schema_version": 1, "skills": _context["definitions"].get(skill_id, [])}, skill_id
	)
	if not selected["ok"]:
		return selected
	var equipment: Dictionary = member["equipment"]
	var modifier: Variant = equipment.get("skill_modifiers", {}).get(skill_id, {})
	if not modifier is Dictionary:
		return _reject("invalid_breath_equipment")
	for field: Variant in modifier:
		if field != "power_multiplier":
			return _reject("unsupported_breath_equipment")
	var power := Numbers.float_value(modifier.get("power_multiplier", 1.0))
	var bonus := Numbers.integer_value(equipment.get("fixed_bonus_damage", 0))
	if not power["ok"] or not bonus["ok"]:
		return _reject("invalid_breath_equipment")
	return {"ok": true, "skill": selected["skill"], "fixed_bonus_damage": bonus["value"]}


# {
#   責務: [_validate: 最新予約・習得・生存敵全体・現在MPを確認し、各対象へのブレス結果を予測します]
#   処理: [
#     1: 必須キーと最新offered予約・習得スキル・揺らぎを検証します
#     2: 生存している敵全体を列挙し、対象ごとに属性耐性を参照して予測します
#   ]
#   引数: [request: 明示されたブレス行動要求（Variant）]
#   戻り値: [result: 各対象の予測配列targetsとmp_cost、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary or request.size() != REQUEST_FIELDS.size():
		return _reject("invalid_breath_request")
	for field: String in REQUEST_FIELDS:
		if not request.has(field):
			return _reject("invalid_breath_request")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	var variance := Numbers.float_value(request["variance"])
	if not variance["ok"] or variance["value"] < 0.92 or variance["value"] > 1.08:
		return _reject("invalid_variance")
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	var teams: Dictionary = _session.snapshot()["teams"]
	var attacker := _member(teams[actor["side"]], actor["id"])
	var foe_side := "enemies" if actor["side"] == "allies" else "allies"
	var living_foes: Array = []
	for foe: Dictionary in teams[foe_side]:
		if foe["alive"]:
			living_foes.append(foe)
	if living_foes.is_empty():
		return _reject("target_not_alive")
	var targets: Array = []
	for defender: Dictionary in living_foes:
		var target_id: String = defender["identity"]["id"]
		var forecast := {
			"magic": attacker["stats"]["magic"],
			"target_hp": defender["hp"],
			"target_max_hp": defender["stats"]["hp"],
			"current_mp": attacker["mp"],
			"target_resistances": _context["members"][foe_side][target_id]["resistances"],
			"variance": request["variance"],
			"fixed_bonus_damage": selected["fixed_bonus_damage"],
		}
		var numbers: Dictionary = Quote.quote_damage(selected["skill"], forecast)
		if not numbers["ok"]:
			return numbers
		var target_key := {"side": foe_side, "id": target_id}
		var full_guarded: Dictionary = _session.full_guard(target_key)
		if bool(full_guarded.get("full_guard", false)):
			# 完全防御中はブレスの全体ダメージも0にする。
			numbers["effect"] = "immune"
			numbers["damage"] = 0
			numbers["dealt"] = 0
			numbers["healed"] = 0
			numbers["remaining_hp"] = defender["hp"]
			numbers["raw_damage"] = 0
			numbers["applied_guard"] = 0.0
		targets.append({"target": target_key, "numbers": numbers})
	return {"ok": true, "targets": targets, "mp_cost": int(selected["skill"]["mp_cost"])}


# {
#   責務: [_member: 参加チーム配列から指定IDの最新戦闘資源を取り出します]
#   処理: [1: 参加個体のIDを照合し、一致した資源または空辞書を返します]
#   引数: [
#     team: 最新snapshotの参加チーム（Array）
#     id: 検索する個体ID（String）
#   ]
#   戻り値: [result: 一致した個体の資源または空辞書（Dictionary）]
# }
func _member(team: Array, id: String) -> Dictionary:
	for member: Dictionary in team:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_reject: ブレス行動の失敗理由を共通の辞書形式で返します]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreasonを持つ辞書（Dictionary）]
# }
func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
