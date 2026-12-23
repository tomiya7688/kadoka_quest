# {
#   責務: [experience_rules: 経験値の設定の検査と、必要経験値・撃破経験値・レベル上昇の計算を行う純粋ロジックです。読み書きはしません。]
#   フィールド: []
# }
extends RefCounted

const RULES_PATH := "data/balance/experience.json"
const MAX_LEVEL := 100
const DEFAULT_CURVE := "normal"
# 浮動小数点で整数を正確に表せる上限です。これを超える経験値は不正な値とします。
const MAX_EXPERIENCE := 9007199254740991.0
# 設定の整数の上限です。掛け算が64bitの範囲を超えないようにします。
const MAX_SETTING := 1000000


# {
#   責務: [validate: data/balance/experience.jsonの内容を検査し、整数にそろえた設定を返します]
#   処理: [
#     1: 版が1で、通常の敵の勝利加算とレベルあたりの点が0以上の整数であることを確かめます
#     2: 曲線が正の整数の辞書で、normalを含むことを確かめます
#   ]
#   引数: [data: 読み込んだJSONの値（Variant）]
#   戻り値: [result: 成功時はokとrules（victory_bonus・per_level・curves）、失敗時はokと理由message（Dictionary）]
# }
static func validate(data: Variant) -> Dictionary:
	if not data is Dictionary or not _whole(data.get("schema_version"), 1) or int(data["schema_version"]) != 1:
		return _invalid("版が1ではありません")
	var normal: Variant = data.get("normal_enemy")
	if not normal is Dictionary or not _whole(normal.get("victory_bonus"), 0) or not _whole(normal.get("per_level"), 0):
		return _invalid("normal_enemyが不正です")
	var curves: Variant = data.get("curves")
	if not curves is Dictionary or not curves.has(DEFAULT_CURVE):
		return _invalid("curvesにnormalがありません")
	var checked: Dictionary = {}
	for name: Variant in curves:
		if not _whole(curves[name], 1):
			return _invalid("曲線の値が正の整数ではありません: " + str(name))
		checked[str(name)] = int(curves[name])
	var rules := {"victory_bonus": int(normal["victory_bonus"]), "per_level": int(normal["per_level"]), "curves": checked}
	return {"ok": true, "rules": rules}


# {
#   責務: [required: 次のレベルまでに要る経験値（今のレベル × 曲線の値）を返します]
#   処理: [1: 曲線の名前が無いか未知の時はnormalの値を使います]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     level: 今のレベル（int）
#     curve: 種族のexperience_curve（Variant）
#   ]
#   戻り値: [result: 必要経験値（int）]
# }
static func required(rules: Dictionary, level: int, curve: Variant) -> int:
	var curves: Dictionary = rules["curves"]
	var name: String = curve if curve is String and curves.has(curve) else DEFAULT_CURVE
	return level * int(curves[name])


# {
#   責務: [remaining: 次のレベルまでの残りの経験値を返します]
#   処理: [1: Lv100は-1、それ以外は必要経験値との差（0未満は0）を返します]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     level: 今のレベル（int）
#     experience: 今の経験値（int）
#     curve: 種族のexperience_curve（Variant）
#   ]
#   戻り値: [result: 残りの経験値。最大レベルは-1（int）]
# }
static func remaining(rules: Dictionary, level: int, experience: int, curve: Variant) -> int:
	if level >= MAX_LEVEL:
		return -1
	return maxi(0, required(rules, level, curve) - experience)


# {
#   責務: [experience_value: 個体の保存値から経験値を取り出します。欠損だけを0とし、不正な値は拒否します]
#   処理: [1: experienceが無ければ0、0以上の整数ならその値、ほか（負・小数・文字列など）は-1を返します]
#   引数: [monster: monster.jsonの内容（Dictionary）]
#   戻り値: [result: 経験値。不正な値は-1（int）]
# }
static func experience_value(monster: Dictionary) -> int:
	if not monster.has("experience"):
		return 0
	var value: Variant = monster["experience"]
	return int(value) if _whole(value, 0, MAX_EXPERIENCE) else -1


