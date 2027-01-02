# {
#   責務: [balance_analysis: 全種族の同レベル1対1戦闘を既存のBattleSession契約で非学習のまま繰り返し、勝率・順位・Lv100基準の調整候補を含む分析結果を組み立てます。データの書き換えと戦闘計算は行いません]
#   フィールド: [
#     _repository: 正規dataの読込結果を分析中だけ共用する取得先（RefCounted）
#     _skills: スキル定義のID別索引（Dictionary）
#     _unsupported: 種族ID別の、解決契約がなく候補から外したLv100習得スキル（Dictionary）
#     _rejections: 種族ID/スキルID/理由別の、行動拒否で候補から外した回数（Dictionary）
#     _root: 店・果物・ドロップ表を読む基準ディレクトリ（String）
#     _document: data/skillsの内容。敵の行動選びに渡します（Dictionary）
#     _enemy_choice: 敵の行動の決め方。python（既定）・attack_only・production（戦闘画面と同じ選び方）（String）
#     _uses: 直近の戦闘で敵が実行した行動の回数。こうげき・ぼうぎょを含みます（Dictionary）
#     _rests: 直近の戦闘で休んだ番の回数（side別。productionの時だけ数えます）（Dictionary）
#   ]
# }
extends RefCounted
## 戦闘進行は battle_session_application.gd の入口を呼び、敵味方の行動選択は skill_choice_contract.gd に任せます。

const Contract = preload("res://engine/balance_analysis_contract.gd")
const Choice = preload("res://engine/skill_choice_contract.gd")
const Records = preload("res://engine/monster_record_contract.gd")
const Progression = preload("res://engine/monster_progression.gd")
const Numbers = preload("res://engine/attack_numbers.gd")
const Economy = preload("res://engine/balance_economy.gd")
const DropTable = preload("res://engine/drop_table.gd")
const Documents = preload("res://data/json_documents.gd")
const ShopData = preload("res://engine/shop_contract.gd")
const FruitData = preload("res://engine/fruit_catalog.gd")
const BattleApplication = preload("res://application/battle_session_application.gd")
const EnemyAction = preload("res://application/enemy_action.gd")
const StatusTurn = preload("res://engine/status_turn_action.gd")
const MemoRepository = preload("res://application/balance_memo_repository.gd")
const PICKS_PER_SKILL := 3
const EXTRA_PICKS := 2
const ACCURACY_RESOLVERS := ["attack", "physical", "status_physical", "magic", "self_magic", "drain"]
var _repository: RefCounted
var _root: String = ""
var _skills: Dictionary = {}
var _unsupported: Dictionary = {}
var _rejections: Dictionary = {}
var _document: Dictionary = {}
var _enemy_choice := "python"
var _uses: Dictionary = {}
var _rests: Dictionary = {}


# {
#   責務: [_init: 正規dataの読込先を、分析中だけ読込結果を共用する取得先で包み、店・果物・ドロップ表の読込にも同じ基準を使います]
#   処理: [1: data/を含む基準ディレクトリから取得先を生成し、同じ基準を保持します]
#   引数: [content_root: data/を含むプロジェクトの基準ディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _init(content_root: String) -> void:
	_root = content_root.simplify_path()
	_repository = MemoRepository.new(content_root)


# {
#   責務: [species_ids: 読込可能な全種族IDを昇順で返します（Python版list_species_idsと同じ）]
#   処理: [1: 種族の探索はdata層の取得先に任せ、その結果をそのまま返します]
#   引数: []
#   戻り値: [result: 種族IDの昇順配列（Array）]
# }
func species_ids() -> Array:
	return _repository.species_ids()


# {
#   責務: [prepare_measure: 主人公との1対1の測定に必要な種族定義と特技定義を読み込みます]
#   処理: [1: 読める全種族の定義とスキル定義を読み込み、失敗ならその理由を返します]
#   引数: []
#   戻り値: [result: okまたは理由reason（Dictionary）]
# }
func prepare_measure() -> Dictionary:
	return _load_all(species_ids())


# {
#   責務: [last_rests: 直近の戦闘で休んだ番の回数を、味方・敵の別に返します]
#   処理: [1: side別の回数の写しを返します。production以外では空です]
#   引数: []
#   戻り値: [result: sideをキーにした回数の辞書（Dictionary）]
# }
func last_rests() -> Dictionary:
	return _rests.duplicate()


# {
#   責務: [set_enemy_choice: 以後の測定で敵の行動をどう決めるかを切り替えます。既定は従来のpythonです]
#   処理: [1: python・attack_only・productionのどれかだけを受け付け、それ以外は変えません]
#   引数: [choice: 敵の行動の決め方（String）]
#   戻り値: [result: なし（void）]
# }
func set_enemy_choice(choice: String) -> void:
	if choice in ["python", "attack_only", "production"]:
		_enemy_choice = choice


# {
#   責務: [last_enemy_uses: 直近の戦闘で敵が実行した行動の回数（こうげき・ぼうぎょを含む）を返します]
#   処理: [1: 行動IDごとの回数の写しを返します。production以外では空です]
#   引数: []
#   戻り値: [result: 行動IDをキーにした回数の辞書（Dictionary）]
# }
func last_enemy_uses() -> Dictionary:
	return _uses.duplicate()


