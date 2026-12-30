# {
#   責務: [battle_session_application: 保存個体からの戦闘準備と明示された行動要求を担当モジュールへ委譲し、戦闘Sessionと行動処理の参照を保持します]
#   フィールド: [
#     _preparation: 保存個体の戦闘用再構築と行動順計画を行うturn_preparation.gdの準備処理（RefCounted）
#     _repository: 種族・装備・スキルなどの正規データの取得を委譲するリポジトリ（RefCounted）
#     _session: 戦闘中のHP/MP・行動予約・物理防御と専用開始の状態/速度を所有するbattle_session.gd（RefCounted）
#     _attack: battle_session.gdの戦闘状態へ通常攻撃の結果を反映するnormal_attack_action.gdの行動処理（RefCounted）
#     _defend: battle_session.gdの戦闘状態へ基本ぼうぎょの倍率を反映するbasic_defend_action.gdの行動処理（RefCounted）
#     _physical: battle_session.gdの戦闘状態へMP付き単体物理スキルの結果を反映するphysical_skill_action.gdの行動処理（RefCounted）
#     _magic: 戦闘状態へMP付き単体魔法の結果を反映するmagic_skill_action.gdの行動処理（RefCounted）
#     _breath: 戦闘状態へ敵全体ブレス系スキルの結果を反映するbreath_skill_action.gdの行動処理（RefCounted）
#     _self_magic: 敵への魔法効果と術者のHP代償を反映する、自傷専用設定のmagic_skill_action.gd（RefCounted）
#     _drain_magic: 敵HP効果・敵MP喪失・術者MP回復を反映する、吸MP専用設定のmagic_skill_action.gd（RefCounted）
#     _mp_damage: 戦闘状態へHPダメージや吸収を伴わない単体MP妨害を反映するmp_damage_skill_action.gdの行動処理（RefCounted）
#     _heal: 生存する味方1体のHP回復と術者MP消費を同じSessionへ反映するheal_skill_action.gd（RefCounted）
#     _status_physical: 状態付き開始時だけ設定し、付与付き物理の実行と非消費検査を委譲する行動処理（RefCounted）
#     _status_magic: 状態付き開始時だけ設定し、付与付き単体魔法の実行と非消費検査を委譲する行動処理（RefCounted）
#     _cure_heal: 専用開始時だけ構築する、HP回復/MP消費と一件治療の共用行動処理（RefCounted）
#     _speed_skill: 状態付き開始時だけ構築する、速度強化スキルの実行を委譲する行動処理（RefCounted）
#     _attack_boost: 全ての開始方法で構築する、攻撃力強化スキルの実行を委譲する行動処理（RefCounted）
#     _hide_in_shell: 全ての開始方法で構築する、完全防御スキルの実行を委譲する行動処理（RefCounted）
#     _draw_attacks: 全ての開始方法で構築する、標的集中防御スキルの実行を委譲する行動処理（RefCounted）
#     _status_skill: 状態付き開始時だけ構築する、状態だけを付ける特技の行動処理（RefCounted）
#     _status_turn: 状態付き開始時だけ構築する、ねむりとまひで休む番の行動処理（RefCounted）
#     _party_item: 味方の手番で生存味方全員を回復するparty_item_action.gdの行動処理（RefCounted）
#     _escape: 味方の手番で逃走を試みるescape_action.gdの行動処理（RefCounted）
#     _scout: 味方の手番で敵を仲間に誘うscout_action.gdの行動処理（RefCounted）
#     _learned: 陣営と個体idごとの覚えた順のスキルid。開始が成功した戦闘の分だけ保持します（Dictionary）
#     _skill_document: 開始に使ったスキル定義の一覧（Dictionary）
#   ]
# }
extends RefCounted
## battle_session_application.gdの呼び出し処理は、戦闘準備と明示行動を担当モジュールへ委譲し、ダメージ計算・AI選択・保存書き込みを行いません。

