# {
#   責務: [run_enemy_action_probe: 野生の敵が覚えた特技を、行動の選び方と戦闘の入口で実際に使えることを実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧（PackedStringArray）
#     _roll: 戦闘シーンへ渡す固定の乱数値（float）
#     _choice_roll: 敵の行動選びへ渡す固定の乱数値。3分の1未満なので、攻撃しない行動の抽選に当たります（float）
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const EnemyAction = preload("res://application/enemy_action.gd")
const AttackNumbers = preload("res://engine/attack_numbers.gd")
const Repository = preload("res://data/content_repository.gd")
const MAX_COMMANDS := 200
const AI_BODY_BASH := {"schema_version": 1, "action_preferences": {"body_bash": 5.0}}
const AI_HEAL := {"schema_version": 1, "action_preferences": {"small_heal": 5.0}}
const AI_SPEED := {"schema_version": 1, "action_preferences": {"piora": 5.0}}
const AI_BOOST := {"schema_version": 1, "action_preferences": {"focus": 5.0}}
const AI_DEFEND := {"schema_version": 1, "action_preferences": {"defend": 5.0}}
const AI_ICE := {"schema_version": 1, "action_preferences": {"ice_shard": 5.0}}
const AI_FIRE := {"schema_version": 1, "action_preferences": {"fireball": 5.0}}
const AI_DRAIN := {"schema_version": 1, "action_preferences": {"possess": 5.0}}
const AI_BUFFS := {"schema_version": 1, "action_preferences": {"piora": 5.0, "focus": 5.0}}
const AI_PARALYSIS := {"schema_version": 1, "action_preferences": {"paralysis_needle": 5.0}}

var failures: PackedStringArray = []
var _roll := 0.5
var _choice_roll := 0.1


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を順に検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [
#     1: 行動の選び方（候補の除外・抽選と回数・同じ乱数での再現）を検査します
#     2: 戦闘シーンで、特技の実行・敵自身への回復・強化の繰り返し防止・断られた時のこうげき・敗北を検査します
#     3: 失敗一覧を出力し、失敗があれば終了コード1で終わります
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_check_chooser()
	_check_attack_forecast()
	_check_non_attack_rules()
	_check_drain_mp_needs_absorb()
	_check_defend_rules()
	await _check_non_attack_once_per_battle()
	await _check_counts_only_executed()
	await _check_defend_once_per_battle()
	await _check_uses_skill()
	await _check_heal_targets_self()
	await _check_buff_not_repeated(AI_SPEED, "piora", "素早さ")
	await _check_buff_not_repeated(AI_BOOST, "focus", "攻撃力")
	await _check_rejection_falls_back()
	await _check_unlisted_skill_halts()
	await _check_defeat_after_skill()
	_check_status_physical_candidate()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待する条件（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_repository: 検査用の内容フォルダを読むRepositoryを作ります]
#   処理: [1: 環境変数の内容フォルダを使います]
#   引数: []
#   戻り値: [result: Repository（RefCounted）]
# }
func _repository() -> RefCounted:
	return Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))


# {
#   責務: [_record: 検査用の保存個体レコードを作ります]
#   処理: [1: monsterとaiを組み立てます]
#   引数: [
#     id: 個体id（String）
#     monster_name: 表示名（String）
#     species: 種族id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, monster_name: String, species: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": species,
			"name": monster_name,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_session: 味方1体と敵1体で、特技を覚えた状態の戦闘Sessionを作ります]
#   処理: [
#     1: 専用の内容フォルダからRepositoryを作り、状態を持つ戦闘として開始します
#     2: 開始に失敗したら、失敗を記録します
#   ]
#   引数: [
#     ally_level: 味方のレベル（int）
#     enemy_level: 敵のレベル（int）
#   ]
#   戻り値: [result: 開始済みのbattle_session_application（RefCounted）]
# }
func _session(ally_level: int, enemy_level: int) -> RefCounted:
	return _session_of("slime", ally_level, "slime", enemy_level)


# {
#   責務: [_session_of: 種族を指定して、味方1体と敵1体の戦闘Sessionを作ります]
#   処理: [1: 指定の種族と個体を並べ、状態を持つ戦闘として開始します]
#   引数: [
#     ally_species: 味方の種族id（String）
#     ally_level: 味方のレベル（int）
#     enemy_species: 敵の種族id（String）
#     enemy_level: 敵のレベル（int）
#   ]
#   戻り値: [result: 開始済みのbattle_session_application（RefCounted）]
# }
func _session_of(ally_species: String, ally_level: int, enemy_species: String, enemy_level: int) -> RefCounted:
	var application = SessionApplication.new(_repository())
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = application.start_for_play(
		[_record("a1", "みかた", ally_species, ally_level)], [_record("e1", "てき", enemy_species, enemy_level)], order
	)
	_check(started["ok"], "Sessionを開始できる: " + str(started.get("reason", "")))
	return application


