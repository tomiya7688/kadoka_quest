# {
#   責務: [scout_progress: スカウトで仲間にする個体を一度だけ決め、個体の作成と編成・HP・MPの保存を、残った分だけ再試行できるようにします]
#   フィールド: [
#     id: 仲間にする個体のID。生成時に一度だけ決め、再試行でも同じ値を使います（String）
#     create_individual: 個体を作る関数。テストで差し替えられます（Callable）
#     save_state: セーブ状態を1回で書く関数。テストで差し替えられます（Callable）
#     _persistence: フィールドの保存サービス（RefCounted）
#     _pending: 未保存のHP・MPの更新（RefCounted）
#     _record: 作る個体のmonsterとai（Dictionary）
#     _created: 個体を作り終えたか（bool）
#     _place: 行き先。party/ranch/no_save。決まる前は空（String）
#     _error: 直前の失敗の理由（String）
#   ]
# }
# 設計書: docs/GDScriptスカウト設計.md
extends RefCounted

const Records = preload("res://engine/monster_record_contract.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
const MonsterStore = preload("res://data/monster_store.gd")
const Documents = preload("res://data/json_documents.gd")
const PARTY_SIZE := 4

var id := ""
var create_individual: Callable
var save_state: Callable
var _persistence: RefCounted
var _pending: RefCounted
var _record: Dictionary = {}
var _created := false
var _place := ""
var _error := ""


# {
#   責務: [_init: 仲間にする個体のIDと内容を一度だけ決めます]
#   処理: [1: 新しいIDで、敵の種族とレベルを引き継ぐ入手元scoutの個体を組み立て、作成と保存の関数を設定します]
#   引数: [
#     persistence: フィールドの保存サービス（RefCounted）
#     species: 敵の種族定義（Dictionary）
#     level: 敵のレベル（int）
#     pending: 未保存のHP・MPの更新（RefCounted）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(persistence: RefCounted, species: Dictionary, level: int, pending: RefCounted) -> void:
	_persistence = persistence
	_pending = pending
	id = "monster_" + Crypto.new().generate_random_bytes(6).hex_encode()
	_record = Records.create_record(id, species, "", level, "scout")
	create_individual = _create_individual
	save_state = _save_state


# {
#   責務: [commit: 残っている保存だけを1回ずつ試します]
#   処理: [
#     1: 個体が未作成なら作ります。失敗しても自分の内容の個体があれば作成済みにします
#     2: 個体ができていれば、編成への追加とHP・MPを1回の保存で書きます
#   ]
#   引数: []
#   戻り値: [result: なし（void）。結果はhas_pendingとmessageで読みます]
# }
func commit() -> void:
	if not has_pending():
		return
	_error = ""
	if not _created:
		var made: Dictionary = create_individual.call(_record)
		# 書けたのに失敗が返る場合があるため、中身が同じ個体が在れば成功にして2体目を作りません。
		if not made["ok"] and not _is_own_record():
			_error = str(made.get("message", "個体を作成できませんでした。"))
			return
		_created = true
	_join_party()


# {
#   責務: [has_pending: 試し直す保存が残っているかを返します]
#   処理: [1: 行き先が決まっていなければ真にします]
#   引数: []
#   戻り値: [result: 残っていれば真（bool）]
# }
func has_pending() -> bool:
	return _place.is_empty()


# {
#   責務: [message: スカウトの結果を、フィールドへ出す文にします]
#   処理: [1: 個体の作成の可否と行き先に応じた文を返します]
#   引数: []
#   戻り値: [result: 表示する文（String）]
# }
func message() -> String:
	var name: String = _record["monster"]["name"]
	if not _created:
		return "%sを仲間にできませんでした。（%s）" % [name, _error]
	match _place:
		"party":
			return "%sが仲間になり、編成に入りました。" % name
		"ranch":
			return "%sが仲間になりました。編成がいっぱいなので牧場で待っています。" % name
		"no_save":
			return "%sが仲間になりました。セーブがまだないため編成に入れず、牧場で待っています。" % name
	return "%sが仲間になりました。編成に入れられなかったので牧場で待っています。（%s）" % [name, _error]


# {
#   責務: [_join_party: 編成への追加と未保存のHP・MPを、1回の保存で書きます]
#   処理: [
#     1: セーブを読み、未作成なら書かずに牧場行きを確定します
#     2: 4体より少なければ空き枠か末尾へ入れ、4体いれば牧場行きにします
#     3: HP・MPの更新を重ねて、読んだ時のダイジェストで保存し、成功したら未保存の更新を消します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _join_party() -> void:
	var loaded: Dictionary = _persistence.load_position()
	if not loaded["ok"]:
		# セーブが無い時は個体だけが残ります。最初の保存の後も牧場にいます。
		if loaded.get("error") == "not_found":
			_place = "no_save"
		else:
			_error = str(loaded.get("message", "セーブを読み込めませんでした。"))
		return
	var state: Dictionary = loaded["value"].duplicate(true)
	var party: Variant = state.get("current_party", [])
	if not party is Array:
		_error = "current_partyが配列ではありません"
		return
	var members: Array = party.duplicate()
	var place := "party"
	# 編成画面はnullで空き枠を持つため、要素数ではなく個体のある枠を数えます。
	if not members.has(id):
		var filled := members.filter(func(member: Variant) -> bool: return member != null).size()
		var empty := members.find(null)
		if filled >= PARTY_SIZE:
			place = "ranch"
		elif empty >= 0:
			members[empty] = id
		else:
			members.append(id)
	state["current_party"] = members
	state[SaveContract.RESOURCES_KEY] = _pending.overlay(SaveContract.party_resources(state))
	var written: Dictionary = save_state.call(state, loaded["digest"])
	if not written["ok"]:
		_error = str(written.get("message", "編成を保存できませんでした。"))
		return
	_pending.clear()
	_place = place


# {
#   責務: [_create_individual: このプロファイルへ個体を新規作成します]
#   処理: [1: プロファイルの場所を解決し、monster_storeの新規作成へ委譲します]
#   引数: [record: monsterとai（Dictionary）]
#   戻り値: [result: 成功はok、失敗はok=falseとmessage（Dictionary）]
# }
func _create_individual(record: Dictionary) -> Dictionary:
	var profile: Dictionary = _persistence.store.resolve_profile(_persistence.profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).create_new(record)


# {
#   責務: [_save_state: セーブ状態を、読込時のダイジェストを照合して書きます]
#   処理: [1: 保存先のsave_profileへ委譲します]
#   引数: [
#     state: 書くセーブ状態（Dictionary）
#     digest: 読んだ時のダイジェスト（String）
#   ]
#   戻り値: [result: 保存結果（Dictionary）]
# }
func _save_state(state: Dictionary, digest: String) -> Dictionary:
	return _persistence.store.save_profile(_persistence.profile_name, state, digest, {})


# {
#   責務: [_is_own_record: 同じIDの個体が、自分が作ろうとした内容かを確かめます]
#   処理: [1: 保存されたmonster.jsonとai.jsonを、作る内容をJSONにした値と比べます]
#   引数: []
#   戻り値: [result: 両方が同じなら真（bool）]
# }
func _is_own_record() -> bool:
	var profile: Dictionary = _persistence.store.resolve_profile(_persistence.profile_name)
	if not profile["ok"]:
		return false
	var folder: String = str(profile["path"]).path_join("monsters").path_join(id)
	for document: String in ["monster", "ai"]:
		var read: Dictionary = Documents.read_object(folder.path_join(document + ".json"))
		# 読込んだ数値はfloatになるため、作る内容も同じ変換を通して比べます。
		if not read["ok"] or read["value"] != JSON.parse_string(JSON.stringify(_record[document])):
			return false
	return true
