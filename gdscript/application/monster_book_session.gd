# {
#   責務: [monster_book_session: 図鑑の記録（見た・戦った・仲間にした）を受け付け、保存の時期を決め、画面用の一覧を作ります。画面は描きません]
#   フィールド: [
#     repository: 種族・マップの定義の読取先（RefCounted）
#     store: monster_book.jsonの入出力（RefCounted）。保存先が無い時はnull
#     _profile_path: 図鑑を置くプロファイルのフォルダ（String）。未接続は空文字
#     _state: 図鑑の状態（Dictionary）
#     _writable: 今の図鑑へ書いてよいか（bool）。新しい版・読めない・リンクの時は偽
#     _unsaved: 記録が変わり、まだファイルへ書いていないか（bool）
#     _notice: 画面に出す理由（String）。壊れた図鑑の退避など。空文字なら何も出しません
#     _save_notice: 保存に失敗した理由（String）。次に保存が成功すると消えます
#     _habitats: 種族IDから生息地の名前への辞書。初めて使う時に作ります（Dictionary）
#   ]
# }
# 設計書: docs/GDScriptキャラクター図鑑設計.md
extends RefCounted
## 図鑑の記録と保存の時期。state.jsonが無い冒険では記録をメモリに持ち、最初の保存の成功時に書きます。

const Book = preload("res://engine/monster_book.gd")
const MonsterBookStore = preload("res://data/monster_book_store.gd")
const STATE_FILE := "state.json"
var repository: RefCounted
var store: RefCounted
var _profile_path := ""
var _state: Dictionary = Book.empty_state()
var _writable := false
var _unsaved := false
var _notice := ""
var _save_notice := ""
var _habitats: Dictionary = {}
var _habitats_ready := false


# {
#   責務: [_init: 種族とマップの定義を読む入口を保持します。ファイルは読みません]
#   処理: [1: 引数の読取先を保持します。図鑑はまだ保存先に接続しません]
#   引数: [content: 種族とマップの定義を読む入口（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(content: RefCounted) -> void:
	repository = content


# {
#   責務: [attach: 保存先のプロファイルに接続し、そこの図鑑を読みます。読めない時は書かない状態にして理由を残します]
#   処理: [
#     1: セーブ名からプロファイルのフォルダを求めます。求められなければ保存先なしとして理由を残します
#     2: 前の冒険の記録と理由を消してから、monster_book.json を読みます（読むだけで、ファイルは変えません）
#     3: 壊れていた時は空の図鑑として扱い、退避は次に書く時に行うと知らせを残します。新しい版や読めない時は書かない状態にします
#   ]
#   引数: [
#     save_store: field_save_storeの保存先（RefCounted）
#     profile_name: セーブ名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func attach(save_store: RefCounted, profile_name: String) -> void:
	store = MonsterBookStore.new(save_store)
	# 前の冒険の記録や理由を残さないよう、読む前に全て初期値へ戻します。失敗して戻る時も同じです。
	_profile_path = ""
	_state = Book.empty_state()
	_writable = false
	_unsaved = false
	_notice = ""
	_save_notice = ""
	var resolved: Dictionary = store.resolve_profile(profile_name)
	if not resolved["ok"]:
		_notice = str(resolved.get("message", "図鑑の保存先を開けません。"))
		return
	_profile_path = str(resolved["path"])
	var loaded: Dictionary = store.read(_profile_path)
	if not loaded["ok"]:
		_notice = str(loaded.get("message", "図鑑を読めません。"))
		return
	_state = loaded["state"]
	_writable = true
	if loaded.get("broken", false):
		# 壊れた図鑑は次の保存で退避するため、未保存として残します。開いただけでは書きません。
		_unsaved = true
		_notice = "壊れた図鑑があります。次に保存する時に退避し、記録は仲間の台帳から取り直します。"


# {
#   責務: [record: 種族の見た・戦った・仲間にしたを一つ記録し、変わった時だけ保存を試みます]
#   処理: [
#     1: 種族定義が読めない種族IDは記録しません
#     2: 記録を足し、増えた時だけ未保存の印を付けます。ファイルへはまだ書きません
#     3: 書くのは呼出し元が flush を呼んだ時だけです（保存の成功時と、戦闘の開始時）
#   ]
#   引数: [
#     species_id: 種族ID（String）
#     kind: 記録の種類（Book.SEEN・Book.BATTLED・Book.ACQUIREDのいずれか）（String）
#   ]
#   戻り値: [result: 記録が増えた時はtrue（bool）]
# }
func record(species_id: String, kind: String) -> bool:
	if repository.load_species(species_id).is_empty():
		return false
	var result: Dictionary = Book.with_record(_state, species_id, kind)
	if not result["changed"]:
		return false
	_state = result["state"]
	_unsaved = true
	return true