const Preparation = preload("res://application/turn_preparation.gd")
const StatusEffects = preload("res://engine/status_effect_contract.gd")
const Session = preload("res://engine/battle_session.gd")
const Attack = preload("res://engine/normal_attack_action.gd")
const Defend = preload("res://engine/basic_defend_action.gd")
const Physical = preload("res://engine/physical_skill_action.gd")
const Magic = preload("res://engine/magic_skill_action.gd")
const Breath = preload("res://engine/breath_skill_action.gd")
const MpDamage = preload("res://engine/mp_damage_skill_action.gd")
const StatusPhysical = preload("res://engine/status_physical_skill_action.gd")
const StatusMagic = preload("res://engine/status_magic_skill_action.gd")
const Heal = preload("res://engine/heal_skill_action.gd")
const SpeedSkill = preload("res://engine/speed_skill_action.gd")
const AttackBoost = preload("res://engine/attack_boost_action.gd")
const HideInShell = preload("res://engine/hide_in_shell_action.gd")
const DrawAttacks = preload("res://engine/draw_attacks_action.gd")
const PartyItem = preload("res://engine/party_item_action.gd")
const Escape = preload("res://engine/escape_action.gd")
const Scout = preload("res://engine/scout_action.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const StatusSkill = preload("res://engine/status_skill_action.gd")
const StatusTurn = preload("res://engine/status_turn_action.gd")
var _preparation: RefCounted
var _repository: RefCounted
var _session: RefCounted = Session.new()
var _attack: RefCounted
var _defend: RefCounted
var _physical: RefCounted
var _magic: RefCounted
var _breath: RefCounted
var _self_magic: RefCounted
var _drain_magic: RefCounted
var _mp_damage: RefCounted
var _heal: RefCounted
var _cure_heal: RefCounted
var _speed_skill: RefCounted
var _attack_boost: RefCounted
var _hide_in_shell: RefCounted
var _draw_attacks: RefCounted
var _status_physical: RefCounted
var _status_magic: RefCounted
var _status_skill: RefCounted
var _status_turn: RefCounted
var _party_item: RefCounted
var _escape: RefCounted
var _scout: RefCounted
var _learned: Dictionary = {}
var _skill_document: Dictionary = {}


# {
#   責務: [_init: 戦闘準備とスキル読込に使うデータ取得先を保持し、turn_preparation.gdの準備処理へ同じ取得先を渡します]
#   処理: [1: データ取得先の参照を保存し、保存個体を戦闘用に再構築するturn_preparation.gdの準備処理を生成します]
#   引数: [repository: 正規の種族・装備・スキル定義を取得するリポジトリ（RefCounted）]
#   戻り値: [result: なし（void）。戦闘準備の依存を設定し、戦闘は開始しません]
# }
func _init(repository: RefCounted) -> void:
	# 戦闘呼び出し処理は、戦闘準備とスキル読込で異なるデータ取得先を使わないように、リポジトリの参照を共用します。
	_repository = repository
	_preparation = Preparation.new(repository)


# {
#   責務: [start: 保存個体から独立した戦闘Sessionと行動処理を構築し、最初のラウンドを開始します]
#   処理: [
#     1: turn_preparation.gdの準備処理で参加個体を再構築し、候補のbattle_session.gdの戦闘状態へ戦闘資源を設定します
#     2: 正規スキル定義で通常攻撃・基本ぼうぎょ・MP付き物理・通常/自傷/吸MP魔法・単体HP回復・攻撃力強化・道具の行動処理を設定します
#     3: 最初のラウンドの計画が成功した場合だけ、使用するbattle_session.gdの戦闘状態と行動処理の参照を切り替えます
#   ]
#   引数: [
#     allies: 戦闘へ参加させる味方の保存個体レコード列（Variant）
#     enemies: 戦闘へ参加させる敵の個体レコード列（Variant）
#     shuffle_order: 陣営sideと個体idで表す全参加者の並べ替え候補列。敏捷性が同じ参加者の順を決めます（Variant）
#   ]
#   戻り値: [result: 成功時は準備結果preparationと戦闘状態session、失敗時は理由reasonを含む結果（Dictionary）]
# }
func start(allies: Variant, enemies: Variant, shuffle_order: Variant) -> Dictionary:
	return _start(allies, enemies, shuffle_order, null, false, null)


# {
#   責務: [start_with_statuses: 保存個体の再構築と明示初期状態付きSession・治療付き回復/付与付き物理行動の構築を調停します]
#   処理: [1: 全参加者の明示初期状態と保存個体・明示順を共用開始調停へ渡します]
#   引数: [
#     allies: 味方の保存個体レコード列（Variant）
#     enemies: 敵の保存個体レコード列（Variant）
#     shuffle_order: 生存参加者のside/id別明示順（Variant）
#     initial_statuses: 全参加者について空状態も明示するside/id別状態辞書（Variant）
#     initial_speed_multipliers: 全参加者のside/id別初期倍率。省略/nullは全員1です（Variant）
#   ]
#   戻り値: [result: 全成功後の準備/数値Sessionコピー、または未開始を保持した拒否（Dictionary）]
# }
func start_with_statuses(
	allies: Variant,
	enemies: Variant,
	shuffle_order: Variant,
	initial_statuses: Variant,
	initial_speed_multipliers: Variant = null
) -> Dictionary:
	return _start(allies, enemies, shuffle_order, initial_statuses, true, initial_speed_multipliers)


# {
#   責務: [start_for_play: 実際の遊びで使う開始入口。味方が状態や速度を使う特技を覚えていれば、状態を持つ戦闘として開始します]
#   処理: [
#     1: 味方の再構築とスキル定義の読込で、状態付きの開始が必要かを調べます
#     2: 必要なら全員の状態を空にした状態付き開始、不要なら従来の開始へ委譲します
#   ]
#   引数: [
#     allies: 味方保存個体レコード列（Variant）
#     enemies: 敵個体レコード列（Variant）
#     shuffle_order: 一ラウンド目の参加者順（Variant）
#   ]
#   戻り値: [result: 開始結果または拒否理由（Dictionary）]
# }
func start_for_play(allies: Variant, enemies: Variant, shuffle_order: Variant) -> Dictionary:
	if _session.snapshot()["phase"] != "not_started":
		return {"ok": false, "reason": "already_initialized"}
	var prepared: Dictionary = _preparation.prepare(allies, enemies, shuffle_order)
	if not prepared["ok"]:
		return prepared
	var skills: Dictionary = _repository.load_skills()
	if not skills["ok"]:
		return skills
	# 全員の状態が空で倍率が1なら、行動順と終了時ダメージは従来の開始と同じになります。
	if _needs_statuses(prepared["teams"]["allies"] + prepared["teams"]["enemies"], skills["value"]):
		return start_with_statuses(allies, enemies, shuffle_order, _empty_statuses(prepared["teams"]))
	return start(allies, enemies, shuffle_order)


# {
#   責務: [_start: 未公開の候補Sessionと全行動処理を構築し、全成功後だけ使用中の参照を切り替えます]
#   処理: [1: 再構築・区分別Session開始・各行動設定・初回ラウンドを担当へ委譲してから公開します]
#   引数: [
#     allies: 味方保存個体レコード列（Variant）
#     enemies: 敵個体レコード列（Variant）
#     shuffle_order: 初回生存者の明示順（Variant）
#     initial_statuses: 専用開始の明示状態、従来入口ではnull（Variant）
#     with_statuses: 専用入口でだけtrueに固定する構築区分（bool）
#     initial_speed_multipliers: 専用入口でSessionへ渡す初期倍率、従来入口ではnull（Variant）
#   ]
#   戻り値: [result: 準備と数値Session、または使用中の参照を変更しない拒否（Dictionary）]
# }
func _start(
	allies: Variant,
	enemies: Variant,
	shuffle_order: Variant,
	initial_statuses: Variant,
	with_statuses: bool,
	initial_speed_multipliers: Variant
) -> Dictionary:
	# 戦闘呼び出し処理は、既に開始した戦闘を新しい参加者で二重に初期化する要求を拒否します。
	if _session.snapshot()["phase"] != "not_started":
		return {"ok": false, "reason": "already_initialized"}
	var prepared: Dictionary = _preparation.prepare(allies, enemies, shuffle_order)
	if not prepared["ok"]:
		return prepared
	# 戦闘呼び出し処理は、準備失敗時に使用中の戦闘資源を部分更新しないため、候補のbattle_session.gdの戦闘状態を別に構築します。
	var candidate = Session.new()
	var started: Dictionary
	if with_statuses:
		started = candidate.start_with_statuses(
			_snapshots(prepared["teams"]["allies"]),
			_snapshots(prepared["teams"]["enemies"]),
			initial_statuses,
			initial_speed_multipliers
		)
	else:
		started = candidate.start(_snapshots(prepared["teams"]["allies"]), _snapshots(prepared["teams"]["enemies"]))
	if not started["ok"]:
		return started
	# 戦闘呼び出し処理は、スキル定義の読込をリポジトリへ委譲し、各スキルの対応範囲の検証を行動処理へ任せます。
	var skills: Dictionary = _repository.load_skills()
	if not skills["ok"]:
		return skills
	# 戦闘呼び出し処理は、各行動処理へ候補のbattle_session.gdの戦闘状態を渡し、HP・MPと行動予約識別子ticketの所有者を共通にします。
	var attack = Attack.new(candidate)
	var configured: Dictionary = attack.start(prepared["teams"], skills["value"])
	if not configured["ok"]:
		return configured
	var defend = Defend.new(candidate)
	var guarded: Dictionary = defend.start(skills["value"])
	if not guarded["ok"]:
		return guarded
	var physical = Physical.new(candidate)
	var equipped: Dictionary = physical.start(prepared["teams"], skills["value"])
	if not equipped["ok"]:
		return equipped
	# 魔法用の習得・許可装備・属性耐性も、同じ候補Sessionとの一致を確認する。
	var magic = Magic.new(candidate)
	var magical: Dictionary = magic.start(prepared["teams"], skills["value"])
	if not magical["ok"]:
		return magical
	# 敵全体のブレス系スキルも呪文とは別の行動処理として同じ候補Sessionへ接続する。
	var breath = Breath.new(candidate)
	var breathing: Dictionary = breath.start(prepared["teams"], skills["value"])
	if not breathing["ok"]:
		return breathing
	# 通常魔法と別の入口で自傷効果を扱い、資源更新の順序は共用の行動処理へ任せる。
	var self_magic = Magic.new(candidate, true)
	var self_magical: Dictionary = self_magic.start(prepared["teams"], skills["value"])
	if not self_magical["ok"]:
		return self_magical
	# 吸MP専用区分も同じ候補Sessionへ接続し、MP移転の計算・実更新を呼び出し層へ取り込みません。
	var drain_magic = Magic.new(candidate, false, true)
	var drain_magical: Dictionary = drain_magic.start(prepared["teams"], skills["value"])
	if not drain_magical["ok"]:
		return drain_magical
	# MP妨害専用区分も同じ候補Sessionへ接続し、対象MP減少だけを担当行動へ任せます。
	var mp_damage = MpDamage.new(candidate)
	var mp_damaged: Dictionary = mp_damage.start(prepared["teams"], skills["value"])
	if not mp_damaged["ok"]:
		return mp_damaged
	# 回復も同じ候補Sessionへ委譲し、呼び出し層でHP/MPを計算・更新しません。
	var heal = Heal.new(candidate)
	var healing: Dictionary = heal.start(prepared["teams"], skills["value"])
	if not healing["ok"]:
		return healing
	# 攻撃力の強化は状態や速度を使わないため、どの開始方法でも構築します。
	var attack_boost = AttackBoost.new(candidate)
	var boosting: Dictionary = attack_boost.start(prepared["teams"], skills["value"])
	if not boosting["ok"]:
		return boosting
	# 完全防御スキルも状態付き開始に依存せず、どの開始方法でも構築します。
	var hide_in_shell = HideInShell.new(candidate)
	var hiding: Dictionary = hide_in_shell.start(prepared["teams"], skills["value"])
	if not hiding["ok"]:
		return hiding
	# 標的集中防御も状態や速度を使わないため、どの開始方法でも構築します。
	var draw_attacks = DrawAttacks.new(candidate)
	var drawing: Dictionary = draw_attacks.start(prepared["teams"], skills["value"])
	if not drawing["ok"]:
		return drawing
	var cure_heal: RefCounted
	var status_physical: RefCounted
	var status_magic: RefCounted
	var speed_skill: RefCounted
	var status_skill: RefCounted
	var status_turn: RefCounted
	if with_statuses:
		# 専用入口だけが治療付き行動を構築します。通常回復の治療拒否は解除しません。
		cure_heal = Heal.new(candidate, true)
		var curing: Dictionary = cure_heal.start_cure_heal(prepared["teams"], skills["value"], initial_statuses)
		if not curing["ok"]:
			return curing
		# 付与付き物理の実行と非消費検査は、同じ候補Sessionと開始情報を使う専用行動へ委譲します。
		status_physical = StatusPhysical.new(candidate)
		var status_checked: Dictionary = status_physical.start(prepared["teams"], skills["value"], initial_statuses)
		if not status_checked["ok"]:
			return status_checked
		# 付与付き単体魔法も、同じ候補Sessionと状態所有者を使う専用行動へ委譲します。
		status_magic = StatusMagic.new(candidate)
		var status_magic_checked: Dictionary = status_magic.start(prepared["teams"], skills["value"])
		if not status_magic_checked["ok"]:
			return status_magic_checked
		# 速度強化は速度所有者を持つ状態付き開始だけで構築し、MP消費・対象選択・付与は担当行動へ任せます。
		speed_skill = SpeedSkill.new(candidate)
		var speed_checked: Dictionary = speed_skill.start(prepared["teams"], skills["value"])
		if not speed_checked["ok"]:
			return speed_checked
		status_skill = StatusSkill.new(candidate)
		var skill_checked: Dictionary = status_skill.start(prepared["teams"], skills["value"])
		if not skill_checked["ok"]:
			return skill_checked
		status_turn = StatusTurn.new(candidate)
	# 戦闘呼び出し処理は、全行動処理/検査の設定と初回ラウンドが成功してから、候補の参照を一度に公開します。
	var planned: Dictionary = candidate.begin_round(shuffle_order)
	if not planned["ok"]:
		return planned
	_session = candidate
	_attack = attack
	_defend = defend
	_physical = physical
	_magic = magic
	_breath = breath
	_self_magic = self_magic
	_drain_magic = drain_magic
	_mp_damage = mp_damage
	_heal = heal
	_cure_heal = cure_heal
	_status_physical = status_physical
	_status_magic = status_magic
	_speed_skill = speed_skill
	_attack_boost = attack_boost
	_hide_in_shell = hide_in_shell
	_draw_attacks = draw_attacks
	_status_skill = status_skill
	_status_turn = status_turn
	# 道具はスキル定義を使わないため、公開する戦闘状態だけを渡します。
	_party_item = PartyItem.new(candidate)
	_escape = Escape.new(candidate)
	_scout = Scout.new(candidate)
	_skill_document = skills["value"]
	_learned = {}
	for side: String in ["allies", "enemies"]:
		_learned[side] = {}
		for member: Dictionary in prepared["teams"][side]:
			_learned[side][member["snapshot"]["identity"]["id"]] = member["skill_ids"].duplicate()
	return {"ok": true, "preparation": prepared, "session": snapshot()}


# {
#   責務: [learned_skill_ids: 指定した個体が覚えた特技のidを、覚えた順のまま返します。戦闘で実行できるかは見ません]
#   処理: [1: 開始時に保存した陣営と個体idの覚えた順のidを複製して返します。未開始や不明な個体は空です]
#   引数: [key: 行動者のside/idを持つ辞書（Dictionary）]
#   戻り値: [result: 覚えた特技のidの配列（Array）]
# }
func learned_skill_ids(key: Dictionary) -> Array:
	return _learned.get(key.get("side"), {}).get(key.get("id"), []).duplicate()


# {
#   責務: [preview_damage: 提示中の予約で攻撃した場合の見込みダメージを、状態・MP・予約を変えずに返します]
#   処理: [
#     1: 振り分け先の行動処理へ、呼び出し側が決めた乱数の値を入れた要求を渡します
#     2: 実行時と同じ検査と数値計算の結果から、残りHPで切る前のダメージを取り出します
#   ]
#   引数: [
#     ticket: 提示中の行動予約。round・slot・actorの3キー（Dictionary）
#     skill_id: こうげきまたは特技のid（String）
#     route: 振り分け先の区分。こうげきは"attack"（String）
#     target: 対象のside/id（Dictionary）
#     roll_value: 会心と状態付与の判定に使う値（float）
#     variance: ダメージの揺らぎの値（float）
#   ]
#   戻り値: [result: ok=trueとdamage、または計算できない場合のok=false（Dictionary）]
# }
func preview_damage(
	ticket: Dictionary, skill_id: String, route: String, target: Dictionary, roll_value: float, variance: float
) -> Dictionary:
	var owners := {
		"attack": _attack,
		"physical": _physical,
		"status_physical": _status_physical,
		"magic": _magic,
		"status_magic": _status_magic,
		"self_damage_magic": _self_magic,
	}
	var owner: Variant = owners.get(route)
	if owner == null:
		return {"ok": false, "reason": "unsupported_preview"}
	var request := {"ticket": ticket, "target": target, "skill_id": skill_id, "variance": variance}
	# 会心の乱数は物理の行動だけが受け取ります。状態付与の乱数はダメージに影響しません。
	if route in ["attack", "physical", "status_physical"]:
		request["critical_roll"] = roll_value
	if route == "status_physical":
		request["status_roll"] = roll_value
	if route == "status_magic":
		request["status_roll"] = roll_value
	var checked: Dictionary = owner.preview(request)
	if not checked["ok"] or not checked.has("numbers"):
		return {"ok": false, "reason": str(checked.get("reason", "not_computable"))}
	var numbers: Dictionary = checked["numbers"]
	if route == "status_physical":
		numbers = numbers["physical"]
	elif route == "status_magic":
		numbers = numbers["magic"]
	return {"ok": true, "damage": int(numbers["damage"])}


# {
#   責務: [preview_drain_mp: 提示中の予約でMP吸収の特技を使った場合に、相手から吸えるMP量の見込みを、状態・MP・予約を変えずに返します]
#   処理: [
#     1: 吸MPの行動処理（_drain_magic）の検査を、資源を変えない予測として呼びます。予測できない場合は理由付きで返します
#     2: 予測結果のdrained_mp（敵の残MPと吸収上限の小さい方。耐性で吸えない時は0）を取り出します
#   ]
#   引数: [
#     ticket: 提示中の行動予約。round・slot・actorの3キー（Dictionary）
#     skill_id: MP吸収の特技のid（String）
#     target: 対象のside/id（Dictionary）
#     variance: ダメージの揺らぎの値（float）
#   ]
#   戻り値: [result: ok=trueとdrained_mp（吸える量、0以上の整数）、または計算できない場合のok=false（Dictionary）]
# }
func preview_drain_mp(ticket: Dictionary, skill_id: String, target: Dictionary, variance: float) -> Dictionary:
	# 吸MPの行動処理が未開始なら、見込みを計算できないものとして扱います。
	if _drain_magic == null:
		return {"ok": false, "reason": "not_initialized"}
	var request := {"ticket": ticket, "target": target, "skill_id": skill_id, "variance": variance}
	var checked: Dictionary = _drain_magic.preview(request)
	if not checked["ok"] or not checked.has("numbers"):
		return {"ok": false, "reason": str(checked.get("reason", "not_computable"))}
	return {"ok": true, "drained_mp": int(checked["numbers"]["drained_mp"])}


# {
#   責務: [preview_status: 状態だけを付ける特技の付与の見込みを、状態・MP・予約を変えずに返します]
#   処理: [1: 状態付き開始で構築した行動処理へ委譲し、未構築なら理由付きで拒否します]
#   引数: [
#     actor: 行動者のside/id（Dictionary）
#     skill_id: 特技のid（String）
#     target: 相手のside/id（Dictionary）
#   ]
#   戻り値: [result: ok=trueとapply_chance・outcome、または理由付き拒否（Dictionary）]
# }
func preview_status(actor: Dictionary, skill_id: String, target: Dictionary) -> Dictionary:
	return (
		{"ok": false, "reason": "not_initialized"}
		if _status_skill == null
		else _status_skill.preview_status(actor, skill_id, target)
	)


# {
#   責務: [preview_status_physical: 提示中の予約で付与付き物理を使った場合に、相手へ状態が付く確率を、状態・MP・予約を変えずに返します]
#   処理: [1: 付与付き物理の行動処理へ委譲し、未構築なら理由付きで拒否します]
#   引数: [
#     ticket: 提示中の行動予約。round・slot・actorの3キー（Dictionary）
#     skill_id: 付与付き物理の特技のid（String）
#     target: 相手のside/id（Dictionary）
#     roll_value: 会心の判定に使う値。付与の確率には影響しません（float）
#     variance: ダメージの揺らぎの値（float）
#   ]
#   戻り値: [result: ok=trueとapply_chance、または計算できない場合のok=false・reason（Dictionary）]
# }
func preview_status_physical(
	ticket: Dictionary, skill_id: String, target: Dictionary, roll_value: float, variance: float
) -> Dictionary:
	if _status_physical == null:
		return {"ok": false, "reason": "not_initialized"}
	var request := {
		"ticket": ticket,
		"target": target,
		"skill_id": skill_id,
		"critical_roll": roll_value,
		"variance": variance,
	}
	return _status_physical.preview_status(request)


# {
#   責務: [resolve_status_skill: 状態だけを付ける特技の検証・MP消費・付与を担当行動へ委譲します]
#   処理: [1: 状態付き開始で構築した行動へ要求を渡し、未構築ならnot_initializedを返します]
#   引数: [request: ticket・敵target・skill_id・status_rollを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・付与結果とSession、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_status_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _status_skill == null else _status_skill.resolve(request)


# {
#   責務: [blocking_status: 番の持ち主が、ねむりかまひの判定が必要かを読みます]
#   処理: [1: 状態を持たない戦闘では空文字、それ以外は担当行動の読取へ委譲します]
#   引数: [actor: 番の持ち主のside/id（Dictionary）]
#   戻り値: [result: "sleep"・"paralysis"・空文字（String）]
# }
func blocking_status(actor: Dictionary) -> String:
	return "" if _status_turn == null else _status_turn.blocking_status(actor)


# {
#   責務: [rest_turn: ねむり/まひで休む番を使い終える処理を担当行動へ委譲します]
#   処理: [1: 状態付き開始で構築した行動へ渡し、未構築ならnot_initializedを返します]
#   引数: [
#     ticket: 提示中の行動予約（Dictionary）
#     status_id: blocking_statusの結果（String）
#     wake_roll: ねむりの目覚めの判定値（float）
#   ]
#   戻り値: [result: ok・executed・woke、または理由付き拒否（Dictionary）]
# }
func rest_turn(ticket: Dictionary, status_id: String, wake_roll: float = 0.0) -> Dictionary:
	return (
		{"ok": false, "reason": "not_initialized"} if _status_turn == null else _status_turn.rest(ticket, status_id, wake_roll)
	)


# {
#   責務: [accuracy_multiplier: 行動者の状態異常から攻撃命中率倍率を返します]
#   処理: [1: 状態未設定なら1.0、設定済みならstatus_effect_contractへ委譲します]
#   引数: [actor: 行動者のside/id（Dictionary）]
#   戻り値: [result: 0以上1以下の命中率倍率（float）]
# }
func accuracy_multiplier(actor: Dictionary) -> float:
	var state: Dictionary = _session.status(actor)
	if not state["ok"]:
		return 1.0
	return StatusEffects.accuracy_multiplier(state["snapshot"]["status_effects"])


# {
#   責務: [miss_turn: 暗闇などで攻撃が外れた手番の予約を取得して完了します]
#   処理: [1: claimして実行可ならfinishし、ダメージなしで手番を進めます]
#   引数: [ticket: 提示中の行動予約（Dictionary）]
#   戻り値: [result: ok・executed・missed、または理由付き拒否（Dictionary）]
# }
func miss_turn(ticket: Dictionary) -> Dictionary:
	var claimed: Dictionary = _session.claim(ticket)
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "missed": false, "reason": claimed["reason"]}
	var finished: Dictionary = _session.finish(ticket)
	if not finished["ok"]:
		return finished
	return {"ok": true, "executed": true, "missed": true, "session": finished["session"]}