# {
#   責務: [_enemy: snapshotから敵の個体を取り出します]
#   処理: [1: 敵陣営の先頭の個体を返します]
#   引数: [state: 戦闘snapshot（Dictionary）]
#   戻り値: [result: 敵の個体の辞書（Dictionary）]
# }
func _enemy(state: Dictionary) -> Dictionary:
	return state["teams"]["enemies"][0]


# {
#   責務: [_display: data/skillsの定義から表示名を引きます]
#   処理: [1: idが一致する定義のdisplay_nameを返します。無ければidを返します]
#   引数: [
#     document: data/skillsの内容（Dictionary）
#     id: 特技のid（String）
#   ]
#   戻り値: [result: 表示名（String）]
# }
func _display(document: Dictionary, id: String) -> String:
	for entry: Dictionary in document["skills"]:
		if entry["id"] == id:
			return str(entry["display_name"])
	return id


# {
#   責務: [_scene: 戦闘シーンを画面へ追加し、決着と停止の通知を記録します。開始はしません]
#   処理: [1: シーンを生成して親へ追加し、通知を配列へ記録します]
#   引数: [events: 通知を追記する配列（Array）]
#   戻り値: [result: 戦闘シーン（Control）]
# }
func _scene(events: Array) -> Control:
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	scene.battle_finished.connect(func(winner: String): events.append("finished:" + winner))
	scene.battle_halted.connect(func(reason: String): events.append("halted:" + reason))
	return scene


# {
#   責務: [_start_with: 敵の行動を選ぶ入口を付けて戦闘シーンを開始します]
#   処理: [
#     1: 固定のスキルidが空なら、EnemyAction.chooseで敵の行動を選びます
#     2: 固定のスキルidがあれば、敵は常にそのスキルを返します
#     3: 敵の番ごとに、攻撃しない行動を使い終えた印を記録します
#   ]
#   引数: [
#     scene: 戦闘シーン（Control）
#     session: 開始済みのSession（RefCounted）
#     ai: 敵の性格の設定（Dictionary）
#     fixed_skill: 敵が常に使うスキルid。空なら選びます（String）
#     used_flags: 敵の番ごとの使い終えた印を追記する配列（Array）
#     ignore_used: 真なら、使い終えた印を選び方へ渡しません。強化中の除外だけを確かめる時に使います（bool）
#   ]
#   戻り値: [result: 開始結果（Dictionary）]
# }
func _start_with(
	scene: Control,
	session: RefCounted,
	ai: Dictionary,
	fixed_skill: String = "",
	used_flags: Array = [],
	ignore_used: bool = false
) -> Dictionary:
	var document: Dictionary = _repository().load_skills()["value"]
	var chooser := func(state: Dictionary, ticket: Dictionary) -> String:
		used_flags.append(bool(ticket.get("non_attack_used", false)))
		if fixed_skill != "":
			return fixed_skill
		return EnemyAction.choose(
			state,
			ticket,
			session,
			ai,
			document,
			not ignore_used and bool(ticket.get("non_attack_used", false)),
			func() -> float: return _choice_roll
		)
	return scene.start(session, chooser, func() -> float: return _roll)


# {
#   責務: [_press: 画面のコマンドを押し、反映を待ちます]
#   処理: [1: 指定の番号のボタンを押し、2フレーム待ちます]
#   引数: [
#     scene: 戦闘シーン（Control）
#     index: 押すコマンドの並びの番号（0はこうげき、1はぼうぎょ）（int）
#   ]
#   戻り値: [result: 押せたか（bool）]
# }
func _press(scene: Control, index: int = 0) -> bool:
	if scene.view.command_buttons.size() <= index:
		return false
	(scene.view.command_buttons[index] as Button).pressed.emit()
	await process_frame
	await process_frame
	return true


# {
#   責務: [_enemy_ticket: 敵の番が来るまで戦闘を進め、提示中の敵の行動予約を返します]
#   処理: [1: 味方の番はぼうぎょで終え、敵の予約が提示されたら返します]
#   引数: [session: 開始済みのSession（RefCounted）]
#   戻り値: [result: 敵の行動予約。取れなければ空（Dictionary）]
# }
func _enemy_ticket(session: RefCounted) -> Dictionary:
	for _step in 4:
		var step: Dictionary = session.next_actor()
		if not step["ok"] or step.get("pending") == null:
			break
		var ticket: Dictionary = step["pending"]["ticket"]
		if ticket["actor"]["side"] == "enemies":
			return ticket
		session.resolve_basic_defend({"ticket": ticket, "skill_id": "defend"})
	_check(false, "敵の番を取れる")
	return {}