# {
#   責務: [measure_fight: 左側（主人公）の通常攻撃を毎回固定して1対1を1戦行い、勝者・ラウンド数・左右の残りHP割合を返します]
#   処理: [1: _fight を左側だけ通常攻撃に固定して呼びます]
#   引数: [
#     left_id: 左側の種族ID（String）
#     right_id: 右側の種族ID（String）
#     level: レベル（int）
#     battle_seed: 戦闘のseed（int）
#     max_rounds: 最大ラウンド数（int）
#   ]
#   戻り値: [result: _fightと同じ結果（Dictionary）]
# }
func measure_fight(left_id: String, right_id: String, level: int, battle_seed: int, max_rounds: int) -> Dictionary:
	return _fight(left_id, right_id, level, battle_seed, max_rounds, true)


# {
#   責務: [analyze: 設定を検証し、全組合せの戦闘を実行して分析結果の辞書を返します]
#   処理: [
#     1: 設定と種族を検証し、定義とLv100能力値・スキル定義を読み込みます。店・果物・ドロップ表が読めなければ戦闘の前に失敗にします
#     2: レベル帯と種族対ごとに、親乱数から戦闘ごとのseedを引いて戦闘を実行し集計します。勝った側の減ったHP割合も集計します
#     3: 順位と提案、お金の収支（economy）を求め、Python版と同じキーの結果に収支を足して返します
#   ]
#   引数: [
#     species: 対象の種族ID配列。空なら全種族（Array）
#     levels: レベル帯の配列（Array）
#     battles_per_pair: 一対あたりの戦闘数（int）
#     seed: 親乱数のseed（int）
#     max_rounds: 一戦闘の最大ラウンド数（int）
#   ]
#   戻り値: [result: ok=trueとreport、または理由reasonを持つ辞書（Dictionary）]
# }
func analyze(species: Array, levels: Array, battles_per_pair: int, seed: int, max_rounds: int) -> Dictionary:
	var checked := Contract.validate_settings(levels, battles_per_pair, max_rounds)
	if not checked["ok"]:
		return checked
	var known := species_ids()
	var chosen := Contract.select_species(species, known)
	if not chosen["ok"]:
		return chosen
	var selected: Array = chosen["selected"]
	var loaded := _load_all(known)
	if not loaded["ok"]:
		return loaded
	# 収支の入力は戦闘の前に読みます。壊れた店などで無駄な戦闘を回さず、誤った収支を出さないためです。
	var market := _load_market()
	if not market["ok"]:
		return market
	var scores := Contract.new_scores(selected)
	var outcomes := {}
	var matchups: Array = []
	var master := RandomNumberGenerator.new()
	master.seed = seed
	_rejections = {}
	for level: int in levels:
		for left_index in selected.size():
			for right_index in range(left_index + 1, selected.size()):
				var matchup := _run_matchup(
					selected[left_index], selected[right_index], level, battles_per_pair, max_rounds, master, scores, outcomes
				)
				if not matchup["ok"]:
					return matchup
				matchups.append(matchup["matchup"])
	var ranking_rows := Contract.rankings(selected, scores)
	return {
		"ok": true,
		"report":
		{
			"schema_version": 1,
			"kind": "balance_analysis",
			"seed": seed,
			"levels": levels.duplicate(),
			"battles_per_pair": battles_per_pair,
			"max_rounds": max_rounds,
			"learning_enabled": false,
			"level_100_anchor": true,
			"matchups": matchups,
			"rankings": ranking_rows,
			"recommendations": Contract.recommendations(ranking_rows, loaded["definitions"], loaded["anchor_stats"]),
			"unsupported_skills": _unsupported.duplicate(true),
			"resolver_rejections": _rejections.duplicate(true),
			"economy": Economy.economy_rows(levels, selected, outcomes, market["prices"], market["drops"], market["fruits"]),
		}
	}


# {
#   責務: [_load_market: お金の収支に使う店・果物・ドロップ表を、読めない・壊れている時は失敗として読みます]
#   処理: [
#     1: 店・果物・ドロップ表のJSONを基準ディレクトリから読み、ファイルが無い・JSONが不正なら理由を返します
#     2: 店と果物はEconomyで形を検査し、失敗なら理由を返します
#     3: ドロップ表は、DropTable.issuesで不正な部分が無いことを確かめてから、DropTable.parseへ渡し、売値から種族別の収支の材料を求めます。不正な部分があれば失敗にします
#   ]
#   引数: []
#   戻り値: [result: ok=trueとprices・fruits・drops、失敗時はok=falseとreason（Dictionary）]
# }
func _load_market() -> Dictionary:
	var shops := _read_object(ShopData.SHOPS_PATH)
	if not shops["ok"]:
		return shops
	var prices := Economy.prices(shops["value"])
	if not prices["ok"]:
		return prices
	var fruits := _read_object(FruitData.FRUITS_PATH)
	if not fruits["ok"]:
		return fruits
	var fruit_table := Economy.fruits(fruits["value"])
	if not fruit_table["ok"]:
		return fruit_table
	# 薬は果物と同じ市場に並べます。薬の文書が無い・壊れている時は分析を止めます。
	var medicines := _read_object(FruitData.FRUITS_PATH.get_base_dir().path_join(FruitData.MEDICINES_FILE))
	if not medicines["ok"]:
		return medicines
	var medicine_table := Economy.medicines(medicines["value"])
	if not medicine_table["ok"]:
		return medicine_table
	var merged := FruitData.merge_medicines(fruit_table["items"], medicine_table["items"])
	if not merged["ok"]:
		return {"ok": false, "reason": "medicines_invalid:" + str(merged.get("error", "unknown"))}
	var drops := _read_object(DropTable.DROPS_PATH)
	if not drops["ok"]:
		return drops
	# 不正な行を黙って除くと「報酬なし」に見え、値段の判断を誤るため、場所を列挙して分析を止めます。
	var invalid: Array = DropTable.issues(drops["value"])
	if not invalid.is_empty():
		return {"ok": false, "reason": "invalid_drops: " + ",".join(PackedStringArray(invalid))}
	var parsed := DropTable.parse(drops["value"])
	return {
		"ok": true,
		"prices": prices,
		"fruits": merged["items"],
		"drops": Economy.drop_summary(parsed, prices["sell"]),
	}