# {
#   責務: [battle_skills: 指定した個体が覚えていて、この戦闘で実行できる特技の一覧を返します]
#   処理: [
#     1: 覚えた特技をbattle_skill_menu.gdで定義だけから選別します
#     2: 振り分け先の行動処理がその戦闘で構築済みの特技だけを残し、その行動処理の選択検査を読み取りだけで呼んで、拒否される特技を外します。MP不足は検査しません
#   ]
#   引数: [key: 行動者のside/idを持つ辞書（Dictionary）]
#   戻り値: [result: 覚えた順の特技の項目。未開始や不明な個体は空（Array）]
# }
func battle_skills(key: Dictionary) -> Array:
	var learned: Array = _learned.get(key.get("side"), {}).get(key.get("id"), [])
	var actor := {"side": key.get("side"), "id": key.get("id")}
	var owners := {
		"physical": _physical,
		"magic": _magic,
		"status_magic": _status_magic,
		"breath": _breath,
		"self_damage_magic": _self_magic,
		"drain_mp": _drain_magic,
		"mp_damage": _mp_damage,
		"heal": _heal,
		"cure_heal": _cure_heal,
		"status_physical": _status_physical,
		"speed": _speed_skill,
		"attack_boost": _attack_boost,
		"hide_in_shell": _hide_in_shell,
		"draw_attacks": _draw_attacks,
		"status": _status_skill,
	}
	var entries: Array = []
	for entry: Dictionary in SkillMenu.usable(_skill_document, learned):
		var owner: Variant = owners.get(entry["route"])
		if owner == null:
			continue
		# 実行時と同じ選択の検査を呼ぶ。検査は読み取りだけで、手番・MP・乱数を使わない。
		if owner.select_skill(actor, entry["id"])["ok"]:
			entries.append(entry)
	return entries