# {
#   責務: [_rolls: 最初の値と2つ目以降の値を返し、呼ばれた回数を数える乱数関数を作ります]
#   処理: [1: 呼ばれるたびに回数を足し、1回目だけfirstを返します]
#   引数: [
#     first: 1回目の値。攻撃しない行動の抽選に使われます（float）
#     calls: 呼ばれた回数を追記する配列（Array）
#   ]
#   戻り値: [result: 乱数関数（Callable）]
# }
func _rolls(first: float, calls: Array = []) -> Callable:
	return func() -> float:
		calls.append(1)
		return first if calls.size() == 1 else 0.5


# {
#   責務: [_pick: 敵の番の行動を、指定の戦況と抽選の値で一回選びます]
#   処理: [1: data/skillsを読み、EnemyAction.chooseを呼びます]
#   引数: [
#     session: 開始済みのSession（RefCounted）
#     ticket: 敵の行動予約（Dictionary）
#     state: 選び方へ渡す戦闘snapshot（Dictionary）
#     ai: 敵の性格の設定（Dictionary）
#     first: 攻撃しない行動の抽選の値（float）
#     used: 攻撃しない行動を使い終えた印（bool）
#   ]
#   戻り値: [result: 選んだ行動のid（String）]
# }
func _pick(
	session: RefCounted, ticket: Dictionary, state: Dictionary, ai: Dictionary, first: float = 0.1, used: bool = false
) -> String:
	var document: Dictionary = _repository().load_skills()["value"]
	return EnemyAction.choose(state, ticket, session, ai, document, used, _rolls(first))


# {
#   責務: [_check_chooser: 戦況だけで行動の選び方を検査します（候補の除外・同じ乱数での再現）]
#   処理: [
#     1: 同じ乱数の種なら、同じ行動を選ぶことを確認します
#     2: 好みの特技が覚えてあれば、その特技を選ぶことを確認します
#     3: MPが足りなければ、こうげきだけになることを確認します
#     4: 選んでも戦闘の状態とMPが変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_chooser() -> void:
	var session := _session(5, 10)
	var ticket := _enemy_ticket(session)
	var state: Dictionary = session.snapshot()
	var document: Dictionary = _repository().load_skills()["value"]
	var seeded := RandomNumberGenerator.new()
	seeded.seed = 4242
	var first: String = EnemyAction.choose(
		state, ticket, session, AI_BODY_BASH, document, false, func() -> float: return seeded.randf()
	)
	_check(first == "body_bash", "好みのたいあたりを選ぶ: " + first)
	seeded.seed = 4242
	var second: String = EnemyAction.choose(
		state, ticket, session, AI_BODY_BASH, document, false, func() -> float: return seeded.randf()
	)
	_check(first == second, "同じ乱数なら同じ行動を選ぶ: " + first + " / " + second)
	_check(session.snapshot() == state, "行動を選んでも戦闘の状態は変わらない")
	var no_mp: Dictionary = state.duplicate(true)
	_enemy(no_mp)["mp"] = 0
	var attack_only := _pick(session, ticket, no_mp, AI_BODY_BASH, 0.5)
	_check(attack_only == "attack", "MPが足りなければこうげきだけ: " + attack_only)


# {
#   責務: [_check_attack_forecast: こうげきより弱いか計算できない攻撃の特技を、選ばないことを確認します]
#   処理: [
#     1: 相手のスライムに効きにくい氷の特技は、好んでいても選ばないことを確認します
#     2: 弱点の火の特技は選ぶことを確認します
#     3: 予約が無く見込みを計算できない時は、攻撃の特技を選ばないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_attack_forecast() -> void:
	var session := _session(5, 10)
	var ticket := _enemy_ticket(session)
	var state: Dictionary = session.snapshot()
	var weak := _pick(session, ticket, state, AI_ICE, 0.5)
	_check(weak != "ice_shard", "こうげきより弱い特技は選ばない: " + weak)
	var strong := _pick(session, ticket, state, AI_FIRE, 0.5)
	_check(strong == "fireball", "こうげきより強い特技は選ぶ: " + strong)
	var unknown := _pick(session, {"actor": ticket["actor"]}, state, AI_BODY_BASH, 0.5)
	_check(unknown == "attack", "見込みを計算できない特技は選ばない: " + unknown)


