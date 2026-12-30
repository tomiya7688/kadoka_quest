# {
#   責務: [cooking_contract: 食材の料理・加工システムに関する純粋ロジック契約。ファイルI/Oや描画は行いません]
#   フィールド: []
# }
extends RefCounted

const RECIPES_PATH := "data/cooking/recipes.json"
const PREFERENCE_MULTIPLIERS := {
	"favorite": 1.5,
	"like": 1.25,
	"normal": 1.0,
	"dislike": 0.75,
}


# {
#   責務: [parse_recipes: 料理レシピのJSON文書を検証・正規化し、利用可能なレシピ定義一覧を返します]
#   処理: [
#     1: 文書とrecipes辞書を確認し、不正な行は警告を記録して読み飛ばします
#     2: 必須項目（ingredients・result_item_id・result_qty・heal_hp・food_tags）を検証して正規化します
#   ]
#   引数: [document: 読み込んだrecipes.json相当の値（Variant）]
#   戻り値: [result: ok・recipes（正規化済みレシピ辞書）・warnings（警告一覧）（Dictionary）]
# }
static func parse_recipes(document: Variant) -> Dictionary:
	var recipes := {}
	var warnings: Array[String] = []
	if not document is Dictionary:
		warnings.append("recipes文書が辞書ではありません。")
		return {"ok": false, "recipes": recipes, "warnings": warnings}
	var raw_recipes: Variant = document.get("recipes")
	if not raw_recipes is Dictionary:
		warnings.append("recipes辞書が見つかりません。")
		return {"ok": false, "recipes": recipes, "warnings": warnings}
	for recipe_id: Variant in raw_recipes:
		if not recipe_id is String or str(recipe_id).is_empty():
			warnings.append("空または非文字列のレシピIDを無視しました。")
			continue
		var entry: Variant = raw_recipes[recipe_id]
		var normalized := _normalize_recipe(str(recipe_id), entry)
		if not normalized["ok"]:
			warnings.append(str(normalized["message"]))
			continue
		recipes[str(recipe_id)] = normalized["recipe"]
	return {"ok": true, "recipes": recipes, "warnings": warnings}


