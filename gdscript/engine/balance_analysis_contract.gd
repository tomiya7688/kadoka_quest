# {
#   責務: [balance_analysis_contract: バランス分析の設定検証・集計・順位・Lv100基準の提案を、Python版balance_analyzer.pyと同じ式で求める純粋契約です。戦闘やデータ読込は行いません]
#   フィールド: []
# }
extends RefCounted
## バランス分析の純粋計算。戦闘の実行・ファイル入出力・データの書き換えは行いません。

const STAT_KEYS := ["attack", "defense", "speed", "magic", "hp", "mp"]
const RESISTANCE_SCORE := {"weak": -1.0, "normal": 0.0, "strong": 1.0, "immune": 2.0, "absorb": 3.0}
const DEFAULT_LEVELS := [1, 25, 50, 75, 100]
const DEFAULT_BATTLES := 20
const DEFAULT_SEED := 1
const DEFAULT_MAX_ROUNDS := 80
const MIN_EVIDENCE := 10
const MIN_DEVIATION := 0.15
const DELTA_RATIO := 0.15


# {
#   責務: [validate_settings: Python版BalanceSettingsと同じ条件で、レベル帯・対戦数・最大ラウンドを検証します]
#   処理: [1: レベルが空または1〜100の整数でない場合、対戦数と最大ラウンドが1未満の場合に拒否します]
#   引数: [
#     levels: レベル帯の配列（Variant）
#     battles_per_pair: 一対あたりの戦闘数（Variant）
#     max_rounds: 一戦闘の最大ラウンド数（Variant）
#   ]
#   戻り値: [result: ok、または理由reasonを持つ辞書（Dictionary）]
# }
static func validate_settings(levels: Variant, battles_per_pair: Variant, max_rounds: Variant) -> Dictionary:
	if not levels is Array or levels.is_empty():
		return {"ok": false, "reason": "levels must contain values from 1 to 100"}
	for level: Variant in levels:
		if not level is int or level < 1 or level > 100:
			return {"ok": false, "reason": "levels must contain values from 1 to 100"}
	if not battles_per_pair is int or battles_per_pair < 1:
		return {"ok": false, "reason": "battles_per_pair must be at least 1"}
	if not max_rounds is int or max_rounds < 1:
		return {"ok": false, "reason": "max_rounds must be at least 1"}
	return {"ok": true}


# {
#   責務: [select_species: 指定種族を重複除去して昇順に並べ、未知の種族と2種未満を拒否します]
#   処理: [1: 指定が空なら全種族を使い、重複を除いて昇順にし、未知IDと件数不足を検査します]
#   引数: [
#     requested: 指定された種族IDの配列。空なら全種族（Array）
#     known: 読み込める全種族IDの昇順配列（Array）
#   ]
#   戻り値: [result: okと昇順のselected、またはreason（Dictionary）]
# }
static func select_species(requested: Array, known: Array) -> Dictionary:
	var source: Array = requested if not requested.is_empty() else known
	var selected: Array = []
	for id: Variant in source:
		if not selected.has(str(id)):
			selected.append(str(id))
	selected.sort()
	var unknown: Array = []
	for id: Variant in selected:
		if not known.has(id):
			unknown.append(id)
	if not unknown.is_empty():
		return {"ok": false, "reason": "Unknown species: " + ", ".join(unknown)}
	if selected.size() < 2:
		return {"ok": false, "reason": "At least two species are required"}
	return {"ok": true, "selected": selected}


# {
#   責務: [py_round: Pythonのround(value, digits)と同じ結果で丸めます。ちょうど中間になる値だけ偶数側へ、それ以外は2進数の正確な値に基づく最近傍へ丸めます]
#   処理: [
#     1: value×2の(digits+1)乗が奇数の整数なら、10進の中間値がちょうど表せる値なので偶数側へ丸めます
#     2: それ以外は、桁数を指定した書式化で最近傍の10進値にして数値へ戻します
#   ]
#   引数: [
#     value: 丸める値（float）
#     digits: 小数の桁数（int）
#   ]
#   戻り値: [result: 丸めた値。digitsが0でも浮動小数で返します（float）]
# }
static func py_round(value: float, digits: int) -> float:
	var scale := pow(10.0, digits)
	var half_step := value * pow(2.0, digits + 1)
	if half_step == floorf(half_step) and fposmod(half_step, 2.0) == 1.0:
		var low := floorf(value * scale)
		return (low if fposmod(low, 2.0) == 0.0 else low + 1.0) / scale
	return (("%." + str(digits) + "f") % value).to_float()