# {
#   責務: [_check_non_attack_rules: 攻撃しない行動の抽選・回数・回復とMP吸収の条件・乱数の数を確認します]
#   処理: [
#     1: 抽選の当たり外れと使用済みの印で、回復・強化が候補に入るかを確認します
#     2: 回復はHPが半分以下の時だけ、MP吸収は自分のMPが半分未満で相手のMPがある時だけ選ぶことを確認します
#     3: こうげきだけの時も、抽選を含めて決まった数の乱数を引くことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_non_attack_rules() -> void:
	var session := _session(5, 10)
	var ticket := _enemy_ticket(session)
	var state: Dictionary = session.snapshot()
	var max_hp := int(_enemy(state)["stats"]["hp"])
	var max_mp := int(_enemy(state)["stats"]["mp"])
	var half: Dictionary = state.duplicate(true)
	_enemy(half)["hp"] = max_hp / 2
	var healed := _pick(session, ticket, half, AI_HEAL)
	_check(healed == "small_heal", "HPが半分以下なら回復を選ぶ: " + healed)
	var over: Dictionary = state.duplicate(true)
	_enemy(over)["hp"] = max_hp / 2 + 1
	var not_healed := _pick(session, ticket, over, AI_HEAL)
	_check(not_healed != "small_heal", "HPが半分より多ければ回復しない: " + not_healed)
	var missed := _pick(session, ticket, half, AI_HEAL, 0.5)
	_check(missed != "small_heal", "抽選に外れた番は回復しない: " + missed)
	var used := _pick(session, ticket, half, AI_HEAL, 0.1, true)
	_check(used != "small_heal", "攻撃しない行動を使った後は回復しない: " + used)
	var speed := _pick(session, ticket, state, AI_SPEED)
	_check(speed == "piora", "抽選に当たれば強化を選ぶ: " + speed)
	for ai: Dictionary in [AI_SPEED, AI_BOOST, AI_DEFEND]:
		var again := _pick(session, ticket, state, ai, 0.1, true)
		_check(again not in ["piora", "focus", "defend"], "攻撃しない行動を使った後は選ばない: " + again)
	var low_mp: Dictionary = state.duplicate(true)
	_enemy(low_mp)["mp"] = (max_mp - 1) / 2
	var drained := _pick(session, ticket, low_mp, AI_DRAIN)
	_check(drained == "possess", "MPが半分未満ならMP吸収を選ぶ: " + drained)
	var enough: Dictionary = state.duplicate(true)
	_enemy(enough)["mp"] = max_mp / 2 + 1
	var kept := _pick(session, ticket, enough, AI_DRAIN)
	_check(kept != "possess", "MPが半分以上ならMP吸収を選ばない: " + kept)
	var empty_target: Dictionary = low_mp.duplicate(true)
	empty_target["teams"]["allies"][0]["mp"] = 0
	var nothing := _pick(session, ticket, empty_target, AI_DRAIN)
	_check(nothing != "possess", "相手のMPが0ならMP吸収を選ばない: " + nothing)
	var no_mp: Dictionary = state.duplicate(true)
	_enemy(no_mp)["mp"] = 0
	var calls: Array = []
	var document: Dictionary = _repository().load_skills()["value"]
	EnemyAction.choose(no_mp, ticket, session, AI_HEAL, document, true, _rolls(0.1, calls))
	_check(calls.size() == 6, "こうげきだけなら抽選1回と選択5回を引く: %d" % calls.size())


# {
#   責務: [_check_drain_mp_needs_absorb: MP吸収が、相手の耐性で吸える量が0の時は候補に残らず、吸える時は選ばれることを確認します]
#   処理: [
#     1: 味方が主人公（精神無効）の戦闘で、自分のMPが半分未満・抽選に当たる番では、MP吸収を選ばないことを確認します
#     2: 同じ条件で味方が普通の耐性のスライムなら、MP吸収を選ぶことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_drain_mp_needs_absorb() -> void:
	var immune := _session_of("hero", 5, "slime", 10)
	var immune_ticket := _enemy_ticket(immune)
	var immune_state: Dictionary = immune.snapshot()
	var low_mp: Dictionary = immune_state.duplicate(true)
	_enemy(low_mp)["mp"] = (int(_enemy(low_mp)["stats"]["mp"]) - 1) / 2
	var refused := _pick(immune, immune_ticket, low_mp, AI_DRAIN, 0.1)
	_check(refused != "possess", "精神無効の相手からはMP吸収を選ばない: " + refused)
	var normal := _session_of("slime", 5, "slime", 10)
	var normal_ticket := _enemy_ticket(normal)
	var normal_state: Dictionary = normal.snapshot()
	var normal_low: Dictionary = normal_state.duplicate(true)
	_enemy(normal_low)["mp"] = (int(_enemy(normal_low)["stats"]["mp"]) - 1) / 2
	var drained := _pick(normal, normal_ticket, normal_low, AI_DRAIN, 0.1)
	_check(drained == "possess", "吸えるMPがあればMP吸収を選ぶ: " + drained)