# {
#   責務: [_read_object: 基準ディレクトリからJSONのオブジェクトを読み、読めない時は理由を返します。空の結果で代用しません]
#   処理: [
#     1: 読込と解析はdata層のJSON読込（json_documents.gd）に任せます
#     2: ファイルが無い時は見つからない理由、それ以外の読込・解析の失敗は壊れたJSONの理由に変えます
#     3: 成功時は解析結果を返します
#   ]
#   引数: [relative: 基準ディレクトリからの相対パス（String）]
#   戻り値: [result: ok=trueとvalue（解析したDictionary）、失敗時はok=falseとreason（Dictionary）]
# }
func _read_object(relative: String) -> Dictionary:
	var result := Documents.read_object(_root.path_join(relative))
	if not result["ok"]:
		# 読めない原因が「無い」かどうかで理由を分けます。読込エラーも従来どおりinvalid_jsonとして扱います。
		var reason := "missing_file:" if str(result.get("error", "")) == "not_found" else "invalid_json:"
		return {"ok": false, "reason": reason + relative}
	return {"ok": true, "value": result["value"]}


# {
#   責務: [_load_all: 全種族の定義・Lv100能力値・Lv100習得スキルと、スキル定義の索引を読み込みます]
#   処理: [
#     1: スキル定義をID別に索引し、全種族のspecies.json・stats.json・skills.jsonを読みます
#     2: Lv100の能力値と習得スキルを既存のmonster_progression契約で求め、解決契約のないスキルを記録します
#   ]
#   引数: [known: 全種族IDの配列（Array）]
#   戻り値: [result: ok・definitions・anchor_stats、または理由（Dictionary）]
# }
func _load_all(known: Array) -> Dictionary:
	var skills: Dictionary = _repository.load_skills()
	if not skills["ok"]:
		return {"ok": false, "reason": "skills_unavailable"}
	_document = skills["value"]
	_skills = {}
	for entry: Variant in skills["value"].get("skills", []):
		if entry is Dictionary:
			_skills[str(entry.get("id", ""))] = entry
	var definitions: Dictionary = {}
	var anchor_stats: Dictionary = {}
	_unsupported = {}
	for id: String in known:
		var definition: Dictionary = _repository.load_species(id)
		var bundle: Dictionary = _repository.load_progression(id)
		if definition.get("id") != id or not bundle["ok"]:
			return {"ok": false, "reason": "species_unavailable", "species_id": id}
		var rebuilt: Dictionary = Progression.rebuild(bundle["stats"], bundle["skills"], 100)
		if not rebuilt["ok"]:
			return {"ok": false, "reason": "progression_unavailable", "species_id": id}
		definitions[id] = definition
		anchor_stats[id] = rebuilt["stats"]
		var missing: Array = []
		for skill_id: String in rebuilt["skill_ids"]:
			if _resolver_of(skill_id) == "":
				missing.append(skill_id)
		if not missing.is_empty():
			_unsupported[id] = missing
	return {"ok": true, "definitions": definitions, "anchor_stats": anchor_stats}


