# {
#   責務: [run_cooking_probe: 料理システムの純粋契約・レシピ読込・素材消費/付与・食嗜好補正・セーブ/ロード互換を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const CookingContract = preload("res://engine/cooking_contract.gd")
const InventoryContract = preload("res://engine/inventory_contract.gd")
const Repository = preload("res://data/content_repository.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 各料理検査を実行し、結果をBase64のJSONで出力します]
#   処理: [
#     1: コンテンツルートからrecipes.jsonを読み込んで定義を検査します
#     2: 作成可否判定・不足拒否・単一/複数素材料理・非破壊性を検査します
#     3: 食嗜好補正と動的レシピ追加、セーブ/ロード互換を検査します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() != 2:
		push_error("コンテンツのルートと検査専用保存ディレクトリを渡してください")
		quit(1)
		return
	var recipes := _check_real_recipes(user_args[0])
	_check_dynamic_recipe_extension()
	_check_cooking_and_rejections(recipes)
	_check_food_preferences(recipes)
	_check_inventory_save_roundtrip(recipes, user_args[1])
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_COOKING_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら失敗一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_check_real_recipes: 実ファイルのrecipes.jsonがContentRepository経由で読めることを検査します]
#   処理: [1: load_recipesで読み込み、parse_recipesで初期レシピが警告なしで揃うことを確認します]
#   引数: [root: コンテンツルート（String）]
#   戻り値: [result: 正規化済みレシピ辞書（Dictionary）]
# }
func _check_real_recipes(root: String) -> Dictionary:
	var repo := Repository.new(root)
	var loaded := repo.load_recipes()
	_check(loaded.get("ok", false), "load_recipesが成功する: " + str(loaded))
	if not loaded.get("ok", false):
		return {}
	var parsed := CookingContract.parse_recipes(loaded["value"])
	_check(parsed["ok"] and parsed["warnings"].is_empty(), "recipes.jsonの解析に警告がない: " + str(parsed["warnings"]))
	var recipes: Dictionary = parsed["recipes"]
	for recipe_id: String in ["grilled_meat", "grilled_fish", "grilled_small_fish", "veggie_soup", "fruit_platter"]:
		_check(recipes.has(recipe_id), "必須レシピを含む: " + recipe_id)
	return recipes


# {
#   責務: [_check_dynamic_recipe_extension: コード変更なしでデータ追加したレシピが利用できることを検査します]
#   処理: [1: 任意のレシピ辞書をparse_recipesで検証し、そのままcookできることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_dynamic_recipe_extension() -> void:
	var custom_doc := {
		"schema_version": 1,
		"recipes":
		{
			"berry_jam":
			{
				"name": "ベリージャム",
				"ingredients": {"apple": 2, "bean_sap": 1},
				"result_item_id": "berry_jam",
				"result_qty": 2,
				"heal_hp": 25,
				"food_tags": ["fruit", "sweet"],
			},
			"bad_entry":
			{
				"ingredients": {},
				"result_item_id": "broken",
			},
		},
	}
	var parsed := CookingContract.parse_recipes(custom_doc)
	_check(parsed["ok"], "追加レシピ文書が解析できる")
	_check(parsed["warnings"].size() == 1, "不正な行だけが警告として記録される")
	var recipes: Dictionary = parsed["recipes"]
	_check(recipes.has("berry_jam") and not recipes.has("bad_entry"), "妥当な追加レシピだけが登録される")
	var res := CookingContract.cook("berry_jam", recipes, {"apple": 2, "bean_sap": 1})
	_check(res["ok"] and int(res["inventory"].get("berry_jam", 0)) == 2, "追加レシピをコード変更なしで料理できる")


# {
#   責務: [_check_cooking_and_rejections: 単一/複数素材の料理・素材不足拒否・非破壊性を検査します]
#   処理: [
#     1: 未知レシピと素材不足が拒否されることを確認します
#     2: 肉・魚・野菜スープ・果物盛りを実行し、素材消費と生成物付与、元辞書不変を確認します
#   ]
#   引数: [recipes: 正規化済みレシピ辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_cooking_and_rejections(recipes: Dictionary) -> void:
	var unknown := CookingContract.cook("no_such_recipe", recipes, {"raw_meat": 5})
	_check(not unknown["ok"] and unknown["error"] == "unknown_recipe", "未知レシピは拒否される")

	var short_meat := CookingContract.can_cook(recipes["grilled_meat"], {})
	_check(not short_meat["ok"] and short_meat["error"] == "missing_ingredients", "素材不足は作成不可")
	_check(int(short_meat["missing"].get("raw_meat", 0)) == 1, "不足素材数が正しく返る")

	var meat_inv := {"raw_meat": 2}
	var cooked_meat := CookingContract.cook("grilled_meat", recipes, meat_inv)
	_check(cooked_meat["ok"], "肉を焼ける")
	_check(int(meat_inv["raw_meat"]) == 2 and not meat_inv.has("grilled_meat"), "元の所持品辞書は変更されない")
	_check(int(cooked_meat["inventory"].get("raw_meat", 0)) == 1, "なまにくが1個消費される")
	_check(int(cooked_meat["inventory"].get("grilled_meat", 0)) == 1, "焼いた肉が1個付与される")

	var fish_inv := {"small_fish": 2}
	var cooked_small := CookingContract.cook("grilled_small_fish", recipes, fish_inv)
	_check(cooked_small["ok"], "小魚2匹から焼き魚を作れる")
	_check(not cooked_small["inventory"].has("small_fish"), "0個になった素材はキーから削除される")
	_check(int(cooked_small["inventory"].get("grilled_fish", 0)) == 1, "焼き魚が付与される")

	var river_inv := {"river_fish": 1}
	var cooked_river := CookingContract.cook("grilled_fish", recipes, river_inv)
	_check(cooked_river["ok"] and int(cooked_river["inventory"].get("grilled_fish", 0)) == 1, "川魚から焼き魚を作れる")

	var partial_soup := CookingContract.cook("veggie_soup", recipes, {"fresh_veggie": 1})
	_check(not partial_soup["ok"] and int(partial_soup["missing"].get("moss_leaf", 0)) == 1, "複数素材で片方不足なら拒否される")

	var soup_inv := {"fresh_veggie": 2, "moss_leaf": 1}
	var cooked_soup := CookingContract.cook("veggie_soup", recipes, soup_inv)
	_check(cooked_soup["ok"], "複数素材の野菜スープを作れる")
	_check(int(cooked_soup["inventory"].get("fresh_veggie", 0)) == 1, "野菜が1個消費される")
	_check(not cooked_soup["inventory"].has("moss_leaf"), "こけの葉が消費され削除される")
	_check(int(cooked_soup["inventory"].get("veggie_soup", 0)) == 1, "野菜スープが付与される")

	var fruit_inv := {"apple": 1, "orange": 1}
	var cooked_fruit := CookingContract.cook("fruit_platter", recipes, fruit_inv)
	_check(cooked_fruit["ok"] and int(cooked_fruit["inventory"].get("fruit_platter", 0)) == 1, "りんごとみかんで果物盛りを作れる")