# {
#   責務: [_check_non_attack_once_per_battle: 攻撃しない行動は、種類が違っても1戦闘で1度までであることを確認します]
#   処理: [
#     1: 素早さと攻撃力の強化を好む敵で、味方のこうげきを3回進めます
#     2: 記録の欄の敵の強化の行が、合わせて1回であることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_non_attack_once_per_battle() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 10)
	var document: Dictionary = _repository().load_skills()["value"]
	var lines := ["てきの%s。" % _display(document, "piora"), "てきの%s。" % _display(document, "focus")]
	_check(_start_with(scene, session, AI_BUFFS)["ok"], "回数の検査の戦闘シーンを開始できる")
	await process_frame
	for _press_index in 3:
		await _press(scene, 1)
	var count := 0
	for text: String in scene.log_lines:
		if text.contains(lines[0]) or text.contains(lines[1]):
			count += 1
	_check(count == 1, "攻撃しない行動は合わせて1度まで（回数 %d）" % count)
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_counts_only_executed: 使い終えた印は、実行できた攻撃しない行動だけで立つことを確認します]
#   処理: [
#     1: MPを空にした敵の強化は断られてこうげきに切り替わり、印が立たないことを確認します
#     2: 攻撃の特技では印が立たず、実行できた強化では次の番から立つことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_counts_only_executed() -> void:
	for case: Array in [["piora", true, false], ["body_bash", false, false], ["piora", false, true]]:
		var events: Array = []
		var flags: Array = []
		var scene := _scene(events)
		var session := _session(5, 10)
		if case[1]:
			var key := {"side": "enemies", "id": "e1"}
			session._session.pay_mp(key, int(_enemy(session.snapshot())["mp"]))
		_check(_start_with(scene, session, AI_BODY_BASH, case[0], flags)["ok"], "印の検査の戦闘シーンを開始できる")
		await process_frame
		await _press(scene, 1)
		_check(flags.size() >= 2 and flags.back() == case[2], "実行できた分だけ数える %s: %s" % [case, flags])
		scene.queue_free()
		await process_frame


# {
#   責務: [_check_uses_skill: 覚えた特技を敵が実際に使い、MPが減って記録の欄に結果が出ることを確認します]
#   処理: [
#     1: 敵が好みのたいあたりを使える戦闘を開始し、味方がこうげきして一手進めます
#     2: 敵のMPが減り、記録の欄に「てきのたいあたり。」の行が出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_uses_skill() -> void:
	var events: Array = []
	var scene := _scene(events)
	# 味方を強くして、一手目で決着しないようにします。
	var session := _session(10, 5)
	var before_mp := int(_enemy(session.snapshot())["mp"])
	_check(_start_with(scene, session, AI_BODY_BASH)["ok"], "戦闘シーンを開始できる")
	await process_frame
	await _press(scene)
	var log_text := "\n".join(scene.log_lines)
	_check(int(_enemy(session.snapshot())["mp"]) < before_mp, "特技でてきのMPが減る")
	_check(log_text.contains("てきのたいあたり。"), "記録の欄に特技の結果を出す: " + log_text)
	_check(events.is_empty(), "決着も停止もしない: " + str(events) + " / " + "\n".join(scene.log_lines))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_heal_targets_self: 敵の回復が、味方ではなく敵自身に効くことを確認します]
#   処理: [
#     1: 敵のHPを半分以下に減らした戦闘を開始し、敵が回復を選ぶまで手を進めます
#     2: 記録の欄の「てきのHPが…回復」の行で、対象が敵自身であることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_heal_targets_self() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 10)
	session._session.take_damage({"side": "enemies", "id": "e1"}, 60)
	_check(_start_with(scene, session, AI_HEAL)["ok"], "回復の検査の戦闘シーンを開始できる")
	await process_frame
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < 5 and not "\n".join(scene.log_lines).contains("てきのHPが"):
		if not await _press(scene):
			break
		count += 1
	_check("\n".join(scene.log_lines).contains("てきのHPが"), "敵自身のHPを回復する行が出る")
	_check(events.is_empty(), "回復の後も止まらない: " + str(events))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_buff_not_repeated: 強化の特技を一度使った後、上がったままの間は同じ強化を選ばないことを確認します]