# {
#   責務: [new_scores: 選択種族ごとの勝敗集計の初期値を作ります]
#   処理: [1: 各種族にwins・losses・draws・matchesを0で持たせます]
#   引数: [species_ids: 種族IDの配列（Array）]
#   戻り値: [result: 種族ID別の集計辞書（Dictionary）]
# }
static func new_scores(species_ids: Array) -> Dictionary:
	var scores: Dictionary = {}
	for id: Variant in species_ids:
		scores[str(id)] = {"wins": 0, "losses": 0, "draws": 0, "matches": 0}
	return scores


# {
#   責務: [record_outcome: 一戦の結果を両種族の集計へ加えます]
#   処理: [1: 両者のmatchesを増やし、引分・左勝ち・右勝ちに応じてdraws・wins・lossesを増やします]
#   引数: [
#     scores: 種族ID別の集計。更新されます（Dictionary）
#     left_id: 左側の種族ID（String）
#     right_id: 右側の種族ID（String）
#     winner: 勝者の種族ID。引分は空文字（String）
#   ]
#   戻り値: [result: なし（void）]
# }
static func record_outcome(scores: Dictionary, left_id: String, right_id: String, winner: String) -> void:
	scores[left_id]["matches"] += 1
	scores[right_id]["matches"] += 1
	if winner.is_empty():
		scores[left_id]["draws"] += 1
		scores[right_id]["draws"] += 1
	elif winner == left_id:
		scores[left_id]["wins"] += 1
		scores[right_id]["losses"] += 1
	else:
		scores[right_id]["wins"] += 1
		scores[left_id]["losses"] += 1


# {
#   責務: [rankings: 勝率・勝数・種族IDの順で順位表を作ります。勝率は4桁に丸めた値で比較します]
#   処理: [1: 各種族の行を作り、勝率降順・勝数降順・種族ID昇順に並べて1始まりのrankを付けます]
#   引数: [
#     species_ids: 選択種族IDの配列（Array）
#     scores: 種族ID別の集計（Dictionary）
#   ]
#   戻り値: [result: species_id・wins・losses・draws・matches・win_rate・rankを持つ行の配列（Array）]
# }
static func rankings(species_ids: Array, scores: Dictionary) -> Array:
	var rows: Array = []
	for id: Variant in species_ids:
		var score: Dictionary = scores[str(id)]
		var matches: int = score["matches"]
		var win_rate := float(score["wins"]) / float(matches) if matches > 0 else 0.0
		(
			rows
			. append(
				{
					"species_id": str(id),
					"wins": score["wins"],
					"losses": score["losses"],
					"draws": score["draws"],
					"matches": matches,
					"win_rate": py_round(win_rate, 4),
				}
			)
		)
	rows.sort_custom(_ranks_before)
	for index in rows.size():
		rows[index]["rank"] = index + 1
	return rows


# {
#   責務: [_ranks_before: 順位表の並べ替えの比較です]
#   処理: [1: 勝率降順、勝数降順、種族ID昇順の順に比較します]
#   引数: [
#     a: 比較する行（Dictionary）
#     b: 比較する行（Dictionary）
#   ]
#   戻り値: [result: aがbより前ならtrue（bool）]
# }
static func _ranks_before(a: Dictionary, b: Dictionary) -> bool:
	if a["win_rate"] != b["win_rate"]:
		return a["win_rate"] > b["win_rate"]
	if a["wins"] != b["wins"]:
		return a["wins"] > b["wins"]
	return str(a["species_id"]) < str(b["species_id"])


# {
#   責務: [resistance_score: 種族定義の耐性段階を合計して耐性スコアにします]
#   処理: [1: resistancesの値をweak -1 / normal 0 / strong 1 / immune 2 / absorb 3に変換して合計します]
#   引数: [definition: 種族定義（Dictionary）]
#   戻り値: [result: 耐性スコアの合計（float）]
# }
static func resistance_score(definition: Dictionary) -> float:
	var total := 0.0
	var resistances: Variant = definition.get("resistances", {})
	if resistances is Dictionary:
		for value: Variant in resistances.values():
			total += float(RESISTANCE_SCORE.get(str(value), 0.0))
	return total


# {
#   責務: [confidence: 対戦数と勝率のずれから、提案の信頼度を決めます]
#   処理: [1: min(1, 対戦数/40) * min(1, ずれ/0.3) を求め、0.65以上high、0.3以上medium、他はlowにします]
#   引数: [
#     evidence: 対戦数（int）
#     deviation: 勝率の0.5からのずれの絶対値（float）
#   ]
#   戻り値: [result: high・medium・lowのいずれか（String）]
# }
static func confidence(evidence: int, deviation: float) -> String:
	var strength := minf(1.0, float(evidence) / 40.0) * minf(1.0, deviation / 0.3)
	if strength >= 0.65:
		return "high"
	return "medium" if strength >= 0.3 else "low"