# {
#   責務: [_normalize_recipe: 1件の料理レシピ定義を検証・正規化します]
#   処理: [1: 必要素材・生成物・回復量・食嗜好タグを検証して正規化済み辞書を返します]
#   引数: [
#     recipe_id: レシピID（String）
#     entry: 定義候補（Variant）
#   ]
#   戻り値: [result: ok=trueとrecipe、またはok=falseとmessage（Dictionary）]
# }
static func _normalize_recipe(recipe_id: String, entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {"ok": false, "message": "レシピ定義が辞書ではありません: " + recipe_id}
	var raw_ingredients: Variant = entry.get("ingredients")
	if not raw_ingredients is Dictionary or raw_ingredients.is_empty():
		return {"ok": false, "message": "ingredientsが不正です: " + recipe_id}
	var ingredients := {}
	for item_id: Variant in raw_ingredients:
		if not item_id is String or str(item_id).is_empty():
			return {"ok": false, "message": "素材IDが不正です: " + recipe_id}
		var qty: Variant = raw_ingredients[item_id]
		if not _positive_integer(qty):
			return {"ok": false, "message": "素材個数が不正です: " + recipe_id + "." + str(item_id)}
		ingredients[str(item_id)] = int(qty)
	var result_item_id: Variant = entry.get("result_item_id")
	if not result_item_id is String or str(result_item_id).is_empty():
		return {"ok": false, "message": "result_item_idが不正です: " + recipe_id}
	var result_qty: Variant = entry.get("result_qty", 1)
	if not _positive_integer(result_qty):
		return {"ok": false, "message": "result_qtyが不正です: " + recipe_id}
	var heal_hp: Variant = entry.get("heal_hp", 0)
	if not _non_negative_integer(heal_hp):
		return {"ok": false, "message": "heal_hpが不正です: " + recipe_id}
	var food_tags: Array[String] = []
	var raw_tags: Variant = entry.get("food_tags", [])
	if raw_tags is Array:
		for tag: Variant in raw_tags:
			if tag is String and not str(tag).is_empty() and str(tag) not in food_tags:
				food_tags.append(str(tag))
	var recipe := {
		"id": recipe_id,
		"name": str(entry.get("name", recipe_id)),
		"ingredients": ingredients,
		"result_item_id": str(result_item_id),
		"result_qty": int(result_qty),
		"heal_hp": int(heal_hp),
		"food_tags": food_tags,
		"description": str(entry.get("description", "")),
	}
	return {"ok": true, "recipe": recipe}


# {
#   責務: [can_cook: 現在の所持品で指定レシピを料理できるか判定し、不足素材を返します]
#   処理: [1: レシピの必要素材ごとに所持数を確認し、不足があればmissingへ記録します]
#   引数: [
#     recipe: 正規化済みレシピ定義（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#   ]
#   戻り値: [result: ok=true、またはok=false・error・missing・message（Dictionary）]
# }
static func can_cook(recipe: Dictionary, inventory: Dictionary) -> Dictionary:
	if recipe.is_empty():
		return {"ok": false, "error": "invalid_recipe", "missing": {}, "message": "レシピが見つかりません。"}
	var ingredients: Variant = recipe.get("ingredients")
	if not ingredients is Dictionary or ingredients.is_empty():
		return {"ok": false, "error": "invalid_recipe", "missing": {}, "message": "レシピの素材定義が不正です。"}
	var missing := {}
	for item_id: Variant in ingredients:
		var required := int(ingredients[item_id])
		var owned := int(inventory.get(item_id, 0))
		if owned < required:
			missing[str(item_id)] = required - owned
	if not missing.is_empty():
		return {
			"ok": false,
			"error": "missing_ingredients",
			"missing": missing,
			"message": "素材が足りません。",
		}
	return {"ok": true}


# {
#   責務: [cook: 必要素材を消費して生成物を付与した新しい所持品辞書を返します（純粋非破壊）]
#   処理: [
#     1: レシピ存在確認とcan_cookで作成可否を検証します
#     2: 入力inventoryを変更せず、素材を減算し生成物を加算した写しを返します
#   ]
#   引数: [
#     recipe_id: 実行するレシピID（String）
#     recipes: 正規化済みレシピ定義辞書（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#   ]
#   戻り値: [result: 成功時はok・recipe_id・inventory・consumed・result_item_id・result_qty・recipe、失敗時はok=false・error・missing・message（Dictionary）]
# }
static func cook(recipe_id: String, recipes: Dictionary, inventory: Dictionary) -> Dictionary:
	if not recipes.has(recipe_id):
		return {"ok": false, "error": "unknown_recipe", "missing": {}, "message": "未知のレシピです: " + recipe_id}
	var recipe: Dictionary = recipes[recipe_id]
	var check := can_cook(recipe, inventory)
	if not check["ok"]:
		return check
	var next_inventory := inventory.duplicate(true)
	var consumed := {}
	var ingredients: Dictionary = recipe["ingredients"]
	for item_id: Variant in ingredients:
		var key := str(item_id)
		var required := int(ingredients[item_id])
		var remaining := int(next_inventory.get(key, 0)) - required
		if remaining <= 0:
			next_inventory.erase(key)
		else:
			next_inventory[key] = remaining
		consumed[key] = required
	var result_item_id := str(recipe["result_item_id"])
	var result_qty := int(recipe["result_qty"])
	next_inventory[result_item_id] = int(next_inventory.get(result_item_id, 0)) + result_qty
	return {
		"ok": true,
		"recipe_id": recipe_id,
		"inventory": next_inventory,
		"consumed": consumed,
		"result_item_id": result_item_id,
		"result_qty": result_qty,
		"recipe": recipe,
	}


# {
#   責務: [preference_multiplier: 食嗜好区分に対応する回復量倍率を返します]
#   処理: [1: favorite・like・normal・dislikeを倍率へ変換し、未知区分は1.0とします]
#   引数: [preference: 食嗜好区分（String）]
#   戻り値: [result: 回復量倍率（float）]
# }
static func preference_multiplier(preference: String) -> float:
	if PREFERENCE_MULTIPLIERS.has(preference):
		return float(PREFERENCE_MULTIPLIERS[preference])
	return 1.0


# {
#   責務: [resolve_preference: レシピのfood_tagsと種族の嗜好マップから食嗜好区分を決定します]
#   処理: [
#     1: レシピの各タグがspecies_preferencesに定義されていれば倍率を比較します
#     2: 一致タグがあれば最も高い倍率の区分を返し、無ければnormalを返します
#   ]
#   引数: [
#     recipe: 正規化済みレシピ定義（Dictionary）
#     species_preferences: タグIDをキー、favorite/like/normal/dislikeを値とする辞書（Dictionary）
#   ]
#   戻り値: [result: 食嗜好区分（String）]
# }
static func resolve_preference(recipe: Dictionary, species_preferences: Dictionary) -> String:
	var tags: Array = recipe.get("food_tags", [])
	var found := false
	var best_pref := "normal"
	var best_mult := -1.0
	for tag: Variant in tags:
		var key := str(tag)
		if not species_preferences.has(key):
			continue
		var pref := str(species_preferences[key])
		if not PREFERENCE_MULTIPLIERS.has(pref):
			continue
		var mult := float(PREFERENCE_MULTIPLIERS[pref])
		if not found or mult > best_mult:
			found = true
			best_pref = pref
			best_mult = mult
	return best_pref if found else "normal"


# {
#   責務: [effective_heal_hp: 食嗜好区分に応じた料理のHP回復量を算出します]
#   処理: [1: 基礎heal_hpにpreference_multiplierを掛けて丸め、基礎回復量が正なら最低1を保証します]
#   引数: [
#     recipe: 正規化済みレシピ定義（Dictionary）
#     preference: 食嗜好区分（String）
#   ]
#   戻り値: [result: 補正後HP回復量（int）]
# }
static func effective_heal_hp(recipe: Dictionary, preference: String) -> int:
	var base := int(recipe.get("heal_hp", 0))
	if base <= 0:
		return 0
	var mult := preference_multiplier(preference)
	return maxi(1, int(round(float(base) * mult)))


# {
#   責務: [effective_heal_for_preferences: 種族嗜好マップから区分・倍率・補正後HP回復量をまとめて返します]
#   処理: [1: resolve_preference・preference_multiplier・effective_heal_hpを組み合わせて結果を返します]
#   引数: [
#     recipe: 正規化済みレシピ定義（Dictionary）
#     species_preferences: タグIDをキーとした嗜好辞書（Dictionary）
#   ]
#   戻り値: [result: preference・multiplier・heal_hpを持つ辞書（Dictionary）]
# }
static func effective_heal_for_preferences(recipe: Dictionary, species_preferences: Dictionary) -> Dictionary:
	var pref := resolve_preference(recipe, species_preferences)
	return {
		"preference": pref,
		"multiplier": preference_multiplier(pref),
		"heal_hp": effective_heal_hp(recipe, pref),
	}


# {
#   責務: [_finite_number: 値が有限な数値か判定します]
#   処理: [1: intまたはfloatでis_finiteが真か確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 有限数値ならtrue（bool）]
# }
static func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


# {
#   責務: [_positive_integer: 値が正の整数か判定します]
#   処理: [1: 有限数値で小数部がなく0より大きいか確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 正の整数ならtrue（bool）]
# }
static func _positive_integer(value: Variant) -> bool:
	return _finite_number(value) and float(value) > 0.0 and float(value) == floorf(float(value))


# {
#   責務: [_non_negative_integer: 値が0以上の整数か判定します]
#   処理: [1: 有限数値で小数部がなく0以上か確認します]
#   引数: [value: 判定対象（Variant）]
#   戻り値: [result: 0以上の整数ならtrue（bool）]
# }
static func _non_negative_integer(value: Variant) -> bool:
	return _finite_number(value) and float(value) >= 0.0 and float(value) == floorf(float(value))