#   処理: [
#     1: 好みの強化を覚えた敵で、味方のこうげきを2回進めます
#     2: 記録の欄に、敵の強化の行が1回だけ出ることを確認します
#   ]
#   引数: [
#     ai: 敵の性格の設定（Dictionary）
#     skill_id: 強化の特技のid（String）
#     label: 検査の表示名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_buff_not_repeated(ai: Dictionary, skill_id: String, label: String) -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(10, 10)
	var document: Dictionary = _repository().load_skills()["value"]
	var name := _display(document, skill_id)
	# 1戦1度の上限を外し、強化中だから選ばないことだけを確かめます。
	_check(_start_with(scene, session, ai, "", [], true)["ok"], label + "の検査の戦闘シーンを開始できる")
	await process_frame
	for _press_index in 2:
		await _press(scene)
	var line := "てきの%s。" % name
	var count := 0
	for text: String in scene.log_lines:
		if text.contains(line):
			count += 1
	_check(count == 1, "%sの強化は、上がったままの間は選ばない（回数 %d）" % [label, count])
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_rejection_falls_back: 覚えた特技がMP不足で断られた時だけ、同じ番でこうげきへ1回切り替えて戦闘が続くことを確認します]
#   処理: [
#     1: 味方がぼうぎょをし続け、敵が好みの素早さ強化を使い続けてMPを使い切らせます
#     2: MPが足りなくなった後も停止の通知は出ず、記録の欄に敵のこうげきの行が出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_rejection_falls_back() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(10, 5)
	_check(_start_with(scene, session, AI_SPEED, "piora")["ok"], "MP切れの検査の戦闘シーンを開始できる")
	await process_frame
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < 40 and _enemy(session.snapshot())["mp"] >= 5:
		if not await _press(scene, 1):
			break
		count += 1
	_check(_enemy(session.snapshot())["mp"] < 5 or not events.is_empty(), "MPを使い切る前に決着した: " + str(events))
	_check(events.filter(func(event: String): return event.begins_with("halted:")).is_empty(), "断られても止まらない: " + str(events))
	await _press(scene, 1)
	_check("\n".join(scene.log_lines).contains("てきのこうげき。"), "こうげきに切り替えて記録の欄に出す")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_unlisted_skill_halts: 覚えていない特技を敵が返した時は、切り替えずに停止することを確認します]
#   処理: [
#     1: 覚えていない特技を返す戦闘を開始し、味方のこうげきで一手進めます
#     2: 停止の通知が一度だけ出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_unlisted_skill_halts() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(10, 10)
	_check(_start_with(scene, session, AI_BODY_BASH, "thunder_bolt")["ok"], "覚えていない特技の検査の戦闘シーンを開始できる")
	await process_frame
	await _press(scene, 0)
	_check(events == ["halted:unsupported_action"], "覚えていない特技は切り替えずに停止する: " + str(events))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_defeat_after_skill: 敵が特技で味方を倒した時、敗北の通知へ進むことを確認します]
#   処理: [
#     1: 味方が弱く敵が強い戦闘で、味方のこうげきを決着まで続けます
#     2: 決着の通知は一度だけ、勝った側は敵であることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_defeat_after_skill() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(1, 10)
	_check(_start_with(scene, session, AI_BODY_BASH)["ok"], "敗北の検査の戦闘シーンを開始できる")
	await process_frame
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < MAX_COMMANDS:
		if not await _press(scene):
			break
		count += 1
	_check(count < MAX_COMMANDS, "上限内で決着する")
	_check(events == ["finished:enemies"], "敗北の通知は一度だけ: " + str(events))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_defend_rules: ぼうぎょは覚えている敵だけが選び、同じ戦闘で使い終えたら選ばないことを確認します]
#   処理: [
#     1: 覚えていないおばけは、ぼうぎょを好んでいてもぼうぎょを選ばないことを確認します
#     2: 覚えているスライムは、未使用ならぼうぎょを選び、使用済みなら選ばないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_defend_rules() -> void:
	var ghost := _session_of("slime", 5, "ghost", 5)
	var ghost_ticket := _enemy_ticket(ghost)
	var ghost_pick := _pick(ghost, ghost_ticket, ghost.snapshot(), AI_DEFEND)
	_check(ghost_pick != "defend", "覚えていないおばけはぼうぎょを選ばない: " + ghost_pick)
	var slime := _session(5, 10)
	var slime_ticket := _enemy_ticket(slime)
	# MPを0にして、回復などMPを使う候補を外し、ぼうぎょだけが比べられるようにします。
	var hurt: Dictionary = slime.snapshot().duplicate(true)
	_enemy(hurt)["hp"] = 1
	_enemy(hurt)["mp"] = 0
	var unused := _pick(slime, slime_ticket, hurt, AI_DEFEND)
	_check(unused == "defend", "覚えているスライムは未使用ならぼうぎょを選ぶ: " + unused)
	var used := _pick(slime, slime_ticket, hurt, AI_DEFEND, 0.1, true)
	_check(used != "defend", "同じ戦闘で使い終えたらぼうぎょを選ばない: " + used)