# {
#   責務: [resistance_candidate: 平均との耐性差と調整方向から、耐性の調整候補を返します]
#   処理: [1: 弱体方向で差が1以上ならweaken、強化方向で差が-1以下ならstrengthen、他はnullを返します]
#   引数: [
#     resistance_delta: 種族の耐性スコアと全種族平均の差（float）
#     direction: 勝率が高い種族は-1、低い種族は1（int）
#     confidence_level: 信頼度（String）
#   ]
#   戻り値: [result: direction・reason・confidenceを持つ辞書。候補なしはnull（Variant）]
# }
static func resistance_candidate(resistance_delta: float, direction: int, confidence_level: String) -> Variant:
	if direction < 0 and resistance_delta >= 1.0:
		return {"direction": "weaken", "reason": "平均より耐性合計が高い", "confidence": confidence_level}
	if direction > 0 and resistance_delta <= -1.0:
		return {"direction": "strengthen", "reason": "平均より耐性合計が低い", "confidence": confidence_level}
	return null


# {
#   責務: [recommendations: 順位表とLv100の能力値・耐性から、能力値と耐性の調整候補を求めます。データは書き換えません]
#   処理: [
#     1: 全種族のLv100能力値平均と耐性スコア平均を求めます
#     2: 対戦数10以上かつ勝率のずれ0.15以上の種族だけを対象にします
#     3: 勝ち過ぎは最も平均より高い能力値の減少、負け過ぎは最も平均より低い能力値の増加を提案します
#   ]
#   引数: [
#     ranking_rows: rankingsの行配列（Array）
#     definitions: 全種族のID別の種族定義（Dictionary）
#     anchor_stats: 全種族のID別のLv100能力値（Dictionary）
#   ]
#   戻り値: [result: 提案の配列。自動適用はされません（Array）]
# }
static func recommendations(ranking_rows: Array, definitions: Dictionary, anchor_stats: Dictionary) -> Array:
	if ranking_rows.is_empty() or definitions.is_empty():
		return []
	# 平均は選択種族ではなく定義済みの全種族で求めます。選択結果によって基準が変わらないようにするためです。
	var ids: Array = definitions.keys()
	# 全種族のLv100能力値の平均を能力値ごとに求めます。
	var average_stats: Dictionary = {}
	for key: String in STAT_KEYS:
		var sum_stats := 0.0
		for id: Variant in ids:
			sum_stats += float(anchor_stats[id][key])
		average_stats[key] = sum_stats / float(ids.size())
	# 全種族の耐性スコアの平均を求めます。
	var resistance_sum := 0.0
	for id: Variant in ids:
		resistance_sum += resistance_score(definitions[id])
	var average_resistance := resistance_sum / float(ids.size())
	var proposals: Array = []
	for row: Dictionary in ranking_rows:
		var species_id := str(row["species_id"])
		var evidence: int = row["matches"]
		var deviation := float(row["win_rate"]) - 0.5
		# 対戦数が少ない種族と勝率のずれが小さい種族は、根拠が弱いため提案しません。
		if evidence < MIN_EVIDENCE or absf(deviation) < MIN_DEVIATION:
			continue
		# 勝ち過ぎなら能力値を下げ、負け過ぎなら上げる向きにします。
		var direction := -1 if deviation > 0 else 1
		var stats: Dictionary = anchor_stats[species_id]
		# 同点は能力値キーの並び順で先のものを選びます（Pythonのmaxと同じ）。
		var stat_key: String = STAT_KEYS[0]
		var best := float(direction) * (float(stats[stat_key]) - float(average_stats[stat_key]))
		for key: String in STAT_KEYS:
			var value := float(direction) * (float(stats[key]) - float(average_stats[key]))
			if value > best:
				best = value
				stat_key = key
		# 調整量は平均との差の一定割合とし、最低1にします。
		var delta := maxi(1, int(py_round(absf(float(stats[stat_key]) - float(average_stats[stat_key])) * DELTA_RATIO, 0)))
		var resistance_delta := resistance_score(definitions[species_id]) - average_resistance
		var level := confidence(evidence, absf(deviation))
		# 能力値と耐性の候補を1件の提案にまとめます。自動適用はしません。
		(
			proposals
			. append(
				{
					"species_id": species_id,
					"anchor_level": 100,
					"reason": "勝率 %.1f%% / %d戦" % [float(row["win_rate"]) * 100.0, evidence],
					"confidence": level,
					"stat_candidate":
					{
						"stat": stat_key,
						"direction": "decrease" if direction < 0 else "increase",
						"level_100_delta": direction * delta,
						"current_level_100": stats[stat_key],
					},
					"resistance_candidate": resistance_candidate(resistance_delta, direction, level),
				}
			)
		)
	return proposals