# {
#   責務: [_check_food_preferences: 種族の食嗜好区分に応じた回復量倍率計算を検査します]
#   処理: [1: favorite/like/normal/dislikeの倍率とタグ解決結果の回復量を確認します]
#   引数: [recipes: 正規化済みレシピ辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _check_food_preferences(recipes: Dictionary) -> void:
	_check(CookingContract.preference_multiplier("favorite") == 1.5, "favorite倍率は1.5")
	_check(CookingContract.preference_multiplier("like") == 1.25, "like倍率は1.25")
	_check(CookingContract.preference_multiplier("normal") == 1.0, "normal倍率は1.0")
	_check(CookingContract.preference_multiplier("dislike") == 0.75, "dislike倍率は0.75")
	_check(CookingContract.preference_multiplier("unknown") == 1.0, "未知区分は1.0")

	var meat: Dictionary = recipes["grilled_meat"]
	var soup: Dictionary = recipes["veggie_soup"]
	var fruit: Dictionary = recipes["fruit_platter"]

	var fav := CookingContract.effective_heal_for_preferences(meat, {"meat": "favorite"})
	_check(fav["preference"] == "favorite" and int(fav["heal_hp"]) == 53, "favoriteで回復量が増える: " + str(fav))

	var like := CookingContract.effective_heal_for_preferences(fruit, {"sweet": "like"})
	_check(like["preference"] == "like" and int(like["heal_hp"]) == 50, "likeで回復量が増える: " + str(like))

	var normal := CookingContract.effective_heal_for_preferences(soup, {"fish": "favorite"})
	_check(normal["preference"] == "normal" and int(normal["heal_hp"]) == 45, "一致タグなしはnormal: " + str(normal))

	var dislike := CookingContract.effective_heal_for_preferences(soup, {"vegetable": "dislike"})
	_check(dislike["preference"] == "dislike" and int(dislike["heal_hp"]) == 34, "dislikeで回復量が下がる: " + str(dislike))


# {
#   責務: [_check_inventory_save_roundtrip: 料理後の所持品辞書がJSON保存・再読込およびInventoryContract検証で壊れないことを検査します]
#   処理: [
#     1: 料理実行後の所持品辞書をitems.json形式でJSON書き出しします
#     2: 再読込してInventoryContract.validateを通し、個数と型が維持されることを確認します
#   ]
#   引数: [
#     recipes: 正規化済みレシピ辞書（Dictionary）
#     save_root: 検査専用保存ルート（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_inventory_save_roundtrip(recipes: Dictionary, save_root: String) -> void:
	var start_inv := {"raw_meat": 2, "fresh_veggie": 1, "moss_leaf": 1}
	var step1 := CookingContract.cook("grilled_meat", recipes, start_inv)
	var step2 := CookingContract.cook("veggie_soup", recipes, step1["inventory"])
	_check(step1["ok"] and step2["ok"], "連続料理が成功する")

	var doc := {"schema_version": 1, "items": step2["inventory"], "gold": 50}
	DirAccess.make_dir_recursive_absolute(save_root)
	var path := save_root.path_join("items.json")
	var writer := FileAccess.open(path, FileAccess.WRITE)
	_check(writer != null, "検査用items.jsonを書ける")
	if writer == null:
		return
	writer.store_string(JSON.stringify(doc))
	writer.close()

	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	_check(parsed is Dictionary, "保存したJSONを再読込できる")
	if not parsed is Dictionary:
		return
	var validated := InventoryContract.validate(parsed)
	_check(validated["ok"], "料理後の所持品文書がInventoryContract検証を通る: " + str(validated))
	if validated["ok"]:
		var items: Dictionary = validated["document"]["items"]
		_check(int(items.get("raw_meat", 0)) == 1, "再読込後もraw_meat数が一致する")
		_check(int(items.get("grilled_meat", 0)) == 1, "再読込後もgrilled_meat数が一致する")
		_check(int(items.get("veggie_soup", 0)) == 1, "再読込後もveggie_soup数が一致する")
		_check(not items.has("fresh_veggie") and not items.has("moss_leaf"), "消費済み素材が復活しない")
		_check(int(validated["document"]["gold"]) == 50, "所持金が壊れない")