# {
#   責務: [_defend_battle: 敵がぼうぎょを好む戦闘を一つ進め、敵が選んだ行動の一覧を返します]
#   処理: [
#     1: 敵の行動を選ぶ関数で、選んだ行動を記録しながら戦闘を進めます
#     2: 味方がこうげきを続け、決着か上限か停止で止めます
#   ]
#   引数: []
#   戻り値: [result: 敵が選んだ行動のid一覧（Array）]
# }
func _defend_battle() -> Array:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(10, 5)
	var document: Dictionary = _repository().load_skills()["value"]
	var picks: Array = []
	var chooser := func(state: Dictionary, ticket: Dictionary) -> String:
		var pick: String = EnemyAction.choose(
			state,
			ticket,
			session,
			AI_DEFEND,
			document,
			bool(ticket.get("non_attack_used", false)),
			func() -> float: return _choice_roll
		)
		picks.append(pick)
		return pick
	_check(scene.start(session, chooser, func() -> float: return _roll)["ok"], "ぼうぎょの検査の戦闘を開始できる")
	await process_frame
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < 8 and events.is_empty():
		if not await _press(scene):
			break
		count += 1
	_check(events.filter(func(event: String): return event.begins_with("halted:")).is_empty(), "ぼうぎょの検査で停止しない: " + str(events))
	scene.queue_free()
	await process_frame
	return picks


# {
#   責務: [_check_defend_once_per_battle: ぼうぎょは1戦闘で1度まで、次の戦闘では再び使えることを確認します]
#   処理: [
#     1: 1戦目で敵が選んだ行動のうち、ぼうぎょの回数が1以下であることを確認します
#     2: 2戦目で、1戦目にぼうぎょを使っていれば再びぼうぎょを選ぶことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_defend_once_per_battle() -> void:
	var first := await _defend_battle()
	var second := await _defend_battle()
	var first_defends := first.filter(func(pick: String): return pick == "defend").size()
	var second_defends := second.filter(func(pick: String): return pick == "defend").size()
	_check(first_defends <= 1, "1戦闘でぼうぎょは1度まで（1戦目 %d 回）" % first_defends)
	_check(second_defends <= 1, "次の戦闘でもぼうぎょは1度まで（2戦目 %d 回）" % second_defends)
	_check(first_defends == 0 or second_defends >= 1, "次の戦闘でまたぼうぎょを使える（1戦目 %d、2戦目 %d）" % [first_defends, second_defends])


# {
#   責務: [_session_with_paralysis: 味方の状態を指定して、まひの有無を揃えた戦闘Sessionを作ります]
#   処理: [1: 味方a1の状態にまひを一件入れるかを選び、状態付きの開始で戦闘を開始します]
#   引数: [
#     ally_species: 味方の種族id（String）
#     ally_level: 味方のレベル（int）
#     enemy_species: 敵の種族id（String）
#     enemy_level: 敵のレベル（int）
#     paralysed: 味方が最初からまひならtrue（bool）
#   ]
#   戻り値: [result: 開始済みのbattle_session_application（RefCounted）]
# }
func _session_with_paralysis(
	ally_species: String, ally_level: int, enemy_species: String, enemy_level: int, paralysed: bool
) -> RefCounted:
	var application = SessionApplication.new(_repository())
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var ally_statuses: Array = [{"id": "paralysis", "display_name": "まひ", "removable": true}] if paralysed else []
	var statuses := {"allies": {"a1": ally_statuses}, "enemies": {"e1": []}}
	var started: Dictionary = application.start_with_statuses(
		[_record("a1", "みかた", ally_species, ally_level)], [_record("e1", "てき", enemy_species, enemy_level)], order, statuses
	)
	_check(started["ok"], "状態付きのSessionを開始できる: " + str(started.get("reason", "")))
	return application


# {
#   責務: [_paralysis_is_weaker: しびれ針の見込みダメージが、こうげきより小さい前提を確かめ、その予測が状態を変えないことも確かめます]
#   処理: [
#     1: 提示中の予約と味方a1で、しびれ針とこうげきの見込みダメージと、しびれ針の付与の見込みを読み取りだけで求めます
#     2: 予測の前後でsnapshot全体（HP・MP・状態・予約）が同じことを確認します
#   ]
#   引数: [
#     session: 開始済みのSession（RefCounted）
#     ticket: 敵の行動予約（Dictionary）
#   ]
#   戻り値: [result: しびれ針の見込みが、こうげきより小さければtrue（bool）]
# }
func _paralysis_is_weaker(session: RefCounted, ticket: Dictionary) -> bool:
	var before: Dictionary = session.snapshot()
	var offered := {"round": ticket.get("round"), "slot": ticket.get("slot"), "actor": ticket["actor"]}
	var target := {"side": "allies", "id": "a1"}
	var variance := lerpf(AttackNumbers.VARIANCE_MIN, AttackNumbers.VARIANCE_MAX, 0.5)
	var attack: Dictionary = session.preview_damage(offered, "attack", "attack", target, 0.5, variance)
	var paralysis: Dictionary = session.preview_damage(offered, "paralysis_needle", "status_physical", target, 0.5, variance)
	var affliction: Dictionary = session.preview_status_physical(offered, "paralysis_needle", target, 0.5, variance)
	_check(session.snapshot() == before, "予測は戦闘の状態（HP・MP・状態・予約）を変えない")
	_check(affliction["ok"], "しびれ針の付与の見込みを読み取れる: " + str(affliction.get("reason", "")))
	return attack["ok"] and paralysis["ok"] and int(paralysis["damage"]) < int(attack["damage"])