# {
#   責務: [defeat_experience: 種族のexperience_rewardの整数係数から、撃破経験値を計算します。式の文字列は実行しません]
#   処理: [1: base・per_levelが0以上、squared_divisorが1以上の整数なら、base + Lv×per_level + Lv²÷squared_divisor（切り捨て）を返します]
#   引数: [
#     level: 倒した敵のレベル（int）
#     reward: 種族のexperience_reward（Variant）
#   ]
#   戻り値: [result: 経験値。設定が無いか不正な時は-1（int）]
# }
static func defeat_experience(level: int, reward: Variant) -> int:
	if not reward is Dictionary:
		return -1
	if (
		not _whole(reward.get("base"), 0)
		or not _whole(reward.get("per_level"), 0)
		or not _whole(reward.get("squared_divisor"), 1)
	):
		return -1
	@warning_ignore("integer_division")
	var squared: int = level * level / int(reward["squared_divisor"])
	return int(reward["base"]) + level * int(reward["per_level"]) + squared


# {
#   責務: [defeated: 戦闘終了時の敵のうち、倒した敵（逃げておらずHPが0以下）のレベルと経験値設定を返します]
#   処理: [1: 敵のsnapshotを順に調べ、倒した敵だけをidで引いた情報へ置き換えます。情報の無いidは数えません]
#   引数: [
#     enemies: 戦闘Sessionの敵のsnapshot（identity・hp・fledを持つ辞書）の配列（Array）
#     details: 敵の個体idから{level, reward}への辞書（Dictionary）
#   ]
#   戻り値: [result: {level, reward}の配列（Array）]
# }
static func defeated(enemies: Array, details: Dictionary) -> Array:
	var result: Array = []
	for member: Dictionary in enemies:
		var id: String = member["identity"]["id"]
		if not member["fled"] and int(member["hp"]) <= 0 and details.has(id):
			result.append(details[id])
	return result


# {
#   責務: [battle_total: 倒した敵の経験値を合計し、通常の敵がいた戦闘には勝利の加算を1回だけ足します]
#   処理: [
#     1: 式を持つ敵は式の値を足します
#     2: ほかの敵はレベル × per_levelを足し、1体でもいれば最後にvictory_bonusを足します
#   ]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     enemies: 倒した敵の{level, reward}の配列（Array）
#   ]
#   戻り値: [result: 味方1体が受け取る経験値（int）]
# }
static func battle_total(rules: Dictionary, enemies: Array) -> int:
	var total := 0
	var has_normal := false
	for enemy: Dictionary in enemies:
		var custom := defeat_experience(int(enemy["level"]), enemy.get("reward"))
		if custom < 0:
			total += int(enemy["level"]) * int(rules["per_level"])
			has_normal = true
		else:
			total += custom
	return total + (int(rules["victory_bonus"]) if has_normal else 0)


# {
#   責務: [apply: 経験値を加え、必要経験値を超える分だけレベルを上げた結果を返します]
#   処理: [
#     1: Lv100は受け取らず、そのまま返します
#     2: 加えた経験値が必要経験値以上の間、使った分を引いてレベルを上げます。Lv100になった時の余りは残します
#   ]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     level: 今のレベル（int）
#     experience: 今の経験値（int）
#     gained: 加える経験値（int）
#     curve: 種族のexperience_curve（Variant）
#   ]
#   戻り値: [result: levelとexperience（Dictionary）]
# }
static func apply(rules: Dictionary, level: int, experience: int, gained: int, curve: Variant) -> Dictionary:
	if level >= MAX_LEVEL:
		return {"level": level, "experience": experience}
	var total := experience + gained
	while level < MAX_LEVEL and total >= required(rules, level, curve):
		total -= required(rules, level, curve)
		level += 1
	return {"level": level, "experience": total}


# {
#   責務: [_whole: 値が指定範囲内の整数の数値か判定します]
#   処理: [1: intか、有限で小数部のないfloatで、下限以上・上限以下なら真にします]
#   引数: [
#     value: 判定する値（Variant）
#     minimum: 下限（float）
#     maximum: 上限（float）
#   ]
#   戻り値: [result: 条件を満たす整数ならtrue（bool）]
# }
static func _whole(value: Variant, minimum: float, maximum: float = MAX_SETTING) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number == floorf(number) and number >= minimum and number <= maximum


# {
#   責務: [_invalid: 設定の拒否結果を作ります]
#   処理: [1: 共通の前置きに理由を付けます]
#   引数: [reason: 拒否の理由（String）]
#   戻り値: [result: okがfalseとmessageを持つ辞書（Dictionary）]
# }
static func _invalid(reason: String) -> Dictionary:
	return {"ok": false, "message": "経験値の設定が不正です（%s）" % reason}
