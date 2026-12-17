# {
#   責務: [balance_memo_repository: 正規dataの読込結果を分析の間だけ保持し、同じJSONの繰り返し読込を避ける読取専用の取得先です。内容は書き換えません]
#   フィールド: [_cache: 読込入口と引数ごとの読込結果の写し（Dictionary）]
# }
extends "res://data/content_repository.gd"
## 戦闘ごとに同じ種族・スキルJSONを読み直さないための取得先。値は複製して返し、呼出元が共有結果を壊さないようにします。

var _cache: Dictionary = {}


# {
#   責務: [_cached: 保存済みの読込結果の複製を返し、呼出元が共有結果を壊さないようにします]
#   処理: [1: last_errorを空にし、キーの保存値を複製して返します]
#   引数: [key: 入口名と引数からなるキャッシュキー（String）]
#   戻り値: [result: 読込結果の複製（Dictionary）]
# }
func _cached(key: String) -> Dictionary:
	last_error = ""
	return _cache[key].duplicate(true)


# {
#   責務: [load_species: 種族定義を一度だけ読み込み、以後は複製を返します]
#   処理: [1: 親の読込を一度だけ呼びます]
#   引数: [species_id: 種族ID（String）]
#   戻り値: [result: 種族定義。失敗時は空辞書（Dictionary）]
# }
func load_species(species_id: String) -> Dictionary:
	var key := "species:" + species_id
	if not _cache.has(key):
		_cache[key] = super.load_species(species_id)
	return _cached(key)


# {
#   責務: [load_progression: 能力値とスキル習得の定義を一度だけ読み込みます]
#   処理: [1: 親の読込を一度だけ呼びます]
#   引数: [species_id: 種族ID（String）]
#   戻り値: [result: 定義組、または読込失敗（Dictionary）]
# }
func load_progression(species_id: String) -> Dictionary:
	var key := "progression:" + species_id
	if not _cache.has(key):
		_cache[key] = super.load_progression(species_id)
	return _cached(key)


# {
#   責務: [load_plus: ＋選択定義を一度だけ読み込みます]
#   処理: [1: 親の読込を一度だけ呼びます]
#   引数: [species_id: 種族ID（String）]
#   戻り値: [result: 定義、または読込失敗（Dictionary）]
# }
func load_plus(species_id: String) -> Dictionary:
	var key := "plus:" + species_id
	if not _cache.has(key):
		_cache[key] = super.load_plus(species_id)
	return _cached(key)


# {
#   責務: [load_equipment: 装備定義を一度だけ読み込みます]
#   処理: [1: 親の読込を一度だけ呼びます]
#   引数: []
#   戻り値: [result: 定義、または読込失敗（Dictionary）]
# }
func load_equipment() -> Dictionary:
	if not _cache.has("equipment"):
		_cache["equipment"] = super.load_equipment()
	return _cached("equipment")


# {
#   責務: [load_skills: スキル定義を一度だけ読み込みます]
#   処理: [1: 親の読込を一度だけ呼びます]
#   引数: []
#   戻り値: [result: 定義、または読込失敗（Dictionary）]
# }
func load_skills() -> Dictionary:
	if not _cache.has("skills"):
		_cache["skills"] = super.load_skills()
	return _cached("skills")