# {
#   責務: [_check_resolves_after_preview: 予測の後も、同じ予約でしびれ針を実際に解決できることを確認します]
#   処理: [
#     1: 付けられる相手の戦闘を別に開始し、予測を呼びます
#     2: 同じ予約・同じ相手で、しびれ針を解決し、実行されたことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_resolves_after_preview() -> void:
	var session := _session_with_paralysis("slime", 5, "slime", 10, false)
	var ticket := _enemy_ticket(session)
	_paralysis_is_weaker(session, ticket)
	var resolved: Dictionary = (
		session
		. resolve_status_physical_skill(
			{
				"ticket": ticket,
				"target": {"side": "allies", "id": "a1"},
				"skill_id": "paralysis_needle",
				"critical_roll": 0.5,
				"variance": lerpf(AttackNumbers.VARIANCE_MIN, AttackNumbers.VARIANCE_MAX, 0.5),
				"status_roll": 0.0,
			}
		)
	)
	_check(resolved["ok"] and resolved.get("executed", false), "予測の後も同じ予約でしびれ針を解決できる: " + str(resolved.get("reason", "")))


# {
#   責務: [_check_status_physical_candidate: 状態も付ける物理（しびれ針）が、付けられる相手にだけ見込みが小さくても残ることを確認します]
#   処理: [
#     1: 付けられる相手には、見込みが小さくてもしびれ針を選ぶことを確認します（選ぶ前の状態を使います）
#     2: 既にまひの相手と、まひが効かない相手（ゴースト。一時領域でまひを無効にしている）には、しびれ針を選ばないことを確認します
#     3: MPが足りない時は、付けられる相手でもしびれ針を選ばないことを確認します
#     4: 予測が状態を変えず、同じ予約で解決できることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_status_physical_candidate() -> void:
	var open := _session_with_paralysis("slime", 5, "slime", 10, false)
	var open_ticket := _enemy_ticket(open)
	# 予測より前の状態を選び方に使い、予測が状態を変えていないかを別に確かめます。
	var open_state: Dictionary = open.snapshot()
	_check(_paralysis_is_weaker(open, open_ticket), "前提: しびれ針の見込みはこうげきより小さい")
	var chosen := _pick(open, open_ticket, open_state, AI_PARALYSIS, 0.1)
	_check(chosen == "paralysis_needle", "付けられる相手には見込みが小さくてもしびれ針を選ぶ: " + chosen)
	var paralysed := _session_with_paralysis("slime", 5, "slime", 10, true)
	var paralysed_ticket := _enemy_ticket(paralysed)
	var paralysed_state: Dictionary = paralysed.snapshot()
	_check(_paralysis_is_weaker(paralysed, paralysed_ticket), "前提: まひの相手でもしびれ針の見込みはこうげきより小さい")
	var paralysed_pick := _pick(paralysed, paralysed_ticket, paralysed_state, AI_PARALYSIS, 0.1)
	_check(paralysed_pick == "attack", "既にまひの相手にはしびれ針を選ばない: " + paralysed_pick)
	var immune := _session_with_paralysis("ghost", 5, "slime", 10, false)
	var immune_ticket := _enemy_ticket(immune)
	var immune_state: Dictionary = immune.snapshot()
	_check(_paralysis_is_weaker(immune, immune_ticket), "前提: まひが効かない相手でもしびれ針の見込みはこうげきより小さい")
	var immune_pick := _pick(immune, immune_ticket, immune_state, AI_PARALYSIS, 0.1)
	_check(immune_pick == "attack", "まひが効かない相手にはしびれ針を選ばない: " + immune_pick)
	var no_mp: Dictionary = open_state.duplicate(true)
	_enemy(no_mp)["mp"] = 0
	var no_mp_pick := _pick(open, open_ticket, no_mp, AI_PARALYSIS, 0.1)
	_check(no_mp_pick == "attack", "MPが足りなければしびれ針を選ばない: " + no_mp_pick)
	_check_resolves_after_preview()