# {
#   責務: [sync_ledger: 所有個体の台帳にある種族を、仲間にした記録へ統合します]
#   処理: [
#     1: 台帳の種族IDを図鑑の状態へ統合します。未保存の印は変えません
#     2: 統合で増えた「仲間」は、台帳から毎回取り直せるため、それだけでは書きません。次に record() 由来の書き込みがある時に、一緒に書かれます
#   ]
#   引数: [species_ids: 台帳にある種族IDの配列（Array）]
#   戻り値: [result: なし（void）]
# }
func sync_ledger(species_ids: Array) -> void:
	var result: Dictionary = Book.with_ledger(_state, species_ids)
	if not result["changed"]:
		return
	_state = result["state"]


# {
#   責務: [flush: 未保存の記録があり、書いてよい時だけmonster_book.jsonへ書きます。state.jsonがまだ無い冒険では書きません]
#   処理: [
#     1: 未保存が無ければ成功として返します
#     2: 書いてよい状態でなければ、書かずに偽を返します
#     3: state.jsonが無ければ、書かずに偽を返します（最初の保存の成功時に、この関数が呼ばれます）
#     4: 書けたら未保存の印を消します。壊れた図鑑を退避した時は、その知らせに変えます。失敗時は理由を残して偽を返します
#   ]
#   引数: []
#   戻り値: [result: 書けた、または未保存が無い時はtrue（bool）]
# }
func flush() -> bool:
	if not _unsaved:
		return true
	if not _writable or store == null or _profile_path.is_empty():
		return false
	if not FileAccess.file_exists(_profile_path.path_join(STATE_FILE)):
		return false
	var result: Dictionary = store.write(_profile_path, _state)
	if not result["ok"]:
		_save_notice = "図鑑を保存できませんでした。冒険は続けられます: " + str(result.get("message", ""))
		return false
	_unsaved = false
	# 保存が成功したら、前の保存失敗の知らせだけを消します。他の知らせは残します。
	_save_notice = ""
	if result.has("broken_path"):
		_notice = "壊れた図鑑を退避しました。記録は仲間の台帳から取り直します。"
	return true


# {
#   責務: [view_data: 画面に出す一覧を、定義の読める種族だけで作ります]
#   処理: [
#     1: 種族IDの一覧と、読める種族定義を集めます
#     2: 生息地を一度だけ求めます
#     3: Book.rowsで、見つけた数・全体の数・項目を作ります
#   ]
#   引数: []
#   戻り値: [result: found・total・rows・noticeを持つDictionary]
# }
func view_data() -> Dictionary:
	var order: Array = repository.species_ids()
	var defs := {}
	for species_id in order:
		var definition: Dictionary = repository.load_species(species_id)
		if not definition.is_empty():
			defs[species_id] = definition
	var data: Dictionary = Book.rows(_state, defs, order, _habitat_map())
	var notices: Array[String] = []
	for text in [_notice, _save_notice]:
		if not text.is_empty():
			notices.append(text)
	data["notice"] = "\n".join(notices)
	return data


# {
#   責務: [_habitat_map: 各マップの出現表から、種族IDごとの生息地を一度だけ求めます]
#   処理: [
#     1: 一度求めていれば、その値を返します
#     2: マップを一つずつ読み、出現表の種族IDと表示名を集めます。読めないマップは飛ばします
#     3: Book.habitats_fromで種族IDごとの生息地にまとめます
#   ]
#   引数: []
#   戻り値: [result: 種族IDから生息地の名前の配列への辞書（Dictionary）]
# }
func _habitat_map() -> Dictionary:
	if _habitats_ready:
		return _habitats
	_habitats_ready = true
	var maps: Array = []
	for map_id in repository.map_ids():
		var world: Dictionary = repository.load_map(map_id)
		if world.is_empty():
			continue
		var species_ids: Array = []
		for spawn: Variant in world.get("spawns", []):
			if spawn is Dictionary and spawn.get("species_id") is String:
				species_ids.append(spawn["species_id"])
		maps.append({"name": str(world.get("display_name", map_id)), "species_ids": species_ids})
	_habitats = Book.habitats_from(maps)
	return _habitats
