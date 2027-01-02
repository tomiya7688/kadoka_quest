# {
#   責務: [battle_consumable_contract: 戦闘用の一時強化・弱体化・補助消耗品に関する純粋ロジック契約。ファイルI/Oや描画は行いません]
#   フィールド: []
# }
extends RefCounted

const CATALOG_PATH := "data/items/battle_consumables.json"
const VALID_CATEGORIES := ["stat_buff", "stat_debuff", "escape_assist", "encounter_assist"]
const VALID_USAGE_SCOPES := ["battle_only", "field_only", "field_or_battle"]
const VALID_TARGETS := ["ally_single", "enemy_single", "party", "self"]
const VALID_STACK_RULES := ["max_multiplier_and_extend", "min_multiplier_and_extend", "refresh", "instant"]
const VALID_STATS := ["attack", "defense", "speed", "magic"]

# {
#   責務: [ALLOWED_STACK_RULES_BY_CATEGORY: 分類ごとに正しく扱える重ね掛け規則の一覧を定義します]
#   処理: [
#     1: 強化・弱体化・遭遇補助の継続効果は、倍率の向きが合う規則だけを許します
#     2: 逃走補助は即時効果の規則だけを許します
#   ]
#   引数: []
#   戻り値: [result: 分類をキーに許可規則の配列を返す定数辞書（Dictionary）]
# }
const ALLOWED_STACK_RULES_BY_CATEGORY := {
	# 強化は倍率を上げる向きなので最大値を採用する。上書きのrefreshも継続効果として正しく扱える。
	"stat_buff": ["max_multiplier_and_extend", "refresh"],
	# 弱体化は倍率を下げる向きなので最小値を採用する。min以外を許すと弱体化が弱まるため拒否する。
	"stat_debuff": ["min_multiplier_and_extend", "refresh"],
	# 逃走補助は持続を持たず、apply_stack_ruleが常に即時効果として返すため instant 以外は拒否する。
	"escape_assist": ["instant"],
	# 遭遇率の補助は倍率を上げる向きなので最大値を採用する。
	"encounter_assist": ["max_multiplier_and_extend", "refresh"],
}


# {
#   責務: [parse_catalog: 戦闘用消耗品カタログのJSON文書を検証・正規化します]
#   処理: [
#     1: 文書の形と schema_version（1のみ）を確認し、不正なら1件も読まず文書全体を失敗にします
#     2: items辞書を確認し、不正な行は警告を記録して読み飛ばします
#     3: 各消耗品定義のカテゴリ・対象・倍率・持続・重ね掛け規則を正規化します
#   ]
#   引数: [document: 読み込んだbattle_consumables.json相当の値（Variant）]
#   戻り値: [result: ok・items（正規化済み消耗品辞書）・warnings（警告一覧）（Dictionary）]
# }
static func parse_catalog(document: Variant) -> Dictionary:
	var items := {}
	var warnings: Array[String] = []
	# 文書全体が壊れている場合は1件も読まず、呼び出し側に失敗を返す。
	if not document is Dictionary:
		warnings.append("battle_consumables文書が辞書ではありません。")
		return {"ok": false, "items": items, "warnings": warnings}
	# 版の違う文書は項目の意味が変わりうるため、行を読む前に全体を拒否する。警告は1件に絞り、理由を項目名で示す。
	if not _is_schema_version_one(document.get("schema_version")):
		warnings.append("schema_versionが1ではありません。")
		return {"ok": false, "items": items, "warnings": warnings}
	var raw_items: Variant = document.get("items")
	if not raw_items is Dictionary:
		warnings.append("items辞書が見つかりません。")
		return {"ok": false, "items": items, "warnings": warnings}
	# 1件の不正で全体を止めず、その行だけ警告して除外する。除外された定義は使用時にunknown_itemになる。
	for item_id: Variant in raw_items:
		if not item_id is String or str(item_id).is_empty():
			warnings.append("空または非文字列の消耗品IDを無視しました。")
			continue
		var normalized := _normalize_item(str(item_id), raw_items[item_id])
		if not normalized["ok"]:
			warnings.append(str(normalized["message"]))
			continue
		items[str(item_id)] = normalized["item"]
	return {"ok": true, "items": items, "warnings": warnings}