# {
#   責務: [_needs_statuses: 味方と敵が、状態または速度を持つSessionを必要とする特技を覚えているかを調べます]
#   処理: [1: 各参加者の使える特技に、状態付き開始専用の振り分け先があるかを確認します]
#   引数: [
#     allies: 再構築済みの参加者の列（味方と敵を連結した Array）
#     document: スキル定義の一覧（Dictionary）
#   ]
#   戻り値: [result: 一人でも覚えていれば真（bool）]
# }
func _needs_statuses(allies: Array, document: Dictionary) -> bool:
	for member: Dictionary in allies:
		for entry: Dictionary in SkillMenu.usable(document, member["skill_ids"]):
			if entry["route"] in SkillMenu.STATUS_ROUTES:
				return true
	return false


# {
#   責務: [_empty_statuses: 全参加者の状態が空である初期状態の辞書を作ります]
#   処理: [1: 両陣営の個体idごとに空の配列を割り当てます]
#   引数: [teams: 再構築済みのallies/enemies（Dictionary）]
#   戻り値: [result: 陣営と個体idごとの空配列（Dictionary）]
# }
func _empty_statuses(teams: Dictionary) -> Dictionary:
	var statuses := {"allies": {}, "enemies": {}}
	for side: String in statuses:
		for member: Dictionary in teams[side]:
			statuses[side][member["snapshot"]["identity"]["id"]] = []
	return statuses


