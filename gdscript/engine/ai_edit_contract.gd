# {
#   責務: [ai_edit_contract: 個体のAIの行動指針の切り替えと初期化を、入力の辞書を変えずに計画する純粋契約です。保存も乱数も扱いません]
#   フィールド: []
# }
# 設計書: docs/GDScript個体AI変更設計.md
extends RefCounted

const RecordContract = preload("res://engine/monster_record_contract.gd")
# Python正本のTACTICSと同じ順序です。切り替えはこの順に一周します。
const TACTICS := ["balanced", "aggressive", "careful", "variety"]
# 保存済みのIDは変えず、表示するときだけ日本語へ対応付けます（PythonのTACTIC_LABELSと同じ）。
const TACTIC_LABELS := {"balanced": "バランス", "aggressive": "積極的", "careful": "慎重", "variety": "多彩"}


# {
#   責務: [is_tactic: 保存できる行動指針のIDかを判定します]
#   処理: [1: TACTICSに含まれる文字列なら真を返します]
#   引数: [tactic: 行動指針のID（Variant）]
#   戻り値: [result: 定義済みのIDなら真（bool）]
# }
static func is_tactic(tactic: Variant) -> bool:
	return tactic is String and tactic in TACTICS


# {
#   責務: [tactic_label: 行動指針IDを表示用の日本語にします]
#   処理: [1: 対応表にあれば日本語、未知のIDはIDのまま返します]
#   引数: [tactic: 行動指針のID（Variant）]
#   戻り値: [result: 表示用の文字列（String）]
# }
static func tactic_label(tactic: Variant) -> String:
	var key := str(tactic)
	return str(TACTIC_LABELS.get(key, key))


# {
#   責務: [next_tactic: 行動指針をPython正本と同じ順序で次へ進めます]
#   処理: [1: 定義済みのIDならTACTICSの次の位置、未知や欠損なら先頭を基準に次を返し、末尾は先頭へ戻ります]
#   引数: [current: いまの行動指針。未知や欠損も受け取ります（Variant）]
#   戻り値: [result: 次に保存する行動指針のID（String）]
# }
static func next_tactic(current: Variant) -> String:
	var key := str(current)
	var index := TACTICS.find(key) if key in TACTICS else 0
	return TACTICS[(index + 1) % TACTICS.size()]


# {
#   責務: [plan_tactic: 行動指針だけを差し替えたAIの文書を、保存前の計画として作ります]
#   処理: [
#     1: 未知の行動指針は保存せず拒否します
#     2: いまのAIの写しを作り、tacticだけを差し替えます
#     3: すでに同じ行動指針なら、書く必要が無いことを返します
#   ]
#   引数: [
#     ai: いまのAIの文書で、入力は変更しません（Dictionary）
#     tactic: 保存する行動指針のID（String）
#   ]
#   戻り値: [result: 成功時はok・changed・ai、未知のIDはokとmessage（Dictionary）]
# }
static func plan_tactic(ai: Dictionary, tactic: String) -> Dictionary:
	if not is_tactic(tactic):
		return {"ok": false, "message": "未知の行動指針です: " + tactic}
	var planned: Dictionary = ai.duplicate(true)
	planned["tactic"] = tactic
	return {"ok": true, "changed": not same_value(ai, planned), "ai": planned}


# {
#   責務: [plan_reset: 種族のAI傾向に合わせた初期状態へAI文書を戻す計画を作ります。名前やLvは扱いません]
#   処理: [
#     1: いまの行動指針は残し、文字列でなければ既定の値を使います
#     2: 種族のAI傾向から、Python正本と同じ初期のAI文書を作ります
#     3: すでに同じ内容なら、書く必要が無いことを返します
#   ]
#   引数: [
#     ai: いまのAIの文書で、入力は変更しません（Dictionary）
#     profile: 種族のAI傾向（String）
#   ]
#   戻り値: [result: 成功時はok・changed・ai（Dictionary）]
# }
static func plan_reset(ai: Dictionary, profile: String) -> Dictionary:
	var tactic := str(ai.get("tactic", "balanced")) if ai.get("tactic") is String else "balanced"
	var reset: Dictionary = RecordContract.default_ai(profile, tactic)
	return {"ok": true, "changed": not same_value(ai, reset), "ai": reset}


# {
#   責務: [same_value: JSONとして同じ内容かを、整数と小数の型差を無視して比べます]
#   処理: [
#     1: 数値どうしは有限で同じ値なら等しいとします（JSONの読込で整数が小数になるため）
#     2: 辞書と配列は、鍵と順番を含めて要素ごとに比べます
#     3: それ以外は型と値が同じなら等しいとします
#   ]
#   引数: [
#     left: 比べる値（Variant）
#     right: 比べる値（Variant）
#   ]
#   戻り値: [result: 同じ内容なら真（bool）]
# }
static func same_value(left: Variant, right: Variant) -> bool:
	if _is_number(left) and _is_number(right):
		return float(left) == float(right)
	if left is Dictionary and right is Dictionary:
		if left.size() != right.size():
			return false
		for key: Variant in left:
			if not right.has(key) or not same_value(left[key], right[key]):
				return false
		return true
	if left is Array and right is Array:
		if left.size() != right.size():
			return false
		for index in left.size():
			if not same_value(left[index], right[index]):
				return false
		return true
	return typeof(left) == typeof(right) and left == right


# {
#   責務: [_is_number: 値が有限の数値かを判定します]
#   処理: [1: 整数か小数の型で、有限なら真を返します]
#   引数: [value: 判定する値（Variant）]
#   戻り値: [result: 有限の数値なら真（bool）]
# }
static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
