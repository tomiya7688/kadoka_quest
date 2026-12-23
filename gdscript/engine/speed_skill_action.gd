# {
#   責務: [speed_skill_action: 最新予約・習得・MP・生存対象を検証し、速度強化スキルを単一予約で一度だけ実行します]
#   フィールド: [
#     _session: MP消費・速度付与・行動予約の更新を委譲する戦闘Session（RefCounted）
#     _context: 開始時の習得・許可装備・定義を保持する独立辞書（Dictionary）
#     _bound_roll: 直近の行動票へ最初に有効だった期間抽選値の保持。{ticket_key, roll}または空（Dictionary）
#   ]
# }
extends RefCounted
const Context = preload("res://engine/heal_skill_context.gd")
const Quote = preload("res://engine/speed_buff_contract.gd")
const Order = preload("res://engine/turn_order.gd")
const REQUEST_FIELDS := ["ticket", "skill_id"]
var _session: RefCounted
var _context: Dictionary = {}
var _bound_roll: Dictionary = {}


# {
#   責務: [_init: MP消費・速度付与・予約更新の委譲先となるSessionの参照を保持します]
#   処理: [1: 資源を複製せず、所有者の参照だけを設定します]
#   引数: [session: 戦闘資源・速度・行動予約を所有するbattle_session.gd（RefCounted）]
#   戻り値: [result: なし（void）。開始情報はstartで設定します]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 満HP/MPかつ速度設定済みのSessionと一致する習得・許可装備・速度強化定義を一度だけ設定します]
#   処理: [
#     1: 開始前・再設定でないこと・速度保持済みであることを確認します
#     2: 共用の開始情報検証を行い、数値資源がSessionと一致する場合だけ独立保持します
#   ]
#   引数: [
#     teams: 満HP/MPのsnapshot・skill_ids・equipmentを持つ両陣営（Variant）
#     skills: 正規スキル一覧または同形式のMOD一覧（Variant）
#   ]
#   戻り値: [result: 設定成功、またはSessionと既存情報を保持した理由付き拒否（Dictionary）]
# }
func start(teams: Variant, skills: Variant) -> Dictionary:
	if not _context.is_empty():
		return _reject("already_initialized")
	var current: Dictionary = _session.snapshot()
	if current["phase"] != "between_rounds" or current["round"] != 0:
		return _reject("session_not_fresh")
	if _session.speeds().is_empty():
		return _reject("speed_not_configured")
	var checked := Context.prepare(teams, skills)
	if not checked["ok"]:
		return checked
	if checked["snapshots"] != current["teams"]:
		return _reject("speed_context_mismatch")
	_context = checked["context"]
	return {"ok": true, "scope": "explicit_speed_skill_only"}


# {
#   責務: [resolve: 速度強化を検証し、単一予約取得・MP消費・対象への速度付与・完了を同期実行します]
#   処理: [
#     1: 予約取得前に要求・習得・期間抽選値・MP・対象を検証し、行動不能ならSessionへ取消を委譲します
#     2: 取得した予約のMPを払い、選んだ対象へ倍率と抽選済み期間を一度付与します
#     3: 予約を完了し、独立した結果を返します
#   ]
#   引数: [request: ticketとskill_id、範囲期間のときだけ必須のduration_rollを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・対象・期間・速度snapshot、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	# 不正要求・MP不足では予約を取得せず、同じ予約による別行動を可能にします。
	var checked := _validate(request)
	if not checked["ok"]:
		return checked
	# 検証からfinishまでawait・callbackを挟まず、外部更新による部分適用を許しません。
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var numbers: Dictionary = checked["numbers"]
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], numbers["mp_cost"])
	if not paid["ok"]:
		return _reject("action_payment_failed")
	var applied: Dictionary = _session.apply_speed_multiplier(
		request["ticket"], checked["target"], {"multiplier": numbers["multiplier"], "duration": checked["duration"]}
	)
	if not applied["ok"]:
		return _reject("action_application_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"scope": "explicit_speed_skill_only",
		"ticket": request["ticket"].duplicate(true),
		"target": checked["target"].duplicate(true),
		"numbers": numbers,
		"duration": checked["duration"],
		"spent_mp": paid["spent"],
		"speed": applied["snapshot"],
		"session": finished["session"]
	}


# {
#   責務: [_validate: 最新予約・習得・期間抽選値・MP・対象を検証し、実行に必要な値を求めます]
#   処理: [
#     1: 要求形式・提示中予約・習得済み定義を確認し、行動不能なら取消候補として成功を返します
#     2: 範囲期間の抽選値を行動票ごとに一度だけ保持し、期間を選びます
#     3: 最新MPで予測し、対象方針から最新の生存友軍を選びます
#   ]
#   引数: [request: ticket/skill_idと任意duration_rollの要求（Variant）]
#   戻り値: [result: numbers/duration/target、資源を使わない行動取消候補、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary:
		return _reject("invalid_speed_skill_request")
	for field in request:
		if field not in REQUEST_FIELDS and field != "duration_roll":
			return _reject("invalid_speed_skill_request")
	for field in REQUEST_FIELDS:
		if not request.has(field):
			return _reject("invalid_speed_skill_request")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	# 行動者の死亡・逃走・敵なしはMP不足に置き換えず、予約取消の条件として扱います。
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	var rolled := _choose_duration(request, selected["duration"])
	if not rolled["ok"]:
		return rolled
	var teams: Dictionary = _session.snapshot()["teams"]
	var caster := _member(teams[actor["side"]], actor["id"])
	var numbers := Quote.quote_buff(selected["skill"], {"current_mp": caster["mp"]})
	if not numbers["ok"]:
		return numbers
	var target := _select_target(selected["target_policy"], actor, teams[actor["side"]])
	if target.is_empty():
		return _reject("target_missing")
	return {"ok": true, "numbers": numbers, "duration": rolled["duration"], "target": target}


