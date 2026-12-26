# {
#   責務: [enemy_action: 野生の敵の番の行動を、こうげき・ぼうぎょ・覚えた特技の候補から一つ選びます。戦闘の状態や予約は変えません]
#   フィールド: []
# }
extends RefCounted
## 候補の採点は skill_choice_contract.gd に任せ、ここでは候補の集めと外す条件だけを扱います。

const Choice = preload("res://engine/skill_choice_contract.gd")
const AttackNumbers = preload("res://engine/attack_numbers.gd")
# 見込みダメージの計算に使う、乱数の幅の真ん中の値です。
const MIDDLE_ROLL := 0.5
# 1候補あたりに引く乱数の数です。balance_analysis.gd の PICKS_PER_SKILL と同じ値です。
const PICKS_PER_SKILL := 3
# 候補の外に引く乱数の数です。balance_analysis.gd の EXTRA_PICKS と同じ値です。
const EXTRA_PICKS := 2
const ATTACK := "attack"
const DEFEND := "defend"
# ダメージを与える特技の振り分け先です。これと通常攻撃以外（ぼうぎょ・回復・強化・MP吸収）は攻撃しない行動です。
const ATTACK_ROUTES := ["physical", "status_physical", "magic", "self_damage_magic"]
# 攻撃しない行動が、その番の候補に入る確率です。
const NON_ATTACK_CHANCE := 1.0 / 3.0


# {
#   責務: [is_non_attack: 行動の振り分け先が、攻撃しない行動かを判定します]
#   処理: [1: 通常攻撃でも、ダメージを与える特技の振り分け先でもなければ真を返します]
#   引数: [route: 振り分け先の区分。こうげき・ぼうぎょは"attack"・"defend"（String）]
#   戻り値: [result: 攻撃しない行動なら真（bool）]
# }
static func is_non_attack(route: String) -> bool:
	return route != ATTACK and route not in ATTACK_ROUTES


# {
#   責務: [choose: 敵の番の行動を、候補の除外の後に性格の採点で一つ選びます]
#   処理: [
#     1: 乱数を1つ引き、この番に攻撃しない行動を候補へ入れるか（3分の1）を決めます。候補に関係なく毎回引きます
#     2: こうげきと、敵が覚えた特技（ぼうぎょを含む）のうち、data/skillsに定義があり戦闘で実行できるものを集めます
#     3: MPが足りない候補、こうげきより見込みダメージが小さいか計算できない攻撃の特技（状態も付ける物理は、今の相手に状態を付けられる時だけ小さくても残す）、条件を満たさない攻撃しない行動（吸えるMPの見込みが0以下のMP吸収と、付く確率が0の状態の特技を含む）を外します
#     4: 候補数に応じた乱数（候補数×3+2）を引き、性格の採点へ渡します
#     5: 採点が選べなかった時は、こうげきを返します（乱数の数が足りるため通常は起きません）
#   ]
#   引数: [
#     state: 戦闘のsnapshot（Dictionary）
#     ticket: 提示中の敵の行動予約。round・slot・actorを使い、他のキーは無視します（Dictionary）
#     battle: 覚えた特技・強化の状態・見込みダメージを読み取るだけの戦闘の入口（RefCounted）
#     ai: 敵個体の性格の設定（Dictionary）
#     document: data/skillsの内容（Dictionary）
#     non_attack_used: この戦闘で既に攻撃しない行動を実行済みなら真（bool）。呼び出し側が戦闘ごとに数えます
#     roll: 0以上1未満の乱数を返す関数（Callable）
#   ]
#   戻り値: [result: 選んだ行動のID（String。attack・defend・特技のid）]
# }
static func choose(
	state: Dictionary,
	ticket: Dictionary,
	battle: RefCounted,
	ai: Dictionary,
	document: Dictionary,
	non_attack_used: bool,
	roll: Callable
) -> String:
	var actor: Dictionary = ticket["actor"]
	var member := _member(state, actor["side"], actor["id"])
	var definitions := _index(document)
	# 抽選の乱数は、状態によらず最初に必ず1つ引きます。引く順と数を固定するためです。
	var lottery_won := float(roll.call()) < NON_ATTACK_CHANCE
	var non_attack_allowed := lottery_won and not non_attack_used
	# 覚えた特技のうち、この戦闘で実行できるものだけを、ルートの判定と一緒に集めます。
	# ぼうぎょは覚えた特技の一覧に入っている敵だけが持ちます。こうげきは常に候補です。
	var routes := {ATTACK: ATTACK}
	var ids: Array = [ATTACK]
	# ぼうぎょは行動の振り分け先を持たないため、戦闘で実行できる一覧には出ません。覚えた一覧で別に判定します。
	if DEFEND in battle.learned_skill_ids(actor):
		routes[DEFEND] = DEFEND
		ids.append(DEFEND)
	for listed: Dictionary in battle.battle_skills(actor):
		var listed_id := str(listed["id"])
		if listed_id == DEFEND:
			continue
		routes[listed_id] = str(listed["route"])
		ids.append(listed_id)
	# 見込みは、提示中の予約と立っている先頭の相手で読み取ります。予約は3つのキーだけを渡します。
	var offered := {"round": ticket.get("round"), "slot": ticket.get("slot"), "actor": actor}
	var target := _first_opponent(state, actor["side"])
	var target_key := {"side": _other(actor["side"]), "id": str(target.get("identity", {}).get("id", ""))}
	var variance := lerpf(AttackNumbers.VARIANCE_MIN, AttackNumbers.VARIANCE_MAX, MIDDLE_ROLL)
	var attack_forecast: Dictionary = battle.preview_damage(offered, ATTACK, ATTACK, target_key, MIDDLE_ROLL, variance)
	var candidates: Array = []
	for id: String in ids:
		var definition: Dictionary = definitions.get(id, {})
		if definition.is_empty():
			continue
		var route: String = routes[id]
		if int(definition.get("mp_cost", 0)) > int(member["mp"]):
			continue
		if is_non_attack(route):
			if not non_attack_allowed or not _useful(battle, actor, member, target, route):
				continue
			# MP吸収は、相手から実際に吸える量の見込みが1以上の時だけ候補に残します。耐性で吸えない行動を外すためです。
			if route == "drain_mp" and not _drains_mp(battle, offered, id, target_key, variance):
				continue
			# 状態だけの特技は、相手がすでにその状態の時と、耐性で付かない時に外します。
			if route == "status" and not _can_afflict(battle, actor, id, target_key):
				continue
		elif route != ATTACK:
			# こうげきの見込みが出せない時は比べられないため、攻撃の特技は外します。
			var forecast: Dictionary = battle.preview_damage(offered, id, route, target_key, MIDDLE_ROLL, variance)
			if not attack_forecast["ok"] or not forecast["ok"]:
				continue
			# 状態も付ける物理は、今の相手に状態を付けられる時だけ、見込みダメージが小さくても候補に残します。
			if forecast["damage"] < attack_forecast["damage"]:
				var afflicts := route == "status_physical" and _can_afflict_physical(battle, offered, id, target_key, variance)
				if not afflicts:
					continue
		candidates.append(definition)
	# 乱数は候補数に応じた数を、採点より前に引きます。同じ乱数列なら同じ行動になります。
	var draws: Array = []
	for _draw in range(candidates.size() * PICKS_PER_SKILL + EXTRA_PICKS):
		draws.append(float(roll.call()))
	# 1対1なので、味方の不足HP割合は自分の不足HP割合と同じです（balance_analysis.gd の _act と同じ式）。
	var max_hp := float(member["stats"]["hp"])
	var max_mp := float(member["stats"]["mp"])
	var hp_ratio := float(member["hp"]) / max_hp if max_hp > 0.0 else 0.0
	var situation := {
		"hp_ratio": hp_ratio,
		"ally_missing_hp_ratio": 1.0 - hp_ratio,
		"mp_ratio": float(member["mp"]) / max_mp if max_mp > 0.0 else 0.0,
		"context_tags": [],
		"draws": draws,
	}
	var chosen: Dictionary = Choice.choose(ai, candidates, situation)
	if not chosen["ok"] or chosen["skill_id"] == null:
		return ATTACK
	return str(chosen["skill_id"])