# {
#   責務: [begin_round: 所有資源を保持した次ラウンドの開始をSessionへ委譲し、状態付き開始では最新状態の速度補正を使います]
#   処理: [1: battle_session.gdの戦闘状態へ参加者の並べ替え候補列を渡し、行動順計画または拒否結果を返します]
#   引数: [shuffle_order: 陣営sideと個体idで表す全参加者の並べ替え候補列。敏捷性が同じ参加者の順を決めます（Variant）]
#   戻り値: [result: battle_session.gdの戦闘状態が返す計画・状態・停止判定、または開始を拒否した理由を含む結果（Dictionary）]
# }
func begin_round(shuffle_order: Variant) -> Dictionary:
	return _session.begin_round(shuffle_order)


# {
#   責務: [next_actor: 次の生存行動者の予約をbattle_session.gdの戦闘状態へ依頼します。予約の取得だけでは行動を実行しません]
#   処理: [1: battle_session.gdの戦闘状態へ行動者の取得を委譲し、予約済みの行動またはラウンド終端を返します]
#   引数: []
#   戻り値: [result: 行動者の予約pendingと状態status、または未初期化の拒否。取得だけではcan_executeはfalseです（Dictionary）]
# }
func next_actor() -> Dictionary:
	return _session.next_actor()


# {
#   責務: [apply_end_turn_status: 終了時状態ダメージの一回分の適用をbattle_session.gdの戦闘状態へ委譲します]
#   処理: [1: 個体のside・idを渡し、通常終了したラウンドで未適用なら出血ダメージを適用させ、結果または拒否理由を返します]
#   引数: [key: 対象のside/idだけの辞書（Variant）]
#   戻り値: [result: 適用結果、対象外の通知、または拒否理由を含む結果（Dictionary）]
# }
func apply_end_turn_status(key: Variant) -> Dictionary:
	return _session.apply_end_turn_status(key)