# {
#   責務: [_choose_duration: 期間条件と明示抽選値から一期間を選び、範囲期間の抽選値を行動票ごとに一度だけ保持します]
#   処理: [
#     1: 同じ行動票で保持済みの抽選値と、要求の抽選値の矛盾を拒否します
#     2: 保持済み、または要求の抽選値で期間選択を純粋契約へ委譲します
#     3: 範囲期間の選択に成功した抽選値を、後続検証が失敗しても保持します
#   ]
#   引数: [
#     request: ticketと任意duration_rollを持つ検証済み形式の要求（Dictionary）
#     condition: 定義から得た抽選前の期間条件（Dictionary）
#   ]
#   戻り値: [result: ok=trueと選択期間（null=無期限）、または抽選値の不正/矛盾の拒否（Dictionary）]
# }
func _choose_duration(request: Dictionary, condition: Dictionary) -> Dictionary:
	# 乱数は生成せず、乱数所有者が一回だけ引いた値を再送でも引き直させません。
	var key := _ticket_key(request["ticket"])
	var choose_request := {}
	if request.has("duration_roll"):
		choose_request["duration_roll"] = request["duration_roll"]
	var bound: bool = condition.get("mode") == "range" and _bound_roll.get("ticket_key") == key
	if bound:
		if request.has("duration_roll"):
			var again := Quote.choose_duration(condition, choose_request)
			if not again["ok"]:
				return again
			if again["duration"] != _bound_roll["duration"]:
				return _reject("duration_roll_conflict")
		choose_request = {"duration_roll": _bound_roll["duration"]}
	var chosen := Quote.choose_duration(condition, choose_request)
	if not chosen["ok"]:
		return chosen
	if chosen["mode"] == "range" and not bound:
		_bound_roll = {"ticket_key": key, "duration": chosen["duration"]}
	return {"ok": true, "duration": chosen["duration"]}


# {
#   責務: [_select_target: 対象方針に従い、最新の生存友軍から速度付与先を選びます]
#   処理: [
#     1: selfは行動者を返します
#     2: lowest_speed_multiplierは生存者のうち現在倍率が最小の最初の個体を返します（Pythonのminと同じ同値順）
#   ]
#   引数: [
#     policy: 純粋契約が返した対象方針（String）
#     actor: 行動者のsideとid（Dictionary）
#     team: 行動者陣営の最新Sessionコピーの参加者列（Array）
#   ]
#   戻り値: [result: 対象のside/id、または生存友軍がない場合の空辞書（Dictionary）]
# }
func _select_target(policy: String, actor: Dictionary, team: Array) -> Dictionary:
	if policy == "self":
		return {"side": actor["side"], "id": actor["id"]}
	var speeds: Dictionary = _session.speeds()["teams"][actor["side"]]
	var best: Dictionary = {}
	var best_multiplier := 0.0
	for member: Dictionary in team:
		if not member["alive"]:
			continue
		var id: String = member["identity"]["id"]
		var multiplier: float = speeds[id]["speed_multiplier"]
		# 厳密な小なりだけで更新し、同値では先頭の個体を残します。
		if best.is_empty() or multiplier < best_multiplier:
			best = {"side": actor["side"], "id": id}
			best_multiplier = multiplier
	return best


# {
#   責務: [_ticket_key: JSONのfloat票と内部int票を同一視する行動票の比較用文字列を作ります]
#   処理: [1: round・slot・行動者を整数と文字列へ正規化して連結します]
#   引数: [ticket: inspect_ticketを通過した行動票（Dictionary）]
#   戻り値: [result: 行動票の比較用キー（String）]
# }
func _ticket_key(ticket: Dictionary) -> String:
	return "%d:%d:%s:%s" % [int(ticket["round"]), int(ticket["slot"]), ticket["actor"]["side"], ticket["actor"]["id"]]


# {
#   責務: [_member: 陣営の参加者列から指定IDの最新戦闘資源を取り出します]
#   処理: [1: 各個体のIDを照合し、一致する資源を返します]
#   引数: [
#     team: 最新Sessionコピーの片陣営の参加者列（Array）
#     id: 同じ陣営内で検索する個体ID（String）
#   ]
#   戻り値: [result: 一致する個体資源、または対象がない場合の空辞書（Dictionary）]
# }
func _member(team: Array, id: String) -> Dictionary:
	for member: Dictionary in team:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_reject: 速度強化行動の失敗を、成功と区別できる理由付き辞書へ変換します]
#   処理: [1: ok=falseと拒否理由を返します]
#   引数: [reason: 開始情報・要求・内部適用を拒否した具体的理由（String）]
#   戻り値: [result: ok=falseとreasonを持つ辞書（Dictionary）]
# }
func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


# {
#   責務: [select_skill: 開始時の速度強化の検証済み情報から、特技を読み取りだけで選びます]
#   処理: [
#     1: 未開始なら理由付きで拒否します
#     2: 速度強化の選択規則を呼び、その結果をそのまま返します。Session・MP・乱数・予約は使いません
#   ]
#   引数: [
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     skill_id: 選ぶ特技のid（Variant）
#   ]
#   戻り値: [result: 検証済みの特技と期間の条件、または理由付きの拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	return Context.select_speed_buff(_context, actor, skill_id)