# {
#   責務: [_normalize_item: 1件の戦闘用消耗品定義を検証・正規化します]
#   処理: [
#     1: カテゴリ・使用場面・対象・重ね掛け規則の妥当性を確認します
#     2: カテゴリと重ね掛け規則の組合せを分類ごとの許可表と照合し、表にない組合せを拒否します
#     3: カテゴリ別の数値パラメータを型・有限性・範囲の順に検証して辞書化します
#   ]
#   引数: [
#     item_id: 消耗品ID（String）
#     entry: 定義候補（Variant）
#   ]
#   戻り値: [result: ok=trueとitem、またはok=falseとmessage（Dictionary）]
# }
static func _normalize_item(item_id: String, entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {"ok": false, "message": "消耗品定義が辞書ではありません: " + item_id}
	var category := str(entry.get("category", ""))
	if category not in VALID_CATEGORIES:
		return {"ok": false, "message": "categoryが不正です: " + item_id}
	var usage_scope := str(entry.get("usage_scope", "battle_only"))
	if usage_scope not in VALID_USAGE_SCOPES:
		return {"ok": false, "message": "usage_scopeが不正です: " + item_id}
	var target := str(entry.get("target", "ally_single"))
	if target not in VALID_TARGETS:
		return {"ok": false, "message": "targetが不正です: " + item_id}
	var stack_rule := str(entry.get("stack_rule", "max_multiplier_and_extend"))
	if stack_rule not in VALID_STACK_RULES:
		return {"ok": false, "message": "stack_ruleが不正です: " + item_id}
	# 組合せを先に確かめる。逃走補助に継続用の規則を付けた定義などを通すと、使用時に効果が消えたまま成功するため。
	var allowed_rules: Array = ALLOWED_STACK_RULES_BY_CATEGORY[category]
	if stack_rule not in allowed_rules:
		return {"ok": false, "message": "stack_ruleがcategoryに対して許されない組合せです: " + item_id}
	var raw_duration: Variant = entry.get("duration", 0)
	if not _non_negative_integer(raw_duration):
		return {"ok": false, "message": "durationが不正です: " + item_id}
	var duration := int(raw_duration)
	var item := {
		"id": item_id,
		"name": str(entry.get("name", item_id)),
		"category": category,
		"usage_scope": usage_scope,
		"target": target,
		"duration": duration,
		"stack_rule": stack_rule,
		"boss_blocked": bool(entry.get("boss_blocked", false)),
		"description": str(entry.get("description", "")),
	}
	# 小数の効果値は、NANや無限大が範囲の比較を素通りするため、範囲の検査より前に型と有限性を確かめる。
	if category == "stat_buff" or category == "stat_debuff":
		var stat := str(entry.get("stat", ""))
		if stat not in VALID_STATS:
			return {"ok": false, "message": "statが不正です: " + item_id}
		var raw_mult: Variant = entry.get("multiplier", null)
		if not _is_finite_number(raw_mult) or float(raw_mult) <= 0.0:
			return {"ok": false, "message": "multiplierが不正です: " + item_id}
		if duration <= 0:
			return {"ok": false, "message": "バフ/デバフのdurationは1以上が必要です: " + item_id}
		var mult := float(raw_mult)
		if category == "stat_buff" and mult <= 1.0:
			return {"ok": false, "message": "stat_buffのmultiplierは1.0より大きい値が必要です: " + item_id}
		if category == "stat_debuff" and mult >= 1.0:
			return {"ok": false, "message": "stat_debuffのmultiplierは1.0未満が必要です: " + item_id}
		item["stat"] = stat
		item["multiplier"] = mult
	elif category == "escape_assist":
		var raw_bonus: Variant = entry.get("escape_bonus", null)
		if not _is_finite_number(raw_bonus) or float(raw_bonus) <= 0.0:
			return {"ok": false, "message": "escape_bonusが不正です: " + item_id}
		item["escape_bonus"] = float(raw_bonus)
	elif category == "encounter_assist":
		var raw_rate: Variant = entry.get("encounter_rate_multiplier", null)
		if not _is_finite_number(raw_rate) or float(raw_rate) <= 0.0:
			return {"ok": false, "message": "encounter_rate_multiplierが不正です: " + item_id}
		if duration <= 0:
			return {"ok": false, "message": "encounter_assistのdurationは1以上が必要です: " + item_id}
		item["encounter_rate_multiplier"] = float(raw_rate)
	return {"ok": true, "item": item}


# {
#   責務: [can_use: 現在の所持品・戦闘状況・対象状態から消耗品の使用可否を判定します]
#   処理: [
#     1: ID形式とカタログ登録を確認します
#     2: 所持不足・戦闘外制限・ボス戦制限・戦闘不能対象を順に検査して拒否理由を返します
#   ]
#   引数: [
#     item_id: 使用する消耗品ID（Variant）
#     catalog: 正規化済み消耗品辞書（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#     context: 使用状況辞書（in_battle・is_boss_battle・target_aliveなど）（Dictionary）
#   ]
#   戻り値: [result: ok=trueとitem、またはok=false・error・message（Dictionary）]
# }
static func can_use(item_id: Variant, catalog: Dictionary, inventory: Dictionary, context: Dictionary = {}) -> Dictionary:
	# 不正なIDは辞書の検索に使う前に弾く。型の違う値を検索へ渡すと呼び出し側の誤りが未登録IDと区別できなくなるため、専用の拒否で返す。
	if not item_id is String or str(item_id).is_empty():
		return _reject("invalid_item_id", "消耗品IDが不正です。")
	var id := str(item_id)
	if not catalog.has(id):
		return _reject("unknown_item", "未登録の消耗品です: " + id)
	var item: Dictionary = catalog[id]
	var owned := int(inventory.get(id, 0))
	if owned < 1:
		return _reject("insufficient_item", "所持数が不足しています: " + id)
	# 使用場面の制限は、戦闘中と戦闘外で効果の意味が変わるため、所持数の次に確認する。
	var in_battle := bool(context.get("in_battle", true))
	var usage_scope := str(item.get("usage_scope", "battle_only"))
	if usage_scope == "battle_only" and not in_battle:
		return _reject("battle_only", "戦闘中のみ使用できます: " + id)
	if usage_scope == "field_only" and in_battle:
		return _reject("field_only", "フィールド中のみ使用できます: " + id)
	# ボス戦では逃走補助を使わせない。ボスからの逃走を消耗品で成立させないための制限。
	var is_boss_battle := bool(context.get("is_boss_battle", false))
	if bool(item.get("boss_blocked", false)) and is_boss_battle:
		return _reject("boss_escape_blocked", "ボス戦では使用できません: " + id)
	# 対象が戦闘不能なら、味方・敵の単体対象への使用を拒否する。対象情報が無い呼び出しは検査を省く。
	var target := str(item.get("target", "ally_single"))
	if (target == "ally_single" or target == "enemy_single") and context.has("target_alive"):
		if not bool(context.get("target_alive", true)):
			return _reject("target_defeated", "戦闘不能の対象には使用できません。")
	return {"ok": true, "item": item}


# {
#   責務: [apply_stack_rule: 既存効果と新規消耗品効果に重ね掛け規則を適用し、新しい効果辞書を返します]
#   処理: [
#     1: instant規則は持続なしの即時効果辞書を返します
#     2: 分類とstatが両方一致する既存効果がある場合だけ、規則（max/min倍率と期間延長またはrefresh）で統合します
#     3: 一致しない既存効果は無視し、消耗品自身の倍率と持続を返します（遭遇補助はstatを持たないため分類だけで一致します）
#   ]
#   引数: [
#     existing_effect: 同じ対象に適用中の同種効果辞書（なければ空）（Dictionary）
#     item: 正規化済み消耗品定義（Dictionary）
#   ]
#   戻り値: [result: 統合後の新しい効果辞書（Dictionary）]
# }
static func apply_stack_rule(existing_effect: Dictionary, item: Dictionary) -> Dictionary:
	var category := str(item.get("category", ""))
	var stack_rule := str(item.get("stack_rule", "max_multiplier_and_extend"))
	# 逃走補助は持続を持たないため、規則に関係なく即時効果として返す。
	if stack_rule == "instant" or category == "escape_assist":
		return {
			"category": category,
			"escape_bonus": float(item.get("escape_bonus", 0.0)),
			"boss_blocked": bool(item.get("boss_blocked", true)),
			"remaining_turns": 0,
			"stack_rule": "instant",
		}
	var new_turns := int(item.get("duration", 0))
	var new_mult := float(item.get("multiplier", item.get("encounter_rate_multiplier", 1.0)))
	# 分類だけでは、攻撃強化と防御の粉のように別の能力の効果が混ざるため、statも一致する時だけ統合する。
	# 遭遇補助はstatを持たないので、両方とも空文字で一致し、従来どおり統合される。
	var has_existing := (
		not existing_effect.is_empty()
		and str(existing_effect.get("category", "")) == category
		and str(existing_effect.get("stat", "")) == str(item.get("stat", ""))
	)
	var final_mult := new_mult
	var final_turns := new_turns
	if has_existing:
		var old_mult := float(existing_effect.get("multiplier", new_mult))
		var old_turns := int(existing_effect.get("remaining_turns", 0))
		# 倍率は規則の向きで強い方を残し、持続は長い方を残す。再使用で効果が縮まないようにするため。
		if stack_rule == "max_multiplier_and_extend":
			final_mult = maxf(old_mult, new_mult)
			final_turns = maxi(old_turns, new_turns)
		elif stack_rule == "min_multiplier_and_extend":
			final_mult = minf(old_mult, new_mult)
			final_turns = maxi(old_turns, new_turns)
		elif stack_rule == "refresh":
			# refreshは既存値を捨てて新規値で置き換える。
			final_mult = new_mult
			final_turns = new_turns
	var effect := {
		"category": category,
		"multiplier": final_mult,
		"remaining_turns": final_turns,
		"stack_rule": stack_rule,
		"source_item_id": str(item.get("id", "")),
	}
	if item.has("stat"):
		effect["stat"] = str(item["stat"])
	return effect


# {
#   責務: [use_item: 消耗品の使用可否を検査し、1個消費と効果適用結果を非破壊で返します]
#   処理: [
#     1: can_useで拒否された場合は元の所持品を変更せずそのまま返します
#     2: 所持品辞書を複製して対象アイテムを1個減算（0個ならキー削除）します
#     3: apply_stack_ruleで計算した純粋効果辞書とともに結果を返します
#   ]
#   引数: [
#     item_id: 使用する消耗品ID（Variant）
#     catalog: 正規化済み消耗品辞書（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#     context: 使用状況辞書（in_battle・is_boss_battle・target_alive・existing_effectなど）（Dictionary）
#   ]
#   戻り値: [result: ok=true・item_id・item・inventory・consumed・effect・stack_rule、または理由付き拒否（Dictionary）]
# }
static func use_item(item_id: Variant, catalog: Dictionary, inventory: Dictionary, context: Dictionary = {}) -> Dictionary:
	# 拒否時は所持品に触らず返す。検査の前に減らすと、使えなかった消耗品が消えるため。
	var check := can_use(item_id, catalog, inventory, context)
	if not check["ok"]:
		return check
	var id := str(item_id)
	var item: Dictionary = check["item"]
	# 呼び出し側の所持品を書き換えないよう複製してから1個減らす。0個になったキーは残さない。
	var next_inventory := inventory.duplicate(true)
	var remaining := int(next_inventory.get(id, 0)) - 1
	if remaining > 0:
		next_inventory[id] = remaining
	else:
		next_inventory.erase(id)
	var existing: Variant = context.get("existing_effect", {})
	var existing_dict: Dictionary = existing if existing is Dictionary else {}
	var effect := apply_stack_rule(existing_dict, item)
	return {
		"ok": true,
		"item_id": id,
		"item": item,
		"inventory": next_inventory,
		"consumed": 1,
		"effect": effect,
		"stack_rule": str(item.get("stack_rule", "")),
	}


# {
#   責務: [_reject: 統一形式の拒否結果辞書を生成します]
#   処理: [1: ok=falseとエラーコード・説明文の辞書を返します]
#   引数: [
#     error_code: 機械判定用エラーコード（String）
#     message: 利用者向け説明文（String）
#   ]
#   戻り値: [result: 拒否結果辞書（Dictionary）]
# }
static func _reject(error_code: String, message: String) -> Dictionary:
	return {"ok": false, "error": error_code, "message": message}


# {
#   責務: [_is_schema_version_one: 文書の版が1（整数の1、またはJSON由来の1.0）か判定します]
#   処理: [
#     1: intは1と等しいかだけを確認します
#     2: floatは有限であることを確かめてから1.0と等しいかを確認します
#     3: null（欠落）・真偽値・文字列などは版として認めず拒否します
#   ]
#   引数: [value: 文書のschema_version（Variant）]
#   戻り値: [result: 版が1ならtrue（bool）]
# }
static func _is_schema_version_one(value: Variant) -> bool:
	# 真偽値はGDScriptでint・floatのどちらでもないため、下の判定で拒否される。trueを1とみなさないための前提。
	if value is int:
		return value == 1
	if value is float:
		return is_finite(value) and value == 1.0
	return false


# {
#   責務: [_is_finite_number: 値が有限な数値（整数または有限の小数）か判定します]
#   処理: [
#     1: intはそのまま有限な数値として扱います
#     2: floatは NAN・無限大を除外して判定します
#     3: それ以外の型（null・文字列など）は数値でないとして拒否します
#   ]
#   引数: [value: 検証対象（Variant）]
#   戻り値: [result: 有限な数値ならtrue（bool）]
# }
static func _is_finite_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return is_finite(value)
	return false


# {
#   責務: [_non_negative_integer: 値が0以上の整数表現か判定します]
#   処理: [1: intまたは小数部なしのfloatかつ0以上か確認します]
#   引数: [value: 検証対象（Variant）]
#   戻り値: [result: 0以上の整数表現ならtrue（bool）]
# }
static func _non_negative_integer(value: Variant) -> bool:
	if value is int:
		return value >= 0
	if value is float:
		return is_finite(value) and value >= 0.0 and floor(value) == value
	return false