# {
#   責務: [resolve_normal_attack: 明示された通常攻撃要求の検証とHPへの反映をnormal_attack_action.gdの行動処理へ委譲します]
#   処理: [1: 初期化済みのnormal_attack_action.gdの行動処理へ要求を渡し、未初期化なら理由not_initializedを返します]
#   引数: [request: 通常攻撃の行動予約識別子ticket・対象・スキルID・会心判定値・威力の乱数を含む要求（Variant）]
#   戻り値: [result: normal_attack_action.gdの行動処理の実行結果または未初期化の拒否結果（Dictionary）]
# }
func resolve_normal_attack(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _attack == null else _attack.resolve(request)


# {
#   責務: [resolve_basic_defend: 明示された基本ぼうぎょ要求の検証と防御倍率の設定をbasic_defend_action.gdの行動処理へ委譲します]
#   処理: [1: 初期化済みのbasic_defend_action.gdの行動処理へ要求を渡し、未初期化なら理由not_initializedを返します]
#   引数: [request: 行動予約識別子ticketとスキルID skill_id=defendを含む基本ぼうぎょ要求（Variant）]
#   戻り値: [result: basic_defend_action.gdの行動処理の実行結果または未初期化の拒否結果（Dictionary）]
# }
func resolve_basic_defend(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _defend == null else _defend.resolve(request)


# {
#   責務: [inspect_party_item: 所持品を消費する前の、道具を使える予約と行動者の検査を行動処理へ委譲します]
#   処理: [1: 初期化済みのparty_item_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticketだけを持つ道具の要求（Variant）]
#   戻り値: [result: 何も消費しない検査結果または理由付き拒否（Dictionary）]
# }
func inspect_party_item(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _party_item == null else _party_item.inspect(request)


# {
#   責務: [resolve_party_item: 生存味方全員の回復と手番の完了を行動処理へ委譲します。所持品の消費と保存はしません]
#   処理: [1: 初期化済みのparty_item_action.gdへ要求と回復割合を渡し、未初期化なら拒否します]
#   引数: [
#     request: ticketだけを持つ道具の要求（Variant）
#     heal_rate: 最大HPに掛ける回復割合（float）
#   ]
#   戻り値: [result: 回復の結果とSession、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_party_item(request: Variant, heal_rate: float) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _party_item == null else _party_item.resolve(request, heal_rate)


# {
#   責務: [resolve_fruit: 果物の好みに応じた味方1体の回復と手番の完了を行動処理へ委譲します。所持品の消費と保存はしません]
#   処理: [1: 初期化済みのparty_item_action.gdへ要求と果物カタログを渡し、未初期化なら拒否します]
#   引数: [
#     request: ticket・item_id・target_idだけを持つ果物の要求（Variant）
#     items: 検証済みの果物カタログのitems辞書（Dictionary）
#   ]
#   戻り値: [result: 回復の結果とSession、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_fruit(request: Variant, items: Dictionary) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _party_item == null else _party_item.resolve_fruit(request, items)


# {
#   責務: [inspect_escape: 乱数を使う前の、逃げられる予約と行動者の検査を行動処理へ委譲します]
#   処理: [1: 初期化済みのescape_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticketを持つ逃走の要求（Variant）]
#   戻り値: [result: 何も消費しない検査結果または理由付き拒否（Dictionary）]
# }
func inspect_escape(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _escape == null else _escape.inspect(request)


# {
#   責務: [resolve_escape: 逃走の成否判定と手番の完了を行動処理へ委譲します]
#   処理: [1: 初期化済みのescape_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticketと、0以上1未満の乱数値rollを持つ逃走の要求（Variant）]
#   戻り値: [result: escapedとsession、または理由付き拒否（Dictionary）]
# }
func resolve_escape(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _escape == null else _escape.resolve(request)


# {
#   責務: [can_scout: 今の戦闘に誘える敵がいるかを返します]
#   処理: [1: snapshotと種族の設定をscout_actionの対象選びへ渡します]
#   引数: [recruits: 種族idからrecruit設定への辞書（Dictionary）]
#   戻り値: [result: 誘える敵がいれば真（bool）]
# }
func can_scout(recruits: Dictionary) -> bool:
	return _scout != null and not Scout.target(_session.snapshot(), recruits).is_empty()


# {
#   責務: [inspect_scout: 乱数を使う前の、スカウトできる予約と対象の検査を行動処理へ委譲します]
#   処理: [1: 開始前は拒否し、開始後はscout_actionの検査へ渡します]
#   引数: [
#     request: ticketを持つ要求（Variant）
#     recruits: 種族idからrecruit設定への辞書（Dictionary）
#   ]
#   戻り値: [result: ok・target_id・rate、または理由付き拒否（Dictionary）]
# }
func inspect_scout(request: Variant, recruits: Dictionary) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _scout == null else _scout.inspect(request, recruits)


# {
#   責務: [resolve_scout: スカウトの成否判定と手番の完了を行動処理へ委譲します]
#   処理: [1: 開始前は拒否し、開始後はscout_actionの解決へ渡します]
#   引数: [
#     request: ticketとrollを持つ要求（Variant）
#     recruits: 種族idからrecruit設定への辞書（Dictionary）
#   ]
#   戻り値: [result: 行動の結果、または理由付き拒否（Dictionary）]
# }
func resolve_scout(request: Variant, recruits: Dictionary) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _scout == null else _scout.resolve(request, recruits)


# {
#   責務: [effects: battle_session.gdの戦闘状態が保持する基本ぼうぎょの物理防御倍率を、戦闘資源とは別の辞書として取得します]
#   処理: [1: battle_session.gdの戦闘状態へ両陣営の個体別防御倍率のコピー取得を委譲します]
#   引数: []
#   戻り値: [result: 個体別倍率のコピーteamsと、基本防御限定を示すscope=basic_guard_onlyを含む辞書（Dictionary）]
# }
func effects() -> Dictionary:
	return _session.effects()


# {
#   責務: [resolve_physical_skill: 明示されたMP付き単体物理スキル要求の検証・MP消費・HPへの反映をphysical_skill_action.gdの行動処理へ委譲します]
#   処理: [1: 初期化済みのphysical_skill_action.gdの行動処理へ要求を渡し、未初期化なら理由not_initializedを返します]
#   引数: [request: 行動予約識別子ticket・対象target・スキルID skill_id・会心判定値critical_roll・威力の乱数varianceを含む要求（Variant）]
#   戻り値: [result: physical_skill_action.gdの行動処理の実行結果または未初期化の拒否結果（Dictionary）]
# }
func resolve_physical_skill(request: Variant) -> Dictionary:
	# battle_session_application.gdの呼び出し処理ではダメージ計算や行動権判定を重複実装せず、physical_skill_action.gdの行動処理へ委譲します。
	return {"ok": false, "reason": "not_initialized"} if _physical == null else _physical.resolve(request)


# {
#   責務: [resolve_magic_skill: 明示された単体魔法の検証・MP消費・HP変化を魔法行動処理へ委譲します]
#   処理: [1: 初期化済みのmagic_skill_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticket・敵target・skill_id・varianceの4キーを持つ要求（Variant）]
#   戻り値: [result: 魔法行動の適用結果または未初期化の拒否（Dictionary）]
# }
func resolve_magic_skill(request: Variant) -> Dictionary:
	# 呼び出し処理は数値・習得判定を重複実装せず、単体魔法の担当へ委譲する。
	return {"ok": false, "reason": "not_initialized"} if _magic == null else _magic.resolve(request)


# {
#   責務: [resolve_status_magic_skill: 明示された付与付き単体魔法の検証・MP消費・HP効果・状態付与を専用行動処理へ委譲します]
#   処理: [1: 初期化済みのstatus_magic_skill_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticket・敵target・skill_id・varianceと任意status_rollを持つ要求（Variant）]
#   戻り値: [result: 付与付き単体魔法の適用結果または未初期化の拒否（Dictionary）]
# }
func resolve_status_magic_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _status_magic == null else _status_magic.resolve(request)


# {
#   責務: [resolve_breath_skill: 明示された敵全体ブレス系スキルの検証・MP消費・各対象HP変化をブレス行動処理へ委譲します]
#   処理: [1: 初期化済みのbreath_skill_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticket・skill_id・varianceの3キーを持つ要求（Variant）]
#   戻り値: [result: ブレス行動の適用結果または未初期化の拒否（Dictionary）]
# }
func resolve_breath_skill(request: Variant) -> Dictionary:
	# 呼び出し処理は数値・対象列挙を重複実装せず、ブレス系の担当へ委譲する。
	return {"ok": false, "reason": "not_initialized"} if _breath == null else _breath.resolve(request)


# {
#   責務: [resolve_self_damage_magic_skill: 自傷付き単体魔法の検証・MP消費・敵と術者のHP変化を行動処理へ委譲します]
#   処理: [1: 自傷専用設定のmagic_skill_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticket・敵target・skill_id・varianceの4キーを持つ自傷魔法要求（Variant）]
#   戻り値: [result: 自傷魔法の適用結果または理由付き拒否（Dictionary）]
# }
func resolve_self_damage_magic_skill(request: Variant) -> Dictionary:
	# 呼び出し処理はHP代償を計算・更新せず、共用の魔法行動処理へ委譲する。
	return {"ok": false, "reason": "not_initialized"} if _self_magic == null else _self_magic.resolve(request)


# {
#   責務: [resolve_drain_mp_skill: 吸MP魔法の予約・習得・資源の検証と敵HP/両者MP更新を、専用区分の魔法行動へ委譲します]
#   処理: [1: 吸MP専用のmagic_skill_action.gdへ要求を渡し、未初期化なら資源を変更せず拒否します]
#   引数: [request: ticket・敵target・skill_id・varianceの4キーを持つ吸MP魔法要求（Variant）]
#   戻り値: [result: 実MP消費・敵HP/MP喪失・術者MP回復の結果とSession、または理由付き拒否（Dictionary）]
# }
func resolve_drain_mp_skill(request: Variant) -> Dictionary:
	# 呼び出し層はMP移転や最大MPの制限を重複実装せず、資源を所有する戦闘処理へ委譲します。
	return {"ok": false, "reason": "not_initialized"} if _drain_magic == null else _drain_magic.resolve(request)


# {
#   責務: [resolve_mp_damage_skill: 単体MP妨害の予約・習得・資源の検証と対象MP更新を、MP妨害行動処理へ委譲します]
#   処理: [1: mp_damage_skill_action.gdへ要求を渡し、未初期化なら資源を変更せず拒否します]
#   引数: [request: ticket・敵target・skill_idの3キーを持つMP妨害要求（Variant）]
#   戻り値: [result: 実消費MP・対象MP減少量とSession、または理由付き拒否（Dictionary）]
# }
func resolve_mp_damage_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _mp_damage == null else _mp_damage.resolve(request)


# {
#   責務: [resolve_heal_skill: 明示した生存味方1体への回復要求の検証・MP支払い・HP回復を担当行動へ委譲します]
#   処理: [1: 初期化済みのheal_skill_action.gdへ要求を渡し、未初期化なら資源を変更せず拒否します]
#   引数: [request: ticket・同陣営target・skill_idの3キーだけを持つ単体HP回復要求（Variant）]
#   戻り値: [result: 実回復量・実消費MPとSessionコピー、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_heal_skill(request: Variant) -> Dictionary:
	# 呼び出し層では回復対象を自動選択せず、指定対象の検証と回復量を担当行動へ任せます。
	return {"ok": false, "reason": "not_initialized"} if _heal == null else _heal.resolve(request)


# {
#   責務: [resolve_speed_skill: 速度強化スキルの要求を検証し、MP消費・対象への速度付与・行動完了を担当行動へ委譲します]
#   処理: [1: 状態付き開始で構築した行動処理へ要求を渡し、未構築なら資源を変更せず拒否します]
#   引数: [request: ticket・skill_idと、範囲期間のときだけ必須のduration_rollを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・対象・期間・速度とSessionコピー、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_speed_skill(request: Variant) -> Dictionary:
	# 呼び出し層は対象選択や期間の抽選を行わず、乱数の所有者が渡した抽選値を担当行動へ任せます。
	return {"ok": false, "reason": "not_initialized"} if _speed_skill == null else _speed_skill.resolve(request)


# {
#   責務: [resolve_attack_boost_skill: 攻撃力強化スキルの検証・MP消費・倍率付与を担当行動へ委譲します]
#   処理: [1: 初期化済みのattack_boost_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticketとskill_idだけを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・対象・倍率とSession、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_attack_boost_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _attack_boost == null else _attack_boost.resolve(request)


# {
#   責務: [resolve_hide_in_shell_skill: 完全防御スキルの検証・MP消費・完全防御/次ターンペナルティ予約を担当行動へ委譲します]
#   処理: [1: 初期化済みのhide_in_shell_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticketとskill_idだけを持つ要求（Variant）]
#   戻り値: [result: 実行結果とSession、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve_hide_in_shell_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _hide_in_shell == null else _hide_in_shell.resolve(request)


# {
#   責務: [full_guard: 指定参加者が現在ラウンドで完全防御状態かをSessionから読み取ります]
#   処理: [1: Sessionの読取へ委譲します]
#   引数: [key: 対象のside/id（Variant）]
#   戻り値: [result: ok=trueとfull_guard、または拒否理由（Dictionary）]
# }
func full_guard(key: Variant) -> Dictionary:
	return _session.full_guard(key)


# {
#   責務: [turn_penalty: 指定参加者に現在ラウンドで適用中の一時ペナルティをSessionから読み取ります]
#   処理: [1: Sessionの読取へ委譲します]
#   引数: [key: 対象のside/id（Variant）]
#   戻り値: [result: ok=trueとpenalty辞書、または拒否理由（Dictionary）]
# }
func turn_penalty(key: Variant) -> Dictionary:
	return _session.turn_penalty(key)


# {
#   責務: [resolve_draw_attacks_skill: 標的集中防御スキルの検証・MP消費・引きつけ設定を担当行動へ委譲します]
#   処理: [1: 初期化済みのdraw_attacks_action.gdへ要求を渡し、未初期化なら拒否します]
#   引数: [request: ticketとskill_idだけを持つ要求（Variant）]
#   戻り値: [result: 実行結果/spent_mp/applied_guard/session、または理由付き拒否（Dictionary）]
# }
func resolve_draw_attacks_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _draw_attacks == null else _draw_attacks.resolve(request)


# {
#   責務: [draw_attacks: 指定参加者の標的集中状態をSessionから読み取ります]
#   処理: [1: Sessionの読取へ委譲します]
#   引数: [key: 対象のside/id（Variant）]
#   戻り値: [result: ok=true/draw_attacks、または拒否理由（Dictionary）]
# }
func draw_attacks(key: Variant) -> Dictionary:
	return _session.draw_attacks(key)


# {
#   責務: [draw_attacks_target: 指定陣営で単体攻撃を引きつけている生存個体のkeyをSessionから取得します]
#   処理: [1: Sessionの読取へ委譲します]
#   引数: [side: alliesまたはenemies（String）]
#   戻り値: [result: 対象のside/id辞書、または空辞書（Dictionary）]
# }
func draw_attacks_target(side: String) -> Dictionary:
	return _session.draw_attacks_target(side)


# {
#   責務: [attack_boosts: 全参加者の攻撃倍率の独立コピーをSessionから読み取ります]
#   処理: [1: Sessionの読取へ委譲します]
#   引数: []
#   戻り値: [result: side/id別teamsと区分、未開始なら空辞書（Dictionary）]
# }
func attack_boosts() -> Dictionary:
	return _session.attack_boosts()


# {
#   責務: [resolve_cure_heal_skill: 明示された同陣営への治療付き回復を、専用区分の共用回復行動へ委譲します]
#   処理: [1: 専用行動がなければ未初期化を返し、構築済みなら検証/実更新を担当へ渡します]
#   引数: [request: 現在ticket・同陣営target・治療付きskill_idと任意rollだけの要求（Variant）]
#   戻り値: [result: 実HP/MP/治療と独立Session/状態コピー、行動取消、または拒否（Dictionary）]
# }
func resolve_cure_heal_skill(request: Variant) -> Dictionary:
	return {"ok": false, "reason": "not_initialized"} if _cure_heal == null else _cure_heal.resolve(request)


# {
#   責務: [inspect_status_physical_skill: 付与付き物理の予約/習得/敵対象/最新資源・状態の非消費検査を担当へ委譲します]
#   処理: [1: 状態付き専用開始で設定した検査へ要求を渡し、未設定ならnot_initializedを返します]
#   引数: [request: 現在ticket・敵target・習得済みskill_idだけを持つ検査要求（Variant）]
#   戻り値: [result: 独立した非消費検査結果または拒否。実行/ダメージ/状態付与は行いません（Dictionary）]
# }
func inspect_status_physical_skill(request: Variant) -> Dictionary:
	# 呼び出し層は検査結果を行動の実行許可として保持せず、数値/状態の計算や更新も行いません。
	return {"ok": false, "reason": "not_initialized"} if _status_physical == null else _status_physical.inspect(request)


# {
#   責務: [resolve_status_physical_skill: 付与付き単体物理の予約検証・状態補正・MP/HP/状態更新を専用行動へ委譲します]
#   処理: [1: 状態付き開始で構築した行動へ要求を渡し、未設定ならnot_initializedを返します]
#   引数: [request: ticket/敵target/skill_id/critical_roll/varianceと任意status_rollを持つ行動要求（Variant）]
#   戻り値: [result: 専用行動の適用結果、行動取消、または拒否（Dictionary）]
# }
func resolve_status_physical_skill(request: Variant) -> Dictionary:
	# 呼出層はダメージや状態を計算せず、同じSessionを持つ専用行動へ渡します。
	return {"ok": false, "reason": "not_initialized"} if _status_physical == null else _status_physical.resolve(request)


# {
#   責務: [statuses: 全参加者の所有状態を数値snapshotとは別の独立コピーで取得します]
#   処理: [1: Sessionの全状態読取へ委譲します]
#   引数: []
#   戻り値: [result: side/id別teamsとbattle_status_only区分、未設定なら空辞書（Dictionary）]
# }
func statuses() -> Dictionary:
	return _session.statuses()


# {
#   責務: [speeds: 所有Sessionの全参加者の速度状態を独立コピーとして読み取ります]
#   処理: [1: Sessionの速度所有者集合の読取へ委譲します]
#   引数: []
#   戻り値: [result: side/id別teamsとscope=battle_speed_only、または未設定の空辞書（Dictionary）]
# }
func speeds() -> Dictionary:
	return _session.speeds()


# {
#   責務: [speed: 指定参加者の速度状態の読取と参加者検証を所有Sessionへ委譲します]
#   処理: [1: 指定side/idをSessionへ渡し、独立snapshotまたは拒否結果を返します]
#   引数: [key: 読み取る参加者のside/idだけの辞書（Variant）]
#   戻り値: [result: ok=true/snapshot、または未開始/未設定/不正参加者の拒否（Dictionary）]
# }
func speed(key: Variant) -> Dictionary:
	return _session.speed(key)


# {
#   責務: [status: 指定参加者の所有状態一覧を独立コピーとしてSessionから取得します]
#   処理: [1: Sessionへside/idキーを渡し、読取または拒否を返します]
#   引数: [key: 読み取る参加者のside/id（Variant）]
#   戻り値: [result: status_effectsのsnapshotまたは未設定/不正参加者の拒否（Dictionary）]
# }
func status(key: Variant) -> Dictionary:
	return _session.status(key)


# {
#   責務: [snapshot: battle_session.gdの戦闘状態が保持する戦闘状態を、内部状態と独立した辞書として取得します]
#   処理: [1: battle_session.gdの戦闘状態へラウンド・行動順・行動予約・両陣営の戦闘資源のコピー取得を委譲します]
#   引数: []
#   戻り値: [result: 戦闘段階phase・ラウンドround・行動順order・予約pending・参加者teamsなどを含む状態辞書（Dictionary）]
# }
func snapshot() -> Dictionary:
	return _session.snapshot()


# {
#   責務: [apply_initial_resources: 開始直後の味方へ、保存されていた現在HP・MPの反映をbattle_session.gdの戦闘状態へ委譲します]
#   処理: [1: 保存値の丸めと反映を戦闘状態へ渡します（HP・MPの更新はここで行いません）]
#   引数: [resources: 個体idから{hp, mp}への辞書（Dictionary）]
#   戻り値: [result: 成功ok、または戦闘状態の拒否（Dictionary）]
# }
func apply_initial_resources(resources: Dictionary) -> Dictionary:
	return _session.apply_initial_resources(resources)


# {
#   責務: [_snapshots: 準備済みの参加個体から、battle_session.gdの戦闘状態の初期化に渡す戦闘資源辞書だけを順に取り出します]
#   処理: [1: 各参加個体のsnapshotを列へ追加し、装備や習得スキルの情報を戦闘資源の列へ混在させません]
#   引数: [members: snapshot・装備・習得スキルなどを持つ準備済み参加個体の列（Array）]
#   戻り値: [result: 入力の個体順を保った戦闘資源snapshotの参照列。辞書自体はここでは複製しません（Array）]
# }
func _snapshots(members: Array) -> Array:
	# 参加者の資源抽出処理は、戦闘状態へ渡すHP・MPなどの列と、行動処理へ渡す装備・習得スキル情報を区別します。
	var snapshots: Array = []
	for member: Dictionary in members:
		snapshots.append(member["snapshot"])
	return snapshots