# {
#   責務: [_useful: 攻撃しない行動が、今の戦況で使う意味があるかを判定します。抽選と回数とMP費用は見ません]
#   処理: [
#     1: 回復は、残りHPが半分以下の時だけ使えます
#     2: MP吸収は、自分のMPが半分未満で、相手のMPが1以上の時だけ使えます
#     3: 素早さ・攻撃力の強化は、既に上がっていれば使えません
#   ]
#   引数: [
#     battle: 強化の状態を読み取る戦闘の入口（RefCounted）
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     member: 行動者の戦闘snapshot（Dictionary）
#     target: 立っている先頭の相手のsnapshot。いなければ空（Dictionary）
#     route: 振り分け先の区分。ぼうぎょは"defend"（String）
#   ]
#   戻り値: [result: 候補にしてよい場合は真（bool）]
# }
static func _useful(battle: RefCounted, actor: Dictionary, member: Dictionary, target: Dictionary, route: String) -> bool:
	if route == "heal" or route == "cure_heal":
		return int(member["hp"]) * 2 <= int(member["stats"]["hp"])
	if route == "drain_mp":
		return int(member["mp"]) * 2 < int(member["stats"]["mp"]) and int(target.get("mp", 0)) >= 1
	if route == "speed":
		var speed: Dictionary = battle.speed(actor)
		if speed.get("ok", false) and float(speed["snapshot"]["speed_multiplier"]) > 1.0:
			return false
	if route == "attack_boost":
		var boosts: Dictionary = battle.attack_boosts()
		if float(boosts.get("teams", {}).get(actor["side"], {}).get(actor["id"], 1.0)) > 1.0:
			return false
	return true