# {
#   責務: [_run_matchup: 同じ2種族・同レベルの戦闘を指定回数実行し、対戦結果と集計を返します]
#   処理: [1: 戦闘ごとに親乱数からseedを引き、_fightで勝者とラウンド数を得て、履歴と集計へ記録します]
#   引数: [
#     left_id: 左側の種族ID（String）
#     right_id: 右側の種族ID（String）
#     level: レベル（int）
#     battles: 戦闘数（int）
#     max_rounds: 最大ラウンド数（int）
#     master: 戦闘ごとのseedを引く親乱数（RandomNumberGenerator）
#     scores: 種族ID別の集計。更新されます（Dictionary）
#     outcomes: レベル・勝者・敗者別の勝数と減ったHP割合の合計。収支の集計に使い、更新されます（Dictionary）
#   ]
#   戻り値: [result: ok=trueとmatchup、または戦闘不能の理由（Dictionary）]
# }
func _run_matchup(
	left_id: String,
	right_id: String,
	level: int,
	battles: int,
	max_rounds: int,
	master: RandomNumberGenerator,
	scores: Dictionary,
	outcomes: Dictionary
) -> Dictionary:
	var left_wins := 0
	var right_wins := 0
	var draws := 0
	var total_rounds := 0
	var history: Array = []
	for battle_index in battles:
		# 親乱数は32ビットの値を引き、JSONで丸めなく保持できる範囲に保ちます。
		var battle_seed := int(master.randi())
		var fought := _fight(left_id, right_id, level, battle_seed, max_rounds)
		if not fought["ok"]:
			return fought
		var winner: String = fought["winner"]
		if winner == left_id:
			left_wins += 1
		elif winner == right_id:
			right_wins += 1
		else:
			draws += 1
		# 収支は勝った側の減ったHP割合（1 - 残りHP割合）だけを集計します。履歴には出しません。
		if not winner.is_empty():
			var winner_is_left := winner == left_id
			var winner_ratio := float(fought["left_hp_ratio"] if winner_is_left else fought["right_hp_ratio"])
			var loser_id := right_id if winner_is_left else left_id
			Economy.add_outcome(outcomes, level, winner, loser_id, 1.0 - winner_ratio)
		total_rounds += int(fought["rounds"])
		history.append(
			{
				"battle_index": battle_index + 1,
				"seed": battle_seed,
				"winner_species_id": winner if not winner.is_empty() else null,
				"rounds": fought["rounds"]
			}
		)
		Contract.record_outcome(scores, left_id, right_id, winner)
	return {
		"ok": true,
		"matchup":
		{
			"level": level,
			"left_species_id": left_id,
			"right_species_id": right_id,
			"battles": battles,
			"left_wins": left_wins,
			"right_wins": right_wins,
			"draws": draws,
			"average_rounds": Contract.py_round(float(total_rounds) / float(battles), 2),
			"history": history,
		}
	}


# {
#   責務: [_fight: 一戦闘をBattleSessionの入口で最後まで進め、勝者と使ったラウンド数を返します]
#   処理: [
#     1: 学習なしの個体を作り、空の初期状態で戦闘を開始します
#     2: 次の行動者を取り、味方・敵とも同じ選択契約で選んだ行動を解決します
#     3: ラウンド終端で終了時状態を適用し、決着がつけば勝者を返し、つかず上限到達なら引分、そうでなければ次ラウンドを開始します
#   ]
#   引数: [
#     left_id: 左側（味方側）の種族ID（String）
#     right_id: 右側（敵側）の種族ID（String）
#     level: レベル（int）
#     battle_seed: この戦闘の乱数seed（int）
#     max_rounds: 最大ラウンド数（int）
#     left_attack_only: trueなら左側（味方側）を通常攻撃に固定します（bool）
#   ]
#   戻り値: [result: ok・winner（引分は空文字）・rounds、または進行不能の理由（Dictionary）]
# }
func _fight(
	left_id: String, right_id: String, level: int, battle_seed: int, max_rounds: int, left_attack_only: bool = false
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = battle_seed
	_uses = {}
	_rests = {}
	# 攻撃しない行動は、味方と敵がそれぞれ1戦闘で1度までです。
	var non_attack := {"allies": {"used": false}, "enemies": {"used": false}}
	var left := _record(left_id, level, "left")
	var right := _record(right_id, level, "right")
	var left_key := {"side": "allies", "id": str(left["monster"]["id"])}
	var right_key := {"side": "enemies", "id": str(right["monster"]["id"])}
	var session := BattleApplication.new(_repository)
	var statuses := {"allies": {left_key["id"]: []}, "enemies": {right_key["id"]: []}}
	var started: Dictionary = session.start_with_statuses([left], [right], _shuffled([left_key, right_key], rng), statuses)
	if not started["ok"]:
		return {"ok": false, "reason": "battle_start_failed:%s" % str(started.get("reason", "unknown"))}
	var learned := {
		"allies": started["preparation"]["teams"]["allies"][0]["skill_ids"],
		"enemies": started["preparation"]["teams"]["enemies"][0]["skill_ids"]
	}
	var species := {"allies": left_id, "enemies": right_id}
	var ais := {"allies": left["ai"], "enemies": right["ai"]}
	var excluded := {"allies": {}, "enemies": {}}
	while true:
		var step: Dictionary = session.next_actor()
		if not step["ok"]:
			return {"ok": false, "reason": "next_actor_failed:%s" % str(step.get("reason", "unknown"))}
		match step["status"]:
			"offered", "pending":
				var pending: Dictionary = step["pending"]
				if pending["stage"] != "offered":
					return {"ok": false, "reason": "action_not_finished"}
				var side: String = pending["ticket"]["actor"]["side"]
				# 戦闘画面と同じく、まひ・ねむりの番は行動を選ぶ前に休みます（productionの時だけ）。
				if _enemy_choice == "production":
					var rested: String = _rest_production(session, rng.randf, pending["ticket"])
					if rested == "rested":
						continue
					if rested != "":
						return {"ok": false, "reason": rested}
				var acted := _act(
					session,
					rng,
					pending["ticket"],
					learned[side],
					ais[side],
					species[side],
					excluded[side],
					non_attack[side],
					(left_attack_only and side == "allies") or (_enemy_choice == "attack_only" and side == "enemies")
				)
				if not acted["ok"]:
					return acted
			"round_finished", "between_rounds":
				# Python版と同じく、上限判定より前に終了時状態を適用し、決着がつけば勝者を返します。
				if step["status"] == "round_finished":
					var ticked := _end_turn(session)
					if not ticked["ok"]:
						return ticked
					var after_tick: Dictionary = session.snapshot()
					if not (after_tick["teams"]["allies"].any(_standing) and after_tick["teams"]["enemies"].any(_standing)):
						return _conclude(after_tick, left_id, right_id)
				var round_number: int = int(session.snapshot()["round"])
				if round_number >= max_rounds:
					return {"ok": true, "winner": "", "rounds": round_number}
				var begun: Dictionary = session.begin_round(_shuffled(_living_keys(session.snapshot()), rng))
				if not begun["ok"]:
					return {"ok": false, "reason": "begin_round_failed:%s" % str(begun.get("reason", "unknown"))}
			"stopped":
				return _conclude(session.snapshot(), left_id, right_id)
			_:
				return {"ok": false, "reason": "unknown_session_status"}
	return {"ok": false, "reason": "unreachable"}


# {
#   責務: [_act: 選択契約で行動を選び、対応する解決契約で解決します。拒否されたスキルはその戦闘の候補から外して選び直します]
#   処理: [
#     1: 習得済みで解決契約があり、MPが足りるスキルを候補にして乱数列を引き、選択契約へ渡します
#     2: 選択結果を解決します。予約が未使用のまま拒否されたら拒否を記録して候補から外し再選択します
#     3: 候補がなければ通常攻撃を選びます
#   ]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     rng: 戦闘の乱数（RandomNumberGenerator）
#     ticket: 現在の行動予約（Dictionary）
#     skill_ids: 行動者の習得スキルID（Array）
#     ai: 行動者の非学習の既定AI設定（Dictionary）
#     species_id: 行動者の種族ID（String）
#     excluded: 行動者について候補から外したスキルIDの集合。更新されます（Dictionary）
#     non_attack: 行動者の攻撃しない行動を使ったかの印{"used": bool}。更新されます（Dictionary）
#     attack_only: trueなら選択契約を使わず通常攻撃を選びます（bool）
#   ]
#   戻り値: [result: okまたは進行不能の理由（Dictionary）]
# }
func _act(
	session: RefCounted,
	rng: RandomNumberGenerator,
	ticket: Dictionary,
	skill_ids: Array,
	ai: Dictionary,
	species_id: String,
	excluded: Dictionary,
	non_attack: Dictionary,
	attack_only: bool = false
) -> Dictionary:
	var actor_key: Dictionary = ticket["actor"]
	# 戦闘画面と同じ選び方を使う敵は、候補の集めから選びまで専用の処理に任せます。
	if _enemy_choice == "production" and actor_key["side"] == "enemies" and not attack_only:
		return _act_production(session, rng, ticket, species_id, ai, non_attack)
	while true:
		var state: Dictionary = session.snapshot()
		var actor := _member(state, actor_key["side"], actor_key["id"])
		var foe := _first_opponent(state, actor_key["side"])
		var usable: Array = []
		for skill_id: String in skill_ids:
			var definition: Dictionary = _skills.get(skill_id, {})
			if definition.is_empty() or excluded.has(skill_id) or _resolver_of(skill_id) == "":
				continue
			if int(definition.get("mp_cost", 0)) <= int(actor["mp"]):
				usable.append(definition)
		var draws: Array = []
		for index in usable.size() * PICKS_PER_SKILL + EXTRA_PICKS:
			draws.append(rng.randf())
		var max_hp := float(actor["stats"]["hp"])
		var max_mp := float(actor["stats"]["mp"])
		var hp_ratio := float(actor["hp"]) / max_hp
		# 1対1では回復の対象が自分だけなので、味方の不足HP割合は自分の不足HP割合です。
		var choice: Dictionary = Choice.choose(
			ai,
			usable,
			{
				"hp_ratio": hp_ratio,
				"ally_missing_hp_ratio": 1.0 - hp_ratio,
				"mp_ratio": float(actor["mp"]) / max_mp if max_mp > 0.0 else 0.0,
				"context_tags": [],
				"draws": draws
			}
		)
		# 主人公の固定攻撃では、選択契約の結果を使わず通常攻撃にします。
		if attack_only:
			choice = {"ok": true, "skill_id": null}
		if not choice["ok"]:
			return {"ok": false, "reason": "choice_failed:%s" % str(choice.get("reason", "unknown"))}
		var chosen: String = str(choice["skill_id"]) if choice["skill_id"] != null else "attack"
		var result := _resolve(session, rng, ticket, chosen, foe)
		if result["ok"] and result.get("executed", false):
			return {"ok": true}
		# 予約が提示中のままなら、解決契約が受け付けなかったスキルを外して選び直します。
		var pending: Variant = session.snapshot()["pending"]
		var reason := str(result.get("reason", result.get("error", "not_executed")))
		var counts: Dictionary = _rejections.get(species_id, {})
		counts[chosen + ":" + reason] = int(counts.get(chosen + ":" + reason, 0)) + 1
		_rejections[species_id] = counts
		if pending == null or pending["stage"] != "offered" or chosen == "attack":
			return {"ok": false, "reason": "action_rejected:%s:%s" % [chosen, reason]}
		excluded[chosen] = true
	return {"ok": false, "reason": "unreachable"}


# {
#   責務: [_rest_production: 行動を選ぶ前に、まひ・ねむりの番を戦闘画面と同じ順と確率で休ませます]
#   処理: [
#     1: 番の持ち主の状態を読み、どちらもなければ乱数を引かずに空文字を返します
#     2: ねむりは必ず休み、まひは25%の確率で休みます。ねむりがある時はまひを判定しません
#     3: ねむりは番の終わりに2/3の確率で目を覚まします。休んだ回数を記録します
#   ]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     roll: 0以上1未満の乱数を返す関数（Callable）
#     ticket: 提示中の行動予約（Dictionary）
#   ]
#   戻り値: [result: 動ける場合は空文字、休んだ場合は"rested"、失敗は理由（String）]
# }
func _rest_production(session: RefCounted, roll: Callable, ticket: Dictionary) -> String:
	var actor: Dictionary = ticket["actor"]
	var status: String = session.blocking_status(actor)
	if status == "":
		return ""
	if status == StatusTurn.PARALYSIS_ID and float(roll.call()) >= StatusTurn.PARALYSIS_SKIP_CHANCE:
		return ""
	var wake_roll := minf(float(roll.call()), 0.99999999) if status == StatusTurn.SLEEP_ID else 0.0
	var result: Dictionary = session.rest_turn(ticket, status, wake_roll)
	if not result["ok"]:
		return str(result.get("reason", "rest_failed"))
	_rests[actor["side"]] = int(_rests.get(actor["side"], 0)) + 1
	return "rested"


# {
#   責務: [_act_production: 戦闘画面と同じ選び方（EnemyAction）で敵の行動を選び、解決して使用回数を記録します]
#   処理: [
#     1: 戦況と予約を読み、EnemyActionの選び方へ乱数を渡して行動を一つ選びます
#     2: 選んだ行動を解決します。拒否された時は理由を返し、戦闘を失敗として数えます（候補の入れ替えはしません）
#     3: 攻撃しない行動なら、この戦闘の印を立て、敵の使用回数を一つ増やします
#   ]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     rng: 戦闘の乱数（RandomNumberGenerator）
#     ticket: 現在の行動予約（Dictionary）
#     species_id: 行動者の種族ID（String）
#     ai: 行動者の性格の設定（Dictionary）
#     non_attack: 攻撃しない行動を使ったかの印{"used": bool}。更新されます（Dictionary）
#   ]
#   戻り値: [result: okまたは進行不能・拒否の理由（Dictionary）]
# }
func _act_production(
	session: RefCounted,
	rng: RandomNumberGenerator,
	ticket: Dictionary,
	species_id: String,
	ai: Dictionary,
	non_attack: Dictionary
) -> Dictionary:
	var actor_key: Dictionary = ticket["actor"]
	var state: Dictionary = session.snapshot()
	var foe := _first_opponent(state, actor_key["side"])
	var chosen: String = EnemyAction.choose(
		state, ticket, session, ai, _document, non_attack["used"], func() -> float: return rng.randf()
	)
	var result := _resolve(session, rng, ticket, chosen, foe)
	if not (result["ok"] and result.get("executed", false)):
		return {
			"ok": false, "reason": "action_rejected:%s:%s:%s" % [species_id, chosen, str(result.get("reason", "not_executed"))]
		}
	if EnemyAction.is_non_attack(_route_of(session, actor_key, chosen)):
		non_attack["used"] = true
	_uses[chosen] = int(_uses.get(chosen, 0)) + 1
	return {"ok": true}


# {
#   責務: [_route_of: 行動者の特技の振り分け先を、戦闘画面と同じ区分で返します]
#   処理: [
#     1: こうげきとぼうぎょは、それぞれの区分を返します
#     2: 覚えた特技の一覧から同じidの振り分け先を探して返します。見つからなければ空文字です
#   ]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     skill_id: 行動の特技id（String）
#   ]
#   戻り値: [result: 振り分け先の区分（String）]
# }
func _route_of(session: RefCounted, actor: Dictionary, skill_id: String) -> String:
	if skill_id == "attack" or skill_id == "defend":
		return skill_id
	for listed: Dictionary in session.battle_skills(actor):
		if str(listed["id"]) == skill_id:
			return str(listed["route"])
	return ""


# {
#   責務: [_resolver_of: スキル定義から、解決に使うSession入口の区分を決めます]
#   処理: [
#     1: 通常攻撃・ぼうぎょ・物理・魔法（自傷/通常）・吸MP・回復（治療付き/通常）・速度強化を対応付けます
#     2: 対応する解決契約がないスキルは空文字にします
#   ]
#   引数: [skill_id: スキルID（String）]
#   戻り値: [result: 入口の区分。解決契約がなければ空文字（String）]
# }
func _resolver_of(skill_id: String) -> String:
	var definition: Dictionary = _skills.get(skill_id, {})
	var kind := str(definition.get("kind", ""))
	if skill_id == "attack":
		return "attack"
	if skill_id == "defend":
		return "defend"
	# 戦闘画面と同じ選び方では、状態付きの物理と状態だけの特技、攻撃の強化も解決します。
	if _enemy_choice == "production":
		if kind == "physical" and definition.has("status_effect"):
			return "status_physical"
		if kind == "status":
			return "status"
		if kind == "buff" and definition.has("attack_multiplier"):
			return "attack_boost"
	match kind:
		"physical":
			return "physical"
		"magic":
			return "self_magic" if definition.has("self_damage_ratio") else "magic"
		"drain_mp":
			return "drain"
		"heal":
			return "cure_heal" if definition.has("status_cure_chance") else "heal"
		"buff":
			return "speed" if definition.has("speed_multiplier") and not definition.has("attack_multiplier") else ""
	return ""


# {
#   責務: [_resolve: 選んだスキルを対応するSession入口へ、乱数と対象を添えて解決させます]
#   処理: [1: 行動者が暗闇の攻撃なら命中の判定値を引いて添え、区分ごとの要求辞書で既存のresolve入口を一回だけ呼びます]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     rng: 戦闘の乱数（RandomNumberGenerator）
#     ticket: 現在の行動予約（Dictionary）
#     skill_id: 選んだスキルID（String）
#     foe: 対象にする相手のside/id（Dictionary）
#   ]
#   戻り値: [result: 各入口の結果辞書（Dictionary）]
# }
func _resolve(
	session: RefCounted, rng: RandomNumberGenerator, ticket: Dictionary, skill_id: String, foe: Dictionary
) -> Dictionary:
	var self_key: Dictionary = ticket["actor"].duplicate()
	var resolver := _resolver_of(skill_id)
	# 暗闇の攻撃だけ、他の乱数より先に命中の判定値を引きます。暗闇でない戦闘の乱数の順は変えません。
	var accuracy_roll := -1.0
	if resolver in ACCURACY_RESOLVERS and session.accuracy_multiplier(ticket["actor"]) < 1.0:
		accuracy_roll = minf(rng.randf(), 0.99999999)
	var variance := lerpf(Numbers.VARIANCE_MIN, Numbers.VARIANCE_MAX, rng.randf())
	var strike := {
		"ticket": ticket,
		"target": foe,
		"skill_id": skill_id,
		"critical_roll": minf(rng.randf(), 0.99999999),
		"variance": variance
	}
	var spell := {"ticket": ticket, "target": foe, "skill_id": skill_id, "variance": variance}
	if accuracy_roll >= 0.0:
		strike["accuracy_roll"] = accuracy_roll
		spell["accuracy_roll"] = accuracy_roll
	match resolver:
		"attack":
			return session.resolve_normal_attack(strike)
		"defend":
			return session.resolve_basic_defend({"ticket": ticket, "skill_id": skill_id})
		"physical":
			return session.resolve_physical_skill(strike)
		"magic":
			return session.resolve_magic_skill(spell)
		"self_magic":
			return session.resolve_self_damage_magic_skill(spell)
		"drain":
			return session.resolve_drain_mp_skill(spell)
		"heal":
			return session.resolve_heal_skill({"ticket": ticket, "target": self_key, "skill_id": skill_id})
		"cure_heal":
			return session.resolve_cure_heal_skill(
				{"ticket": ticket, "target": self_key, "skill_id": skill_id, "roll": minf(rng.randf(), 0.99999999)}
			)
		"status_physical":
			var physical := strike.duplicate()
			physical["status_roll"] = minf(rng.randf(), 0.99999999)
			return session.resolve_status_physical_skill(physical)
		"status":
			return session.resolve_status_skill(
				{"ticket": ticket, "skill_id": skill_id, "target": foe, "status_roll": minf(rng.randf(), 0.99999999)}
			)
		"attack_boost":
			return session.resolve_attack_boost_skill({"ticket": ticket, "skill_id": skill_id})
		"speed":
			var request := {"ticket": ticket, "skill_id": skill_id}
			var duration: Variant = _skills[skill_id].get("duration")
			if duration is Array and duration.size() == 2:
				request["duration_roll"] = rng.randi_range(int(duration[0]), int(duration[1]))
			return session.resolve_speed_skill(request)
	return {"ok": false, "reason": "unsupported_action"}


# {
#   責務: [_end_turn: 通常終了したラウンドの終了時状態ダメージを味方・敵の順に一回ずつ適用します]
#   処理: [1: battle_scene_application.gdと同じ順で適用を依頼し、状態未設定は成功として扱います]
#   引数: [session: 戦闘Session application（RefCounted）]
#   戻り値: [result: okまたは拒否の理由（Dictionary）]
# }
func _end_turn(session: RefCounted) -> Dictionary:
	var teams: Dictionary = session.snapshot()["teams"]
	for side in ["allies", "enemies"]:
		for member: Dictionary in teams[side]:
			var applied: Dictionary = session.apply_end_turn_status({"side": side, "id": str(member["identity"]["id"])})
			if not applied["ok"] and applied.get("reason") != "status_not_configured":
				return {"ok": false, "reason": "end_turn_failed:%s" % str(applied.get("reason", "unknown"))}
	return {"ok": true}


# {
#   責務: [_conclude: 停止した戦闘の勝者を、画面版と同じ判定順で決めます]
#   処理: [
#     1: 両陣営が生存していれば引分、敵側に生存者がいなければ左側の勝ち（同時全滅も左側）、それ以外は右側の勝ちにします
#     2: 決着時の左右それぞれの残りHP割合を、内部用の値として添えます。勝敗の判定には使いません
#   ]
#   引数: [
#     state: 戦闘Sessionのsnapshot（Dictionary）
#     left_id: 左側の種族ID（String）
#     right_id: 右側の種族ID（String）
#   ]
#   戻り値: [result: ok・winner（引分は空文字）・rounds・left_hp_ratio・right_hp_ratio（Dictionary）]
# }
func _conclude(state: Dictionary, left_id: String, right_id: String) -> Dictionary:
	var allies_stand: bool = state["teams"]["allies"].any(_standing)
	var enemies_stand: bool = state["teams"]["enemies"].any(_standing)
	var winner := ""
	if not (allies_stand and enemies_stand):
		winner = left_id if not enemies_stand else right_id
	return {
		"ok": true,
		"winner": winner,
		"rounds": int(state["round"]),
		"left_hp_ratio": _hp_ratio(state, "allies"),
		"right_hp_ratio": _hp_ratio(state, "enemies"),
	}


# {
#   責務: [_hp_ratio: 指定陣営の残りHPの割合（現在HP÷最大HP）を、陣営の合計で求めます]
#   処理: [
#     1: 陣営の全個体について、現在HPと最大HP（stats.hp）を合計します
#     2: 最大HPの合計が0以下なら0を返し、それ以外は現在HPの合計を最大HPの合計で割ります
#   ]
#   引数: [
#     state: 戦闘Sessionのsnapshot（Dictionary）
#     side: allies または enemies（String）
#   ]
#   戻り値: [result: 残りHPの割合（0〜1のfloat）]
# }
func _hp_ratio(state: Dictionary, side: String) -> float:
	var current := 0.0
	var maximum := 0.0
	for member: Dictionary in state["teams"][side]:
		current += float(member["hp"])
		maximum += float(member["stats"]["hp"])
	return current / maximum if maximum > 0.0 else 0.0


# {
#   責務: [_record: 学習なしの分析用個体レコードを、既存の個体レコード契約で作ります]
#   処理: [1: 種族定義から個体IDと既定AIを持つレコードを作り、＋選択と装備は空にします]
#   引数: [
#     species_id: 種族ID（String）
#     level: レベル（int）
#     side: left または right（String）
#   ]
#   戻り値: [result: monsterとaiを持つ個体レコード（Dictionary）]
# }
func _record(species_id: String, level: int, side: String) -> Dictionary:
	var definition: Dictionary = _repository.load_species(species_id)
	return Records.create_record(
		"balance_%s_%s_%d" % [side, species_id, level],
		definition,
		str(definition.get("display_name", species_id)),
		level,
		"balance"
	)


# {
#   責務: [_shuffled: 参加者keyを、渡された乱数でFisher-Yatesの順に入れ替えます]
#   処理: [1: 配列の複製を末尾から順に乱数で入れ替えます]
#   引数: [
#     keys: sideとidを持つkeyの配列（Array）
#     rng: 戦闘の乱数（RandomNumberGenerator）
#   ]
#   戻り値: [result: 入れ替え後のkey配列（Array）]
# }
func _shuffled(keys: Array, rng: RandomNumberGenerator) -> Array:
	var members: Array = keys.duplicate(true)
	for index in range(members.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var held: Variant = members[index]
		members[index] = members[other]
		members[other] = held
	return members


# {
#   責務: [_living_keys: 戦闘に残っている参加者のside/id配列を、味方・敵の順で返します]
#   処理: [1: 生存していて逃げていない個体のkeyを集めます]
#   引数: [state: 戦闘Sessionのsnapshot（Dictionary）]
#   戻り値: [result: keyの配列（Array）]
# }
func _living_keys(state: Dictionary) -> Array:
	var keys: Array = []
	for side in ["allies", "enemies"]:
		for member: Dictionary in state["teams"][side]:
			if _standing(member):
				keys.append({"side": side, "id": str(member["identity"]["id"])})
	return keys


# {
#   責務: [_member: snapshotから指定の個体を探します]
#   処理: [1: 指定陣営でidが一致する個体を返します]
#   引数: [
#     state: 戦闘Sessionのsnapshot（Dictionary）
#     side: allies または enemies（String）
#     id: 個体ID（String）
#   ]
#   戻り値: [result: 個体の辞書。なければ空（Dictionary）]
# }
func _member(state: Dictionary, side: String, id: String) -> Dictionary:
	for member: Dictionary in state["teams"][side]:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_first_opponent: 相手陣営で最初に生存している個体のkeyを返します]
#   処理: [1: snapshotの並びで残っている相手を探し、いなければidを空にします]
#   引数: [
#     state: 戦闘Sessionのsnapshot（Dictionary）
#     side: 行動する側の陣営（String）
#   ]
#   戻り値: [result: sideとidを持つkey（Dictionary）]
# }
func _first_opponent(state: Dictionary, side: String) -> Dictionary:
	var other := "enemies" if side == "allies" else "allies"
	for member: Dictionary in state["teams"][other]:
		if _standing(member):
			return {"side": other, "id": str(member["identity"]["id"])}
	return {"side": other, "id": ""}


# {
#   責務: [_standing: 個体が戦闘に残っているかを判定します]
#   処理: [1: 生存していて逃げていない場合に真を返します]
#   引数: [member: 個体の辞書（Dictionary）]
#   戻り値: [result: 残っていれば真（bool）]
# }
func _standing(member: Dictionary) -> bool:
	return bool(member.get("alive", false)) and not bool(member.get("fled", false))