# {
#   責務: [_drains_mp: MP吸収の特技が、今の相手から実際に吸えるMPの見込みが1以上かを判定します。戦闘の状態は変えません]
#   処理: [
#     1: 提示中の予約・特技・相手・揺らぎで、吸MPの見込み量を読み取り専用に求めます
#     2: 計算できない時と、吸える量が0以下の時は偽を返します
#   ]
#   引数: [
#     battle: 見込みを読み取る戦闘の入口（RefCounted）
#     offered: 提示中の予約のround・slot・actor（Dictionary）
#     skill_id: MP吸収の特技のid（String）
#     target_key: 相手のsideとid（Dictionary）
#     variance: ダメージの揺らぎの値（float）
#   ]
#   戻り値: [result: 吸える見込みが1以上なら真（bool）]
# }
static func _drains_mp(
	battle: RefCounted, offered: Dictionary, skill_id: String, target_key: Dictionary, variance: float
) -> bool:
	var forecast: Dictionary = battle.preview_drain_mp(offered, skill_id, target_key, variance)
	return forecast["ok"] and int(forecast["drained_mp"]) >= 1


# {
#   責務: [_can_afflict: 状態だけを付ける特技が、今の相手に付く見込みがあるかを判定します。戦闘の状態は変えません]
#   処理: [1: 付与の見込みを読み取り専用に求め、付く確率が0より大きい場合だけ真を返します。すでに同じ状態と耐性で効かない場合は確率0です]
#   引数: [
#     battle: 見込みを読み取る戦闘の入口（RefCounted）
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     skill_id: 特技のid（String）
#     target_key: 相手のsideとid（Dictionary）
#   ]
#   戻り値: [result: 付く見込みがあれば真（bool）]
# }
static func _can_afflict(battle: RefCounted, actor: Dictionary, skill_id: String, target_key: Dictionary) -> bool:
	var forecast: Dictionary = battle.preview_status(actor, skill_id, target_key)
	return forecast["ok"] and float(forecast["apply_chance"]) > 0.0


# {
#   責務: [_can_afflict_physical: 状態も付ける物理の特技が、今の相手に状態を付けられる見込みがあるかを判定します。戦闘の状態は変えません]
#   処理: [1: 提示中の予約・特技・相手・揺らぎで、付与の確率を読み取り専用に求め、0より大きい時だけ真を返します。計算できない時は偽です]
#   引数: [
#     battle: 見込みを読み取る戦闘の入口（RefCounted）
#     offered: 提示中の予約のround・slot・actor（Dictionary）
#     skill_id: 状態も付ける物理の特技のid（String）
#     target_key: 相手のsideとid（Dictionary）
#     variance: ダメージの揺らぎの値（float）
#   ]
#   戻り値: [result: 付く確率が0より大きければ真（bool）]
# }
static func _can_afflict_physical(
	battle: RefCounted, offered: Dictionary, skill_id: String, target_key: Dictionary, variance: float
) -> bool:
	var forecast: Dictionary = battle.preview_status_physical(offered, skill_id, target_key, MIDDLE_ROLL, variance)
	return forecast["ok"] and float(forecast["apply_chance"]) > 0.0


# {
#   責務: [_other: 相手の陣営の名前を返します]
#   処理: [1: alliesならenemies、それ以外ならalliesを返します]
#   引数: [side: 自分の陣営（String）]
#   戻り値: [result: 相手の陣営（String）]
# }
static func _other(side: String) -> String:
	return "enemies" if side == "allies" else "allies"


# {
#   責務: [_first_opponent: 立っている先頭の相手を返します。戦闘画面がこうげきの対象を選ぶ順と同じです]
#   処理: [1: 相手の一覧を順に見て、生存していて逃げていない最初の個体を返します]
#   引数: [
#     state: 戦闘のsnapshot（Dictionary）
#     side: 行動者の陣営（String）
#   ]
#   戻り値: [result: 相手の個体の辞書。いなければ空（Dictionary）]
# }
static func _first_opponent(state: Dictionary, side: String) -> Dictionary:
	for member: Dictionary in state["teams"][_other(side)]:
		if bool(member.get("alive", false)) and not bool(member.get("fled", false)):
			return member
	return {}


# {
#   責務: [_index: data/skillsの一覧をid別の索引にします]
#   処理: [1: 辞書のidを鍵に、定義を並べ替えずに入れます]
#   引数: [document: data/skillsの内容（Dictionary）]
#   戻り値: [result: idをキーとする定義の辞書（Dictionary）]
# }
static func _index(document: Dictionary) -> Dictionary:
	var index := {}
	for entry: Variant in document.get("skills", []):
		if entry is Dictionary:
			index[str(entry.get("id", ""))] = entry
	return index


# {
#   責務: [_member: 戦闘snapshotから、指定した陣営と個体idの個体を探します]
#   処理: [1: 陣営の一覧を順に見て、identityのidが一致する個体を返します]
#   引数: [
#     state: 戦闘のsnapshot（Dictionary）
#     side: 陣営（String）
#     id: 個体id（String）
#   ]
#   戻り値: [result: 個体の辞書。見つからない場合は空（Dictionary）]
# }
static func _member(state: Dictionary, side: String, id: String) -> Dictionary:
	for member: Dictionary in state["teams"][side]:
		if member["identity"]["id"] == id:
			return member
	return {}
